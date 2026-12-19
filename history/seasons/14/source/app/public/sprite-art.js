import {enemyMotion} from './enemy-motion.js';
// Precomputed clips avoid reading textures back on launch. The originals remain a fallback for unpacked art edits.
const heroes=new Map(),monsters=new Map(),pets=new Map(),scenery=new Map(),ui=new Map(),heroAnimations=new Map(),projectiles=new Map(),missingHeroBaseWarnings=new Set();
const seasons=['spring','summer','autumn','winter'];
export function alphaBounds(data,width,height){let left=width,top=height,right=-1,bottom=-1;for(let y=0;y<height;y++)for(let x=0;x<width;x++)if(data[(y*width+x)*4+3]>=32){left=Math.min(left,x);top=Math.min(top,y);right=Math.max(right,x);bottom=Math.max(bottom,y);}return right<0?null:{x:left,y:top,width:right-left+1,height:bottom-top+1};}
export function horizontalFacingScale(facingX,sourceFacing='right'){
 const facesRight=Number.isFinite(facingX)?facingX>=0:true;
 return (sourceFacing==='right')===facesRight?1:-1;
}
function validClip(image,clip){
 return Array.isArray(clip)&&clip.length===4&&clip.every(Number.isInteger)&&clip[0]>=0&&clip[1]>=0&&clip[2]>0&&clip[3]>0&&clip[0]+clip[2]<=image.width&&clip[1]+clip[3]<=image.height;
}
function matchesSize(image,entry){return image.width===entry?.size?.[0]&&image.height===entry.size[1];}
async function decodeImage(src){const image=new Image();image.src=src;await image.decode();return image;}
async function atlas(layout,url,columns,rows,keys,target,bands=null){
 const [image,data]=await Promise.all([decodeImage(url+'?art=5'),layout]);
 const entry=data?.atlases?.[url.split('/').pop()];
 if(matchesSize(image,entry)&&entry.clips?.length===keys.length&&entry.clips.every(clip=>validClip(image,clip))){
  keys.forEach((key,i)=>target.set(key,{image,crop:entry.clips[i]}));
  return;
 }
 const cellW=Math.floor(image.width/columns),cellH=Math.floor(image.height/rows);
 const read=document.createElement('canvas');read.width=cellW;read.height=image.height;const c=read.getContext('2d',{willReadFrequently:true});
 for(let i=0;i<keys.length;i++){
  const row=Math.floor(i/columns),x=i%columns*cellW,y=bands?Math.round(image.height*bands[row]):row*cellH,h=bands?Math.round(image.height*bands[row+1])-y:cellH;
  c.clearRect(0,0,cellW,h);c.drawImage(image,x,y,cellW,h,0,0,cellW,h);
  const b=alphaBounds(c.getImageData(0,0,cellW,h).data,cellW,h);
  if(b)target.set(keys[i],{image,crop:[x+b.x,y+b.y,b.width,b.height]});
 }
 read.width=read.height=0;
}
async function combatSheet(layout){
 const info=(await layout)?.combat;
 if(!info?.clips||!info.revision)return null;
 try{
  const image=await decodeImage('/assets/combat-atlas.png?v='+encodeURIComponent(info.revision));
  if(matchesSize(image,info))return {image,clips:info.clips};
 }catch{ /* The original art remains available without the optional packed sheet. */ }
 return null;
}
async function loadCombatArt(layout,onBases){
 try{
  // These four loose images are all a player needs to be visible. Do not
  // queue them behind a full combat sheet and two world-sized decodes.
  const response=await fetch('/assets/animations/manifest.json');
  if(!response.ok)throw Error('动作清单未能载入');
  const manifest=await response.json(),base=new URL('/assets/animations/',location.href);
  let sheet=null;
  const frameDuration=frame=>Math.max(1,Number(frame?.durationMs)||100);
  const loadFrame=async(frame,{keepCanvas=false}={})=>{
   if(!frame?.src)return null;
   const frameAnchor=frame.anchor&&Number.isFinite(frame.anchor.x)&&Number.isFinite(frame.anchor.y)?{x:frame.anchor.x,y:frame.anchor.y}:null;
   const durationMs=frameDuration(frame),clip=sheet?.clips?.[frame.src];
   if(sheet&&validClip(sheet.image,clip))return {image:sheet.image,crop:clip,frameAnchor,durationMs};
   const image=new Image();
   if(!keepCanvas&&!sheet)image.fetchPriority='high';
   image.src=new URL(frame.src,base).href;
   await image.decode();
   const canvas=document.createElement('canvas');canvas.width=image.width;canvas.height=image.height;const context=canvas.getContext('2d',{willReadFrequently:true});context.drawImage(image,0,0);
   const pixels=context.getImageData(0,0,image.width,image.height).data;canvas.width=canvas.height=0;
   // Actions use full-canvas anchors. Reject only completely blank loose frames, even for faint effects.
   if(keepCanvas){
    for(let i=3;i<pixels.length;i+=4)if(pixels[i])return {image,crop:[0,0,image.width,image.height],durationMs,frameAnchor};
    return null;
   }
   const crop=alphaBounds(pixels,image.width,image.height);
   return crop?{image,crop:[crop.x,crop.y,crop.width,crop.height],durationMs,frameAnchor}:null;
  };
  // Populate the four selected idle masters before the long action-frame batch.
  // The old hero atlases are intentionally not inserted into `heroes`; otherwise
  // a later decode could replace a chosen identity with a different base model.
  await Promise.all(Object.entries(manifest.heroBases||{}).map(async([id,definition])=>{
   try{
    const frame=await loadFrame(definition);
    if(!frame)throw new Error('empty or fully transparent frame');
    heroes.set(id,{...frame,facing:definition.facing||'left'});missingHeroBaseWarnings.delete(id);
   }catch(error){console.error(`选定角色底图加载失败：${id} (${definition?.src||'missing src'})`,error);}
  }));
  onBases();
  sheet=await combatSheet(layout);
  const entries=Object.entries(manifest.animations||{}),actionResults=await Promise.allSettled(entries.map(async([key,definition])=>{
   const slots=definition?.frames||[];
   const loaded=await Promise.allSettled(slots.map(frame=>loadFrame(frame,{keepCanvas:true})));
   // Hold the last good pose (first available for a missing start), never compress the timeline.
   let donor=loaded.findIndex(result=>result.status==='fulfilled'&&result.value);
   if(donor<0){heroAnimations.delete(key);throw new Error('no usable action frames');}
   const frames=loaded.map((result,i)=>{
    if(result.status==='fulfilled'&&result.value){donor=i;return result.value;}
    console.warn(`角色动作帧回退：${key} [${i}] -> [${donor}]`);
    return {...loaded[donor].value,durationMs:frameDuration(slots[i])};
   });
   heroAnimations.set(key,{frames,loop:definition.loop===true,anchor:definition.anchor||{point:'bottom-center',x:64,y:112},facing:definition.facing||'left',height:Math.max(1,Number(definition.height)||82),releaseFrameIndex:definition.releaseFrameIndex??null,durationMs:frames.reduce((sum,frame)=>sum+frame.durationMs,0)});
  }));
  actionResults.forEach((result,index)=>{if(result.status==='rejected')console.error(`角色动作素材加载失败：${entries[index]?.[0]||'unknown'}`,result.reason);});
  await Promise.allSettled(Object.entries(manifest.projectiles||{}).map(async([key,definition])=>{const frame=await loadFrame(definition);if(frame)projectiles.set(key,{...frame,facing:definition.facing||'right'});}));
 }catch(error){onBases();console.warn('战斗动作素材加载失败，使用原有角色绘制',error?.message);}
}
export async function loadRedrawnArt(onBases=()=>{}){
 const layout=fetch('/atlas-layout.json').then(r=>r.ok?r.json():null).catch(()=>null);
 const smallFrames=seasons.flatMap(season=>Array.from({length:4},(_,frame)=>`grunt-${season}-${frame}`));
 const companionDogFrames=Array.from({length:4},(_,frame)=>`dog-${frame}`),spiritFrames=Array.from({length:4},(_,frame)=>`spirit-${frame}`);
 const combatArtPromise=loadCombatArt(layout,onBases);
 const results=await Promise.allSettled([
  atlas(layout,'/assets/exploration-monuments.png',4,1,seasons.map(s=>'monument-'+s),scenery),
  atlas(layout,'/assets/monsters-redrawn.png',4,3,['grunt','ranged','boss'].flatMap(k=>seasons.map(s=>k+'-'+s)),monsters,[0,.285,.575,1]),
  atlas(layout,'/assets/small-monster-frames.png',4,4,smallFrames,monsters),
  atlas(layout,'/assets/final-boss-frames.png',4,1,seasons.map(s=>'boss-final-'+s),monsters),
  atlas(layout,'/assets/dragon-frames.png',4,1,['dragon-0','dragon-1','dragon-2','dragon-3'],pets),
  atlas(layout,'/assets/companion-dog-frames.png',4,1,companionDogFrames,pets),
  atlas(layout,'/assets/wind-spirit-frames.png',4,1,spiritFrames,pets),
  atlas(layout,'/assets/camp-landmark.png',1,1,['camp'],scenery),
  atlas(layout,'/assets/ui-icons.png',5,1,['camp','signal','menu','shop','forge'],ui)
 ]);
 for(const result of results)if(result.status==='rejected')console.warn('新版美术加载失败，沿用内置绘制',result.reason?.message);
  await combatArtPromise;
 return {heroes:heroes.size,monsters:monsters.size,pets:pets.size,scenery:scenery.size,ui:ui.size};
}
export function heroArt(id){const art=heroes.get(id);if(art)missingHeroBaseWarnings.delete(id);else if(!missingHeroBaseWarnings.has(id)){missingHeroBaseWarnings.add(id);console.error(`新角色底图尚未就绪，拒绝回退到旧角色图：${id}`);}return art||null;}
export function heroActionArt(key,elapsedMs=0,{reducedMotion=false}={}){
 const animation=heroAnimations.get(key);if(!animation)return null;
 const rawElapsed=Math.max(0,Number(elapsedMs)||0);if(rawElapsed>=animation.durationMs&&!animation.loop)return null;
 const elapsed=animation.loop?rawElapsed%animation.durationMs:rawElapsed;
 let time=reducedMotion?0:elapsed;for(const frame of animation.frames){if(time<frame.durationMs)return {...frame,facing:animation.facing,anchor:frame.frameAnchor?{...animation.anchor,...frame.frameAnchor}:animation.anchor,height:animation.height,durationMs:animation.durationMs,releaseFrameIndex:animation.releaseFrameIndex};time-=frame.durationMs;}
 return null;
}
export function projectileArt(key){return projectiles.get(key)||null;}
export function explorationArt(season){return scenery.get(`monument-${season}`);}
export function campArt(){return scenery.get('camp');}
export function uiArt(id){return ui.get(id);}
export function petArt(kind,frame=0){return pets.get(`${kind}-${frame}`);}
export function monsterArchetype(kind){
 if(['boss','mini','tank','warden','charger','special'].includes(kind))return 'boss';
 if(['ranged','hexer','summoner','laser','venom'].includes(kind))return 'ranged';
 if(['grunt','fast','bomber','minion'].includes(kind))return 'grunt';
 return 'grunt';
}
export function enemyVisualHeight(enemy){
 const heights={minion:34,fast:36,grunt:38,bomber:40,ranged:44,hexer:46,venom:46,charger:54,special:56,laser:56,tank:58,warden:58,summoner:60,mini:110,boss:170};
 const base=enemy.fieldBoss?112:(heights[enemy.kind]||38),tier=Number.isInteger(enemy.tier)?Math.max(0,Math.min(2,enemy.tier)):1;
 const boss=enemy.kind==='boss'||enemy.kind==='mini'||enemy.fieldBoss;
 const scales=boss?[.94,1,1.06]:[.85,1,1.2];
 return Math.round(base*scales[tier]);
}
export function spriteFrame(entity,time,speed=7){
 const moving=entity.moving!==false,offset=((entity.x||0)+(entity.y||0))*.012;
 const frame=moving?Math.floor((time*speed+offset)%4):Math.floor((time*2.2+offset)%2)*2;
 return {frame,bob:[0,-2.2,0,-1.1][frame],tilt:[-.018,.012,.018,-.01][frame]};
}
// Some walk poses are painted in the opposite direction. Keep the gaze on the target across frames.
const MONSTER_FACING={'grunt-spring-1':'left','grunt-summer-2':'left','grunt-autumn-1':'left','grunt-winter-1':'left'};
export function monsterSpriteKey(enemy,walkFrame=0){
 const type=monsterArchetype(enemy.kind),frame=enemy.attacking?3:walkFrame;
 // The winter final-boss cell is an ice owl that duplicates the 王冠雪鸮 elite; winter bosses
 // (初雪巨狼 etc.) use the ice-wolf boss art instead so names and silhouettes agree.
 if(enemy.kind==='boss'){
  // The old tree and stag have their own silhouettes in the first monster sheet.
  if(enemy.season==='winter'||enemy.encounterId===0||enemy.encounterId===11)return `boss-${enemy.season}`;
  return `boss-final-${enemy.season}`;
 }
 // Only the featured 王冠雪鸮 keeps the owl frames; other winter elites use the ice-wolf art.
 if(enemy.featuredId==='stage-15-special')return `grunt-winter-${frame}`;
 if(type==='grunt')return `grunt-${enemy.season}-${frame}`;
 return `${type}-${enemy.season}`;
}
export function drawPetArt(ctx,p,time,{reducedMotion=false}={}){
 if(!['dragon','dog','spirit'].includes(p.kind)||!pets.size)return false;
 const attackThreshold={dragon:.82,dog:.54,spirit:.62}[p.kind],attacking=(p.cooldown||0)>attackThreshold,phase=reducedMotion?{frame:0,bob:0,tilt:0}:spriteFrame(p,time,p.kind==='dog'?9:p.kind==='spirit'?7:8);
 const walkFrame=[0,1,0,2][phase.frame]??0,item=pets.get(`${p.kind}-${attacking?3:walkFrame}`)||pets.get(`${p.kind}-0`);
 if(!item)return false;
 const height=p.kind==='dog'?46:p.kind==='spirit'?48:52,width=item.crop[2]/item.crop[3]*height,facing=horizontalFacingScale(Math.cos(Number.isFinite(p.angle)?p.angle:0),'right');
 ctx.save();ctx.translate(0,phase.bob+(p.kind==='dog'?-8:p.kind==='spirit'?-11:-16));ctx.rotate(phase.tilt);ctx.scale(facing,1);ctx.drawImage(item.image,...item.crop,-width/2,-height/2,width,height);ctx.restore();
 return true;
}
export function drawMonsterArt(ctx,e,t,{reducedMotion=false}={}){
 const type=monsterArchetype(e.kind),motion=enemyMotion(e,t,{reducedMotion}),phase=reducedMotion||motion.still?{frame:0,bob:0,tilt:0}:spriteFrame(e,motion.time,type==='boss'?3.5:6.5),walkFrame=[0,1,0,2][phase.frame]??0;
 const spriteKey=monsterSpriteKey(e,walkFrame),sprite=monsters.get(spriteKey);if(!sprite)return false;
 const r=e.radius||16,height=enemyVisualHeight(e),width=sprite.crop[2]/sprite.crop[3]*height;
 const facing=horizontalFacingScale(Math.cos(Number.isFinite(e.angle)?e.angle:0),MONSTER_FACING[spriteKey]||'right');
 ctx.save();const breathe=reducedMotion||motion.still?0:Math.sin(motion.time*3.5+(e.x||0)*.015)*.012;ctx.translate(motion.x,phase.bob+motion.y);ctx.rotate(phase.tilt+motion.tilt+motion.lean*facing);ctx.scale(facing*(1+breathe)*motion.scaleX,(1-breathe*.6)*motion.scaleY);ctx.drawImage(sprite.image,...sprite.crop,-width/2,-height+r*.65,width,height);ctx.restore();return true;
}
