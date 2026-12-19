import assert from 'node:assert/strict';
import {TerrainTiles as Original} from './备份-修改前/副本/source/app/public/render-cache.js';
import {TerrainTiles as Current} from './副本/source/app/public/render-cache.js';
import * as game from './副本/source/app/public/world.js';
import {route,inspect} from './轨迹.mjs';

function make(Cache,policy,settings={}){
  const surfaces=[], drawn=[];
  const cache=new Cache({...game.WORLD,policy,...settings,
    createSurface(width,height){
      assert(width>0&&height>0);
      const s={width,height};surfaces.push(s);
      return s;
    },
    paint(s,b){
      assert(!s.painted);
      assert.equal(s.width,b.width);assert.equal(s.height,b.height);
      assert(b.x>=0&&b.y>=0&&b.x+b.width<=cache.width&&b.y+b.height<=cache.height);
      s.painted=true;
    }
  });
  function step(view,budget){
    drawn.length=0;
    const last=new Map(cache.tiles),before=cache.builds;
    cache.draw({drawImage(s,x,y){
      const k=[x/cache.size,y/cache.size].join(',');
      assert(s.painted&&s.width&&s.height&&!drawn.includes(k));
      drawn.push(k);
      if(last.has(k))assert.equal(s,last.get(k).surface,'pan duplicated a resident');
    }},view,budget);
    assert(cache.tiles.size<=cache.limit);
    const added=cache.builds-before;
    assert(added<=(budget??2));
    for(const [k,tile] of last){
      if(cache.tiles.has(k))assert.equal(cache.tiles.get(k),tile);
      else assert(tile.surface.width===0&&tile.surface.height===0);
    }
    return {drawn:[...drawn],keys:[...cache.tiles.keys()],stats:cache.stats(),added};
  }
  function clear(){
    cache.clear();cache.clear();
    assert(surfaces.every(s=>s.width===0&&s.height===0));
    if(Cache===Current)assert.deepEqual(cache.stats(),{tiles:0,bytes:0,builds:0});
  }
  return {step,clear,cache};
}

const results=[];
for(const [w,h,z] of [[1024,600,1],[1280,720,1],[1600,900,.82],[3840,2160,.82]]){
  const original=make(Original),off=make(Current),on=make(Current,'center');
  const summary={w,h,z,frames:0,old:0,center:0,warmOld:0,warmCenter:0,oldEdge:0,newEdge:0,oldBuilds:0,newBuilds:0};
  for(const [i,v] of route(game,w,h,z).entries()){
    const a=original.step(v), b=off.step(v), c=on.step(v);
    assert.deepEqual(b,a,'default changed tile selection, order, residency or cost');
    summary.frames++;
    const m=inspect(game.WORLD,v,new Set(a.drawn)),n=inspect(game.WORLD,v,new Set(c.drawn));
    summary.old+=m.centerMiss.length;summary.center+=n.centerMiss.length;
    summary.oldEdge+=m.edgeMiss.length;summary.newEdge+=n.edgeMiss.length;
    summary.oldBuilds+=a.added;summary.newBuilds+=c.added;
    if(i>=14){summary.warmOld+=m.centerMiss.length;summary.warmCenter+=n.centerMiss.length;}
    if(n.visible>24&&i>=14)assert.equal(n.centerMiss.length,0);
    if(n.visible<=24)assert.deepEqual(c.drawn,a.drawn);
    assert(!n.focusMiss);
  }
  if(w===3840)assert(summary.warmOld>0&&summary.warmCenter===0);
  results.push(summary);
  original.clear();off.clear();on.clear();
}

// One screen shift inside a saturated cache. Nothing leaves the viewport,
// so the old algorithm's offscreen-only rule cannot recover the new focus.
const lean=make(Current,'center',{width:4096,height:2048,limit:4});
const entire={left:0,right:4096,top:0,bottom:2048};
lean.step(entire);lean.step(entire);
assert.equal(lean.step(entire).added,0);
const shifted={...entire,left:1535};
const found=lean.step(shifted);
assert.equal(found.drawn[0],'5,2');assert(found.added<=2);
for(let i=0;i<3;i++)lean.step(shifted);
assert.equal(lean.step(shifted).added,0);
lean.clear();

// Partial edge cells, zero-area viewport, exact grid boundaries, no-budget
// pause, two consecutive clears, and rebuild after clear.
const edge=make(Current,'center',{width:1025,height:1027});
const base={left:0,top:0,right:512,bottom:512};
assert.deepEqual(edge.step(base,0).drawn,[]);
assert.deepEqual(edge.step(base).drawn,['0,0']);
assert.deepEqual(edge.step({...base,left:512}).drawn,[]);
assert.deepEqual(edge.step({...base,top:512}).drawn,[]);
assert.deepEqual(edge.step({...base,left:-5,right:0}).drawn,[]);
assert.deepEqual(edge.step({left:1024,top:1024,right:1300,bottom:1300}).drawn,['2,2']);
assert.equal(edge.cache.stats().bytes,4*(512*512+3));
edge.clear();assert.equal(edge.step(base).added,1);edge.clear();

// Bounded deterministic sweep over different map sizes and budgets.
let seed=7,checks=0;
const random=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
for(const [width,height,size,limit] of [[4800,3200,512,24],[1666,1405,256,7],[3200,2700,512,1],[601,999,300,3]]){
  const c=make(Current,'center',{width,height,size,limit});
  for(let i=0;i<180;i++){
    const x=random()*width,y=random()*height,hw=random()*width/2+1,hh=random()*height/2+1;
    const v={left:x-hw,right:x+hw,top:y-hh,bottom:y+hh};
    const {drawn}=c.step(v);
    const key=[Math.floor(x/size),Math.floor(y/size)].join(',');
    assert(drawn.includes(key),'lost focus '+key);
    for(const id of drawn){
      const [gx,gy]=id.split(',').map(Number);
      assert(gx*size<v.right&&(gx+1)*size>v.left&&gy*size<v.bottom&&(gy+1)*size>v.top);
    }
    if(i%11===0)c.clear();
    checks++;
  }
  c.clear();
}
console.log(JSON.stringify({defaultMatchesFrames:results.reduce((n,r)=>n+r.frames,0),randomViews:checks,edgeAndRelease:true,results},null,2));
