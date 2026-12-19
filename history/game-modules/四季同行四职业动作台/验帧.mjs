import fs from 'node:fs';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
import assert from 'node:assert/strict';
import './实测.js';
import './骨骼.js';
import './绘制.js';
process.chdir(path.dirname(fileURLToPath(import.meta.url)));
const {gait,pose,add,sub,len,r2,hint}=StageMotion;
const {legacy}=StageDraw;
const csv=rows=>'\uFEFF'+rows.map(r=>r.map(v=>'"'+String(v??'').replaceAll('"','""')+'"').join(',')).join('\r\n')+'\r\n';
const {px,py,dirs}=REPLAY, total={};
const times=REPLAY.wind.map(a=>[a.label,a.state,a.live,a.total,a.revive,a.cd,hint(a)]);
assert(times[0].at(-1).includes('按 R'));assert(!times.slice(1).some(r=>r.at(-1).includes('按 R')));assert(!times.at(-1).at(-1));
fs.writeFileSync('运行记录/1218/S21/风灵提示.csv',csv([['时点','局状态','存活','持有','复活秒','R冷却秒','样板提示'],...times]));
for(const [id,h] of Object.entries(REPLAY.heroes)){
 const rows=[['子单','动作','初向','帧0起','毫秒','帧长ms','分段','状态','事件','可换槽实测','承重','承重漂移','世界X','世界Y','身向度','出手度','左脚X','左脚Y','右脚X','右脚Y','辅手X','辅手Y','执具X','执具Y','髋X','髋Y','摆幅','剩余秒','旧层','旧帧0起','救援进度','已救起']];
 const book=[['子单','职业','动作键','动作','初向','帧数','帧长ms','生效帧','接触帧','片末世界X','片末世界Y','回放定位']];
 const stats={frames:0,takes:0,planted:0,slip:0,leg:0,footJump:0,handReach:0,rescues:0,contacts:0,events:0,aimError:0};
 for(const [key,c] of Object.entries(h.clips)){
   for(const [d,t] of c.takes.entries()){
     const plan=gait(id,key,t.frames), order=h.job+'-'+key+'-'+d;
     stats.takes++;stats.events+=t.events.length;
     const end=t.frames.at(-1);
     book.push([order,h.name,key,c.name,dirs[d],t.frames.length,1000/60,t.uses.map(q=>q[0]).join(' '),t.hits.map(q=>q[0]).join(' '),px+end.xy[0],py+end.xy[1],'动作台.html#'+[id,key,d,t.uses[0]?.[0]||0].join('/')]);
     let prev;
     for(const [f,r] of t.frames.entries()){
       const p=pose(id,key,t,f,plan),leg=legacy(id,key,t,f);
       const coords=[...p.hands,...p.feet,p.chest,p.pelvis,p.head].flat();
       assert(coords.every(Number.isFinite)&&coords.every(n=>n>=-104&&n<92));
       let slip;
       if(prev){
         stats.footJump=Math.max(stats.footJump,...p.feet.map((v,i)=>len(sub(prev.feet[i],v))));
         if(p.step===prev.step&&p.step>=0){
           const i=p.support==='左'?0:1;
           slip=len(sub(add(p.feet[i],p.root),add(prev.feet[i],prev.root)));
           assert.equal(p.support,prev.support);assert.equal(plan[f].lift[i],0);assert(slip<1e-5);
           stats.planted++;stats.slip=Math.max(stats.slip,slip);
         }
       }
       stats.leg=Math.max(stats.leg,...p.legs.map(l=>len(sub(l[2],l[0]))));
       stats.handReach=Math.max(stats.handReach,...p.arms.map(l=>len(sub(l[2],l[0]))));
       const strike=t.uses.find(u=>u[0]===f);
       if(strike){
         assert.equal(p.stage,'生效');assert.equal(p.use.slot,strike[1]);assert.equal(p.ang,strike[2]);
         if(id==='gale'&&strike[1]==='utility')assert(Math.abs(p.hands[1][0]-p.head[0])>=13);
         if(id==='shade'&&strike[1]!=='utility')assert(p.hands[0][1]-p.head[1]>=12.99);
         const direction=(key==='split'?d+2:d)*Math.PI/4;
         stats.aimError=Math.max(stats.aimError,Math.abs(Math.atan2(Math.sin(p.ang-direction),Math.cos(p.ang-direction))));
       }
       if(key==='rescue'&&t.hits.some(a=>a[0]===f)){
        const hit=t.hits.find(a=>a[0]===f);
        assert.deepEqual(hit.slice(1,3),r.ally.slice(0,2));assert.equal(hit[5],!r.ally[2]);
        stats.contacts++;if(hit[5])stats.rescues++;
       }
       const event=t.events.find(e=>e[0]===f)?.[1]||'';
       const sampled=p.use?.slot!=='attack'&&[0,1,3,6,9,12,18,24,30,38,39,40].includes(p.use?.delta);
       const canvas=([x,y])=>[r2(96+x),r2(130+y)];
       rows.push([order,c.name,dirs[d],f,r2(f*1000/60),1000/60,p.step,p.stage,event,sampled?'异槽满足前置可接':'',p.support,slip==null?'':r2(slip),r2(r.xy[0]+px),r2(r.xy[1]+py),r2(r.dir*180/Math.PI),r2(p.ang*180/Math.PI),...p.feet.flatMap(canvas),...p.hands.flatMap(canvas),...canvas(p.pelvis),r2(p.hem),r.remaining,leg.key,leg.i,key==='rescue'?r.ally[3]:'',key==='rescue'&&!r.ally[2]?'是':'']);
       stats.frames++;prev=p;
     }
   }
 }
 assert.equal(stats.rescues,8);assert(stats.leg<=38&&stats.handReach<=26&&stats.footJump<9&&stats.aimError<.001);
 const dir='运行记录/1218/'+h.job+'/';
 fs.writeFileSync(dir+'逐帧.csv',csv(rows));fs.writeFileSync(dir+'子单.csv',csv(book));
 total[h.job]=stats;console.log(h.job,JSON.stringify(stats));
}
fs.writeFileSync('运行记录/1218/关节复验.json',JSON.stringify(total,null,2)+'\n');
