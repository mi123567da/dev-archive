import fs from 'node:fs';
import assert from 'node:assert/strict';
import {TREE_OBSTACLES,ROCK_OBSTACLES,seasonWeights,regionAt,CAMP,WORLD} from './行路样板/source/app/public/world.js';
import {moveAgainstObstacles} from './行路样板/source/app/public/collision.js';
import {EXPLORATION_SITES} from './行路样板/source/app/game.js';
const prefix='运行记录/1218-行路/', out=(p,data)=>fs.writeFileSync(p,JSON.stringify(data,null,2)+'\n');
import {blocks as obstacles,clearance} from './行路样板/source/app/public/navigation.js';
const b=JSON.parse(fs.readFileSync('备份-修改前/实码复验.json','utf8').replace(/^\uFEFF/, '')).runs.find(r=>r.kind==='branch'&&r.mode==='standard'&&r.down===0);
const nearest=(x,y)=>obstacles.map(o=>({o,gap:Math.hypot(o.x-x,o.y-y)-o.radius-22})).sort((a,b)=>a.gap-b.gap)[0];
const original=b.steps.filter(s=>['分流','再分流','首领前沿','先行回营','双人回营'].includes(s.name)).flatMap(s=>s.paths).filter(p=>p.length>1);
const point=([x,y])=>({x,y});
const handoff=JSON.parse(fs.readFileSync('备份-修改前/S14交件/坐标.json','utf8'));
assert.deepEqual(handoff.WORLD,WORLD);
assert.deepEqual(handoff.CAMP,CAMP);
assert.deepEqual(handoff.sites,EXPLORATION_SITES);
assert.equal(handoff.blocks.length,obstacles.length);
for (const o of obstacles){
  const given=handoff.blocks.find(v=>v.id===o.id);
  for(const key of ['x','y','radius','projectileRadius'])assert.ok(Math.abs(o[key]-given[key])<1e-6,o.id);
}
const branchRun=handoff.runs.find(r=>r.mode==='standard'&&r.down===0);
const branches=branchRun.steps.filter(s=>['分流','再分流','首领前沿','先行回营','双人回营'].includes(s.name)).flatMap(s=>s.paths).filter(p=>p.length>1);
assert.equal(branches.length,original.length);
for(let i=0;i<branches.length;i++){
  assert.deepEqual(branches[i][0],original[i][0]);
  assert.deepEqual(branches[i].at(-1),original[i].at(-1));
}
const paths=branches.map((points,index)=>{
  let min=Infinity,closest,maxCorrection=0,n=0;
  for(let i=1;i<points.length;i++){
    const [x,y]=points[i-1],[u,v]=points[i],count=Math.ceil(Math.hypot(x-u,y-v)/4);
    let prev={x,y};
    for(let j=0;j<=count;j++){
      const px=x+(u-x)*j/count,py=y+(v-y)*j/count,q=nearest(px,py);
      const pos=moveAgainstObstacles({x:px,y:py},prev.x,prev.y);
      maxCorrection=Math.max(maxCorrection,Math.hypot(pos.x-px,pos.y-py));prev=pos;
      if(q.gap<min){min=q.gap;closest=q.o.id;} n++;
    }
  }
  assert.ok(min>0&&maxCorrection<1e-5);
    const exact=Math.min(...points.slice(1).flatMap((q,i)=>obstacles.map(o=>clearance(point(points[i]),point(q),o))));
  assert.ok(exact>0);
  return {points,original:original[index],closest,minClearance:+min.toFixed(3),exactClearance:exact,maxCorrection,samples:n};
});
const sites=EXPLORATION_SITES.map(s=>({...s,weights:seasonWeights(s.x,s.y)}));
for(const site of sites)assert.ok(paths.some(({points})=>points.some(([x,y])=>x===site.x&&y===site.y)));
const probeKeys=[[720,585],[2711,1412],[3762,777],[3598,2324],[1746,1995],[702,2626]];
const probes=probeKeys.map(([x,y],i)=>{
  const {o,gap}=nearest(x,y),p=moveAgainstObstacles({x,y});
  assert.equal(o.id.split('-')[0],i===2?'rock':'tree');
  assert.ok(Math.abs(Math.max(0,-gap)-Math.hypot(p.x-x,p.y-y))<1e-5);
  return {card:'S-C0'+(i+1),x,y,season:regionAt(x,y).id,obstacle:o,gap,corrected:p,offset:Math.hypot(p.x-x,p.y-y)};
});
const borders=[[0,1],[1,2],[2,3],[3,0]].map(([from,to])=>{
  const a=sites[from],b=sites[to],n=Math.ceil(Math.hypot(b.x-a.x,b.y-a.y)),at=t=>seasonWeights(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t);
  let prev=at(0),delta=0;
  for(let i=1;i<=n;i++){const w=at(i/n);assert.ok(Math.abs(w.reduce((x,y)=>x+y,0)-1)<1e-10);delta=Math.max(delta,...w.map((v,k)=>Math.abs(v-prev[k])));prev=w;}
  return {from:a.season,to:b.season,samples:n,maxWeightChange:delta};
});
out(prefix+'S15/B线净距.json',paths);out(prefix+'S16/四境权重.json',{sites,borders});
out(prefix+'S17/六点实偏.json',probes);
out('行路样板/source/app/public/branch.json',{world:WORLD,camp:CAMP,branches,sites,probes});
console.log({paths:paths.length,samples:paths.reduce((a,p)=>a+p.samples,0),min:Math.min(...paths.map(p=>p.minClearance)),sites:sites.map(s=>s.name),obstacles:obstacles.length,offset:probes.map(p=>p.offset.toFixed(2))});


