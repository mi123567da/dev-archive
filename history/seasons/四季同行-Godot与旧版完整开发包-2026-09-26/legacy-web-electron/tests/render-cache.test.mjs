import test from 'node:test';
import assert from 'node:assert/strict';
import {TerrainTiles,AdaptiveQuality,FrameStats} from '../public/render-cache.js';
test('terrain builds only visible tiles within a per-frame budget and evicts old surfaces',()=>{
 const drawn=[],surfaces=[];const cache=new TerrainTiles({width:4800,height:3200,size:512,limit:4,createSurface:(width,height)=>{const s={width,height};surfaces.push(s);return s;},paint:()=>{}});
 const ctx={drawImage:(s,x,y)=>drawn.push([s,x,y])},first={left:0,top:0,right:800,bottom:800};
 cache.draw(ctx,first,2);assert.equal(cache.stats().tiles,2);cache.draw(ctx,first,2);assert.equal(cache.stats().tiles,4);
 cache.draw(ctx,{left:3000,top:2000,right:3500,bottom:2400},2);assert.equal(cache.stats().tiles,4);assert.equal(surfaces.filter(s=>s.width===0).length,2);assert.equal(cache.stats().bytes,4*512*512*4);
 cache.clear();assert.equal(cache.stats().bytes,0);assert.ok(surfaces.every(s=>s.width===0));
});
test('edge tiles clip to world and oversized viewport cannot exceed budget',()=>{
 const cache=new TerrainTiles({width:650,height:520,limit:2,createSurface:(width,height)=>({width,height}),paint:()=>{}}),ctx={drawImage(){}};
 cache.draw(ctx,{left:510,top:510,right:800,bottom:800},9);assert.equal(cache.stats().tiles,2);assert.ok(cache.stats().bytes<=2*512*512*4);
 cache.draw(ctx,{left:0,top:0,right:10000,bottom:10000},9);assert.equal(cache.stats().tiles,2);
});
test('adaptive quality avoids rapidly alternating low/full transitions',()=>{
 const q=new AdaptiveQuality();let low=false;for(let i=0;i<3;i++)low=q.update(35,low,i*1000);assert.equal(low,true);
 for(let i=3;i<22;i++)low=q.update(180,low,i*1000);assert.equal(low,true);low=q.update(180,low,23000);assert.equal(low,false);
 for(let i=24;i<50;i++)low=q.update(35,low,i*1000);assert.equal(low,true);
 for(let i=50;i<120;i++)low=q.update(180,low,i*1000);assert.equal(low,true);
 q.reset();assert.equal(q.upgrades,0);
});
test('frame stats keep a bounded sample window and do not count long hidden gaps',()=>{
 const s=new FrameStats(3);for(const n of [16,16,16,20,2000])s.add(n,2);assert.equal(s.snapshot().frames,3);assert.equal(s.snapshot().p99FrameMs,20);
});
