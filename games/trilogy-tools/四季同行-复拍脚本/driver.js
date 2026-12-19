

// Browser-only capture driver. Original response kept intact except automatic frame scheduling.

window.shotReady=()=>online&&artReady&&actorsReady&&!!winterTrail&&!!summons;

window.shotInit=async function(scene){

 const loaded=await winterTrail.settled;

 await document.fonts.ready;

 const img=new Image();img.src='/assets/four-roads.webp';await img.decode();

 await Promise.all(Array.from(document.querySelectorAll('#menu img')).filter(i=>i.src).map(i=>i.decode().catch(()=>{})));

 socket.send=()=>{};

 let simulationTime=24000;

 const from=Date.now()-simulationTime;

 Object.defineProperty(performance,'now',{value:()=>simulationTime});

 Date.now=()=>from+simulationTime;

 let v=317127;

 Math.random=()=>((v=(1664525*v+1013904223)>>>0)/4294967296);

 const roles=['shade','bloom','gale','blade'];

 const rosterStatus=()=>roles.map(role=>{

   const card=document.querySelector('.portrait-wrap[data-character='+role+']'),pic=card.querySelector('img');

   const a=card.getBoundingClientRect(),r=pic.getBoundingClientRect(),p=new URL(pic.currentSrc).pathname;

   if(!pic.complete || pic.naturalWidth!==512 || pic.naturalHeight!==1024 || p!=='/assets/roster/'+role+'.png')throw new Error('wrong portrait '+role);

   if(!pic.checkVisibility({opacityProperty:true,visibilityProperty:true})||r.width<60||r.height<140||a.x<0||a.y<0||a.right>innerWidth||a.bottom>innerHeight)throw new Error('portrait not visible '+role);

   return {role,selected:card.getAttribute('aria-pressed')==='true',path:p,rect:[r.x,r.y,r.width,r.height],card:[a.x,a.y,a.width,a.height]};

 });

 const must=(condition,label)=>{if(!condition)throw Error('asset check failed '+label)};
 const [layout,manifest]=await Promise.all(['/atlas-layout.json','/assets/animations/manifest.json'].map(path=>fetch(path).then(r=>r.json())));
 const imageCheck=(i,path)=>i?.complete&&i.naturalWidth&&i.naturalHeight&&new URL(i.currentSrc).pathname===path;
 must(loaded===9&&winterTrail.tiles.stats().fieldPages===9,'fields');
 must(imageCheck(summons,'/assets/summons.png')&&summons.naturalWidth===288&&summons.naturalHeight===192,'summon sheet');
 must(img.naturalWidth===1254&&img.naturalHeight===1254,'four-roads');
 for(const role of roles){
   must(imageCheck(heroArt(role)?.image,'/assets/animations/'+manifest.heroBases[role].src),role);
 }
 for(const key of ['spring','summer','autumn','winter']){
   must(explorationArt(key)?.image&&assets['terrain-tree-'+key]?.complete,key);
 }
 for(const kind of ['dragon','dog','spirit'])for(let i=0;i<4;i++)must(petArt(kind,i)?.image,kind);
 let frames=0,packed=0;
 for(const [key,entry] of Object.entries(manifest.animations)){
   let elapsed=0;
   for(const fr of entry.frames){
     const sprite=heroActionArt(key,elapsed+.01),clip=layout.combat.clips[fr.src];
     if(clip){
       must(imageCheck(sprite?.image,'/assets/combat-atlas.png')&&clip.join()===sprite.crop.join(),fr.src);
       packed++;
     }else must(imageCheck(sprite?.image,'/assets/animations/'+fr.src),fr.src);
     elapsed+=Math.max(1,Number(fr.durationMs)||100);
     frames++;
   }
 }
 must(frames===72,'actions');
 const art={summons:[summons.naturalWidth,summons.naturalHeight],heroes:roles.length,fieldPages:loaded,animations:Object.keys(manifest.animations).length,frames,packed};
 // Observe summon sprites drawn by the game, forwarding every call unchanged.
 let cells=0,worldRead=null,warning=null,slash=null;
 const originalText=ctx.fillText;
 ctx.fillText=function(txt,...args){
   if(typeof txt==='string'&&/^\d+\/\d+ · 难度/.test(txt))worldRead=txt;
   if(typeof txt==='string'&&/\s\s\d+\.\ds$/.test(txt))warning=txt;
   return originalText.call(this,txt,...args);
 };
 const originalDraw=ctx.drawImage;
 ctx.drawImage=function(image,...args){
   if(image===summons)cells|=1<<((args[0]/96)+(args[1]/96)*3);
   if(scene.name==='blade'&&image.src?.includes('/flow12/blade/attack'))slash=[image.src.split('/').at(-1),Math.sign(this.getTransform().a)];
   return originalDraw.call(this,image,...args);
 };
 const cssTime=new WeakMap();

 function advanceCSS(){

   document.documentElement.getBoundingClientRect();

   for(const a of document.getAnimations()){

    if(!cssTime.has(a)){

      a.pause();

      cssTime.set(a,simulationTime);

    }

    a.currentTime=simulationTime-cssTime.get(a);

   }

 }

 previousFrame=simulationTime-1000/30;fpsSince=simulationTime;

 if(scene.name==='roster'){

   document.querySelector('.mode-card[data-mode=solo]').click();

   document.querySelector('#preset-options [data-preset=standard]').click();

   await Promise.all(roles.map(role=>document.querySelector('.portrait-wrap[data-character='+role+'] img').decode()));

 } else {

   playerId='lead';character=scene.hero;

   receive({type:'room',room:{code:'',stage:0,hostId:'lead',players:[{id:'lead',character:scene.hero,name:'旅人甲',ready:true,connected:true}],status:'playing',difficulty:scene.difficulty||'normal',preset:'standard',aiCompanion:!!scene.ally,companionCharacter:scene.ally}});

 }

 window.shotStep=({f,row})=>{

   simulationTime=24000+f*1000/30;

   if(scene.name==='roster'){

    const who=({0:'shade',27:'bloom',56:'gale',85:'blade',114:'shade'})[f];

    if(who)document.querySelector('.portrait-wrap[data-character='+who+']').click();

   }else{

    row.state.net={tick:f+1,snapshotId:f+1,snapshotHz:30,serverTime:Date.now()};

    row.state.shoppingBy=[];row.state.pausedBy=[];

    receive({type:'state',state:row.state});

    if(f===0){for(let j=0;j<5;j++)canvas.dispatchEvent(new WheelEvent('wheel',{deltaY:-100,cancelable:true}));}

    joystickInput.x=row.input.x;joystickInput.y=row.input.y;

   }

   cells=0;worldRead=null;warning=null;slash=null;frame(simulationTime);advanceCSS();

   if(document.querySelector('.modal:not(.hidden)'))throw Error('unplanned modal');

   if(scene.name!=='roster'&&(!state||state.paused||$('game-screen').classList.contains('hidden')))throw Error('missing game');

   if(scene.name==='roster'){

     const portraits=rosterStatus();

     if(portraits.filter(x=>x.selected).length!==1 || !portraits.find(x=>x.selected&&x.role===character))throw Error('portrait badge mismatch');

     return {character,zoom:userZoom,portraits};

   }

   if(f>=scene.skip && !arrival.hidden)throw Error('arrival mask');

   const readings={gold:$('run-coins').textContent,hud:document.querySelector('#player-hud .hp-label')?.textContent,field:worldRead,refresh:lastHud===simulationTime};
   const detail=scene.name==='blade'?{serial:me().attackSerial,angle:me().attackAngle,slash,warning,shotClear:timerLabel?timerLabel.score>0:null,danger:dangerLayers.length}:null;
   return {character,zoom:userZoom,cells,readings,detail};

 };

 return {loaded,artReady,postfx:!!postfx,actorsReady,art};

};