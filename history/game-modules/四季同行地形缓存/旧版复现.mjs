import {TerrainTiles} from './备份-修改前/副本/source/app/public/render-cache.js';
import * as world from './备份-修改前/副本/source/app/public/world.js';
import {route,inspect} from './轨迹.mjs';
import assert from 'node:assert/strict';
const rows=[];
for(const [w,h,z] of [[1024,600,1],[1280,720,1],[1600,900,.82],[3840,2160,.82]]){
  const cache=new TerrainTiles({...world.WORLD,createSurface:(width,height)=>({width,height}),paint(){}});
  const frames=route(world,w,h,z);
  let center=0,edge=0,maxTiles=0,maxBuild=0,peakVisible=0,focus=0,hot=0;
  for(const [i,v] of frames.entries()){
    const before=cache.builds,drawn=new Set();
    cache.draw({drawImage(_,x,y){drawn.add([x/512,y/512].join(','));}},v);
    const m=inspect(world.WORLD,v,drawn);
    center+=m.centerMiss.length;
    if(i>=14)hot+=m.centerMiss.length;
    edge+=m.edgeMiss.length;focus+=Number(m.focusMiss);
    maxTiles=Math.max(maxTiles,cache.tiles.size);maxBuild=Math.max(maxBuild,cache.builds-before);peakVisible=Math.max(peakVisible,m.visible);
  }
  cache.clear();
  const after=cache.stats();
  assert(maxBuild<=2&&maxTiles<=24&&after.tiles===0&&after.bytes===0);
  rows.push({w,h,z,frames:frames.length,peakVisible,center,hot,edge,focus,maxTiles,maxBuild,after});
}
assert(rows.at(-1).hot>0);
console.log(JSON.stringify({test:'S07 original cache and world.js, allocation only (no timings)',rows},null,2));
