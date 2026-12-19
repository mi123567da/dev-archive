// Optional 09c client view. Every solid is still an original 09c trunk or boulder.
import {WORLD,CAMP,REGIONS,regionAt} from './world.js';
import {TREE_OBSTACLES,ROCK_OBSTACLES} from './world.js';
const blocks=[...TREE_OBSTACLES,...ROCK_OBSTACLES];
import {TerrainTiles} from './render-cache.js';
import {explorationArt} from './sprite-art.js';

const TAU=2*Math.PI, size=512;
const createSurface=(w,h)=>{const c=document.createElement('canvas');c.width=w;c.height=h;return c};
const atlas=async name=>{const im=new Image();im.src='/assets/'+name;await im.decode();return im};
function oval(c,x,y,w,h,color){
  c.fillStyle=color;c.beginPath();c.ellipse(x,y,w,h,0,0,TAU);c.fill();
}
function seasonalCrown(tree,k,variant){
  const sheet=createSurface(tree.width,tree.height),c=sheet.getContext('2d');
  c.drawImage(tree,0,0);
  // Variant tint changes only opaque leaves. Preserve the painted bark and original alpha.
  const pixels=c.getImageData(0,0,tree.width,tree.height),a=pixels.data;
  for(let y=0;y<tree.height*.83;y++)for(let x=0;x<tree.width;x++){
    const i=(y*tree.width+x)*4;
    if(a[i+3]===0)continue;
    const illum=(a[i]+a[i+1]+a[i+2])/3, f=Math.max(0,Math.min(1,(.83-y/tree.height)*5))*(variant?.92:1);
    if(k===0){
      const petal=a[i]-a[i+1]>14&&a[i]>106;
      const t=petal?[1.48,1.21,1.41]:variant?[1.07,1.46,1.08]:[1.24,1.48,.96];
      for(let b=0;b<3;b++)a[i+b]*=1+f*(t[b]-1);
    }else if(k===1){
      a[i]*=1-f*(variant?.47:.42);a[i+1]*=1+f*(variant?.23:.12);a[i+2]*=1+f*.1;
      if(illum>120){a[i]+=f*23;a[i+1]+=f*27;}
    }else if(k===2){
      a[i]*=1+f*.14;a[i+1]*=1+f*(variant?.35:-.09);
    }else if(illum>100){
      a[i]+=f*24;a[i+1]+=f*23;a[i+2]+=f*18;
    }
  }
  c.putImageData(pixels,0,0);
  const foot=createSurface(tree.width,tree.height),f=foot.getContext('2d');
  f.drawImage(sheet,0,0);
  const fade=f.createLinearGradient(0,tree.height*.49,0,tree.height);
  fade.addColorStop(0,'#0000');fade.addColorStop(.46,'#0002');fade.addColorStop(.85,'#000d');fade.addColorStop(1,'#000');
  f.globalCompositeOperation='destination-in';f.fillStyle=fade;f.fillRect(0,0,tree.width,tree.height);
  return {sheet,foot};
}
export function obstacleView(o,winter){
  const isTree=o.kind==='tree'||o.id.startsWith('tree-'),index=regionAt(o.x,o.y).index;
  const angle=o.rotation??o.x*.018;
  const v=Math.sin(angle*8.65)*.5+.5;
  const age=o.r??(.74+.15*Math.cos(angle));
  // Low snow pines are still centred on the unchanged collision circles.
  const low=isTree&&!!winter&&index===3&&Math.hypot(o.x-winter.x,o.y-winter.y)<126;
  const height=low?Math.max(40,Math.min(75,o.y-winter.y-5)):isTree?o.radius*(5.8+(age-.55)*5+v*1.2):o.radius*2.36;
  const width=low?Math.max(o.radius*1.94,height*.66):height*(isTree?[.97,1.14,.86,.61][index]*(.96+.12*v):1.15);
  return {...o,isTree,low,index,width,height,flip:Math.cos(angle)<0?-1:1,variant:v>.5?1:0,cluster:low?0:age>.77?3:1};
}
// The trunk/rock footprint stays opaque and follows the authoritative centre.
// The crown fades while a player or a companion passes behind it.
export function canopyOpacity(o,actors) {
  let closest=1;
  for(const p of actors){
    const dx=Math.abs(p.x-o.x),dy=o.y-p.y;
    const sep=Math.max(dx-o.width*.43-18,dy-o.height-11,-dy-58);
    closest=Math.min(closest,Math.max(0,sep/32));
  }
  return o.low?.28+.72*closest:.46+.54*closest;
}
function root(c,o,rock,brush,actors){
  const {x,y,radius:r,width:w,height:h}=o;
  c.save();c.translate(x,y);
  const shadow=c.createRadialGradient(0,0,r*.22,0,0,r*1.9);
  shadow.addColorStop(0,'#1328239c');shadow.addColorStop(1,'#21302900');
  c.fillStyle=shadow;c.fillRect(-r*2,-r*2,r*4,r*4);
  oval(c,0,0,r,r,'#302c2196');
  c.beginPath();c.arc(0,0,r,.45,Math.PI-.45);c.lineWidth=1.4;c.strokeStyle='#cbb484ab';c.stroke();
  c.beginPath();c.arc(0,0,r-1.9,.32,Math.PI-.32);c.lineWidth=2.1;c.strokeStyle='#332d21b8';c.stroke();
  c.scale(o.flip,1);
  if(o.isTree){
    const {sheet:img,foot}=brush[o.index][o.variant],alpha=canopyOpacity(o,actors);
    const lower=img.height*.8;
    // Adjacent saplings are low tufts within the foot. They never add an independent collision.
    for(let j=0;j<o.cluster;j++){
      const dx=(o.cluster===1?0:j-1)*r*.62,sz=(j===1?1.14:.81)*r;
      c.drawImage(img,0,0,img.width,lower*.71,dx-sz*.5,-sz*.37,sz,sz*.83);
    }
    if(alpha<1)c.drawImage(foot,-w*.5,-h+5,w,h);
    c.globalAlpha=alpha;
    c.drawImage(img,-w*.5,-h+5,w,h);
  }else{
    c.drawImage(rock,-w*.5,-h+6,w,h);
    c.drawImage(rock,r*.28,-4,r*.67,r*.54);
    c.drawImage(rock,-r*.77,1,r*.51,r*.4);
  }
  c.restore();
}
// Local coordinates relative to the authoritative discovery point.
// Even the carved plinth itself must still be inside the interaction circle.
export function siteLayout(site){
  const winter=site.season==='winter';
  return {x:winter?54:0,foot:winter?-63:23,h:({spring:136,summer:162,autumn:125,winter:137})[site.season],winter};
}
export function siteLabel(site,actors,labelY,crowded){
  if(site.season!=='winter')return;
  for(const [x,y] of [[0,92],[-126,-8],[153,66],[0,-216],[0,147]]){
    if(!actors.some(a=>Math.abs(a.x-site.x-x)<117&&a.y-site.y>y-40&&a.y-site.y<y+126))return {x,y};
  }
  return false;
}
// In a north/south queue the front player’s name and health can run over the rear player.
// Offset only the local labels, with a fine leader to retain ownership.
export function nameSlot(p,actors,sites){
  const s=sites?.find(a=>a.season==='winter');
  if(!s||Math.abs(p.x-s.x)>175||Math.abs(p.y-s.y)>170)return null;
  const rear=actors.find(q=>q.id!==p.id&&Math.abs(q.x-p.x)<61&&q.y<p.y-55&&q.y>p.y-178);
  if(!rear)return null;
  const left=p.x>=s.x+3||rear.x>p.x+9;
  return {x:left?-77:77,y:p.y-s.y<0?70:48};
}
function iceInlay(c,x,y){
  // A short approach connects the plinth to the centre. No extra collision.
  c.save();
  for(let i=5;i>0;i--){
    const t=i/6,k=Math.sin(i*14);
    c.save();c.translate(x*t+4*k,y*t);c.rotate(.24+.15*k);
    const b=7+i*.91;
    c.beginPath();c.moveTo(-b,-1);c.lineTo(-b+2,-3);c.lineTo(b*.67,-4.5);
    c.lineTo(b+2,-1);c.lineTo(b-1,3);c.lineTo(-b*.62,4+k);c.closePath();
    c.fillStyle='#34516375';c.fill();c.translate(-1,-1.8);
    c.beginPath();c.moveTo(-b,-1);c.lineTo(-b+3,-3.7);c.lineTo(b*.67,-4);
    c.lineTo(b+1,-1);c.lineTo(b-2,2);c.lineTo(-b*.62,3+k);c.closePath();
    c.fillStyle=i%2?'#b0cfdbaf':'#d7eaedaf';c.fill();
    c.beginPath();c.moveTo(-b+2,-3);c.lineTo(b*.67,-4.1);
    c.strokeStyle='#effbffd4';c.lineWidth=1;c.stroke();
    c.restore();
  }
  c.scale(.75,.49);
  oval(c,0,0,29,29,'#20405e42');
  for(let j=0;j<8;j++){
    c.rotate(TAU/8);
    c.beginPath();c.moveTo(0,-28);c.lineTo(4,-15);c.lineTo(0,-5);c.lineTo(-4,-15);c.closePath();
    c.strokeStyle='#30495eab';c.lineWidth=1.35;c.stroke();c.fillStyle=j%2?'#80b4c9aa':'#e2f4fbbb';c.fill();
  }
  c.restore();
}
const plate=createSurface(256,256);
const pen=plate.getContext('2d');
export function drawSiteArt(c,site,actors,ready=true){
  const art=explorationArt(site.season);if(!art)return false;
  const {x,foot,h,winter}=siteLayout(site),w=h*art.crop[2]/art.crop[3];
  c.save();
  if(winter)iceInlay(c,x,foot);
  c.translate(x,foot);
  oval(c,0,-6,w*.55,14,'#10272954');
  c.globalAlpha=ready?1:.63;
  // Only soften the portion of the painted monument underneath a body or its nameplate.
  // Work in a dedicated transparent plane; never erase the ground or an interaction marker.
  const overlaps=actors.filter(a=>Math.abs(a.x-site.x-x)<w/2+61&&a.y-site.y-foot>=-h-17&&a.y-site.y-foot<130);
  if(overlaps.length){
    pen.setTransform(1,0,0,1,0,0);pen.clearRect(0,0,256,256);
    pen.save();pen.translate(128,229);
    pen.drawImage(art.image,...art.crop,-w/2,-h,w,h);
    pen.globalCompositeOperation='destination-out';
    for(const a of overlaps){
      pen.save();pen.translate(a.x-site.x-x,a.y-site.y-foot-47);pen.scale(1,1.39);
      const fade=pen.createRadialGradient(0,0,29,0,0,60);
      fade.addColorStop(0,'rgba(0,0,0,.94)');fade.addColorStop(.42,'rgba(0,0,0,.8)');fade.addColorStop(1,'rgba(0,0,0,0)');
      pen.fillStyle=fade;pen.fillRect(-61,-61,122,122);pen.restore();
    }
    pen.restore();c.drawImage(plate,-128,-229);
  }else c.drawImage(art.image,...art.crop,-w/2,-h,w,h);
  c.restore();return true;
}


function campRing(c){
  c.save();c.translate(CAMP.x,CAMP.y);
  const ring=c.createRadialGradient(0,0,0,0,0,CAMP.radius);
  ring.addColorStop(0,'#f4dca28c');ring.addColorStop(1,'#c5b9916d');
  oval(c,0,0,CAMP.radius,CAMP.radius,ring);
  c.beginPath();c.arc(0,0,CAMP.radius,0,TAU);c.strokeStyle='#524636b5';c.lineWidth=5;c.stroke();
  c.strokeStyle='#fff2ca';c.lineWidth=2.4;c.stroke();
  c.restore();
}
// Static terrain is pre-composited in nine lossless, integer-aligned cells.
// The camp comes first. Only the moving canopy, effects and actors are live.
// A low-resolution overview covers distant cells as their full art arrives.
async function fieldPages(){
  const width=1600,height=1068,pages=new Map();
  let generation=0;
  async function cell(i){
    const col=i%3,row=Math.floor(i/3);
    const img=await atlas('fields/r'+row+'c'+col+'.png');
    if(img.width!==width||img.height!==Math.min(height,WORLD.height-row*height))throw Error('战场分块尺寸不符');
    pages.set(i,{img,x:col*width,y:row*height});
    generation++;
  }
  const [vista,mini]=await Promise.all([atlas('fields/vista.png'),atlas('fields/mini.png'),cell(4)]);
  const settled=(async()=>{
    // Two independent decoders: a slow page must not stall the rest of the map.
    const queue=[1,3,5,7,0,2,6,8],missing=[];
    async function worker(){
      while(queue.length){
        const i=queue.shift();
        try{await cell(i);}catch{missing.push(i);}
      }
    }
    await Promise.all([worker(),worker()]);
    // Only damaged pages need the original layers. Keep the overview until the repair is complete.
    if(missing.length)try{
      const {ground,environment}=await fullTerrain();
      for(const i of missing){
        const x=i%3*width,y=Math.floor(i/3)*height,h=Math.min(height,WORLD.height-y);
        const img=createSurface(width,h),b=img.getContext('2d',{alpha:false,willReadFrequently:true});
        for(const source of [ground,environment])b.drawImage(source,x,y,width,h,0,0,width,h);
        pages.set(i,{img,x,y});
        generation++;
      }
    }catch(error){console.warn('战场分块暂时使用全景图',error.message);}
    return pages.size;
  })();
  const slab=createSurface(1,1);
  let last='',builds=0;
  const tiles={stats:()=>({tiles:pages.size,builds,bytes:slab.width*slab.height*4,fieldPages:pages.size})};
  function floor(c,view){
    // Keep all joins in integer world space, then scale the slab exactly once.
    const left=Math.max(0,Math.floor((view.left-3)/size)*size),top=Math.max(0,Math.floor((view.top-3)/size)*size);
    const right=Math.min(WORLD.width,Math.ceil((view.right+3)/size)*size),bottom=Math.min(WORLD.height,Math.ceil((view.bottom+3)/size)*size);
    if(left>=right||top>=bottom)return;
    const key=[left,top,right,bottom,generation].join(',');
    if(key!==last){
      const w=right-left,h=bottom-top;
      if(slab.width!==w||slab.height!==h){slab.width=w;slab.height=h;}
      const b=slab.getContext('2d',{alpha:false});
      b.setTransform(1,0,0,1,-left,-top);
      if(pages.size<9)b.drawImage(vista,0,0,WORLD.width,WORLD.height);
      for(const {img,x,y} of pages.values()){
        const l=Math.max(left,x),t=Math.max(top,y),r=Math.min(right,x+img.width),d=Math.min(bottom,y+img.height);
        if(l<r&&t<d)b.drawImage(img,l-x,t-y,r-l,d-t,l,t,r-l,d-t);
      }
      builds++;last=key;
    }
    c.drawImage(slab,left,top);
  }
  return {floor,mini,tiles,settled};
}
async function fullTerrain(){
  const [ground,environment]=await Promise.all(['B-ground.webp','B-environment.webp'].map(atlas));
  for(const layer of [ground,environment])if(layer.width!==WORLD.width||layer.height!==WORLD.height)throw Error('B atlas size');
  return {ground,environment};
}
export async function loadBranchTerrain(){
  const [field,rock,...trees]=await Promise.all([fieldPages().catch(fullTerrain),...['terrain-rock-v2.png',...REGIONS.map(r=>'terrain-tree-'+r.id+'-v2.png')].map(atlas)]);
  const brush=trees.map((tree,k)=>[seasonalCrown(tree,k,0),seasonalCrown(tree,k,1)]);
  let props=null, keyedBy=null;
  function place(sites){
    const winter=sites?.find(s=>s.season==='winter'),key=winter?[winter.x,winter.y].join(','):'';
    if(key!==keyedBy){
      props=blocks.map(o=>obstacleView(o,winter)).sort((a,b)=>a.y-b.y);
      keyedBy=key;
    }
    return props;
  }
  place([]);
  const live={scenery,get props(){return props},drawSiteArt,siteLabel,nameSlot,place};
  if(field.floor)return Object.assign(live,field);
  const {ground,environment}=field;
  const tiles=new TerrainTiles({width:WORLD.width,height:WORLD.height,size,limit:28,createSurface,
    paint:(surface,{x,y,width,height})=>{
      const c=surface.getContext('2d');
      c.drawImage(ground,x,y,width,height,0,0,width,height);
      c.drawImage(environment,x,y,width,height,0,0,width,height);
    }});
  // Cache an integer-aligned world window, then scale it once. Subpixel scrolling cannot expose tile edges.
  const slab=createSurface(1,1),mini=createSurface(300,200);
  const m=mini.getContext('2d');m.drawImage(ground,0,0,300,200);m.drawImage(environment,0,0,300,200);
  let stamp='';
  function floor(c,view,mode='both'){
    if(mode!=='both'){
      if(mode!=='environment')c.drawImage(ground,0,0);
      if(mode!=='ground')c.drawImage(environment,0,0);
      return;
    }
    const left=Math.max(0,Math.floor((view.left-3)/size)*size),top=Math.max(0,Math.floor((view.top-3)/size)*size);
    const right=Math.min(WORLD.width,Math.ceil((view.right+3)/size)*size),bottom=Math.min(WORLD.height,Math.ceil((view.bottom+3)/size)*size);
    const key=[left,top,right,bottom].join(',');
    if((right-left)*(bottom-top)>size*size*28){c.drawImage(ground,0,0);c.drawImage(environment,0,0);return;}
    if(stamp!==key){
      slab.width=right-left;slab.height=bottom-top;
      const b=slab.getContext('2d');b.translate(-left,-top);
      tiles.draw(b,{left,top,right:right-.1,bottom:bottom-.1},28);
      stamp=key;
    }
    c.drawImage(slab,left,top);
  }
  function scenery(c,view,actors,sites){
    place(sites);
    if(CAMP.x+210>view.left&&CAMP.x-210<view.right&&CAMP.y+210>view.top&&CAMP.y-210<view.bottom)campRing(c);
    for(const o of props){
      if(o.x+o.width<view.left||o.x-o.width>view.right||o.y+50<view.top||o.y-o.height>view.bottom)continue;
      root(c,o,rock,brush,actors);
    }
    c.save();c.strokeStyle='#253b32';c.lineWidth=21;c.strokeRect(0,0,WORLD.width,WORLD.height);
    c.strokeStyle='#ebdfabbb';c.lineWidth=2;c.strokeRect(14,14,WORLD.width-28,WORLD.height-28);c.restore();
  }
  return Object.assign(live,{floor,scenery,tiles,mini,ground,environment});
}


