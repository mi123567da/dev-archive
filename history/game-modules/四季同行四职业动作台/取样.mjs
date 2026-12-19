// 只调用副本公开接口。每条录像用独立内存世界，无服务器、存档和网络。
import {createGame,activateAbility,setInput,lockTarget,tick,spawnEnemy} from './对照源/game.js';
import {characters} from './对照源/content.js';
import {hurtPet} from './对照源/pets.js';
import {createHeroAnimationState} from './对照源/public/presentation.js';
import {RIG} from './对照源/public/hero-rig.js';
import fs from 'node:fs';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
process.chdir(path.dirname(fileURLToPath(import.meta.url)));

const fps=60, px=3250, py=1300, release=12;
const dirs=['东','东南','南','西南','西','西北','北','东北'];
const ids=['shade','bloom','gale','blade'], slots=['primary','secondary','utility'];
const titles={idle:'待机',walk:'行走',brake:'急停',turn:'转向',hurt:'受击',down:'倒地',rescue:'救援',attack:'普攻',chain:'三段连击',switch:'切招',corridor:'花影回廊',split:'异向追射'};
const manifest=JSON.parse(fs.readFileSync('对照源/public/assets/animations/manifest.json'));
const rnd=n=>Math.round(n*1000)/1000;
const point=p=>[rnd(p.x-px),rnd(p.y-py)];
const csv=rows=>'\uFEFF'+rows.map(r=>r.map(x=>'"'+String(x??'').replaceAll('"','""')+'"').join(',')).join('\r\n')+'\r\n';
function newWorld(id,d,pair=false){
 const players=[{id:'a',name:'甲',character:id}];
 if(pair)players.push({id:'b',name:'乙',character:id==='shade'?'bloom':'shade'});
 const g=createGame({seed:1218,players}), [p,b]=g.players;
 // 场景夹具仅冻结自动刷怪和无关普攻，主动技能状态与冷却原样计算。
 g.spawnBudget=-1000;
 for(const a of g.players){Object.assign(a,{x:px,y:py,facingX:Math.cos(d),facingY:Math.sin(d)});a.skills[0].cooldown=100;}
 if(b){b.x+=Math.cos(d)*96;b.y+=Math.sin(d)*96;}
 return {g,p,b};
}
function strike(g,p,damage){
 g.projectiles.push({id:'fixture',x:p.x,y:p.y,vx:0,vy:0,ttl:.1,radius:4,damage,enemy:true,kind:'star'});
}
const output={fps,dirs,px,py,manifest,rig:RIG,heroes:{}};
function sample(id,mode,di){
 const d=di*Math.PI/4, dx=Math.cos(d),dy=Math.sin(d);
 const pair=['down','rescue','corridor'].includes(mode);
 const {g,p,b}=newWorld(id,d,pair);
 const auto=['attack','chain','rescue'].includes(mode);
 const cast=slots.includes(mode)||['switch','corridor','split'].includes(mode);
 const mobile=id==='gale'&&slots.includes(mode);
 let target;
 if(mode==='rescue'){
   strike(g,b,9999); tick(g,1/fps);assert(b.dead&&b.reviveProgress===0);
   assert(lockTarget(g,'a','b'));target=b;
 }else if(auto){
   target=spawnEnemy(g,'grunt',{x:px+dx*96,y:py+dy*96,force:true});
   Object.assign(target,{hp:999,maxHp:999,frozen:10});
   assert(lockTarget(g,'a',target.id));
 }
 if(mode==='corridor'){b.x=px-115*dx;b.y=py-115*dy;}
 if(id==='gale'&&['secondary','primary'].includes(mode)){
   assert(activateAbility(g,'a','utility'));for(let i=0;i<45;i++)tick(g,1/fps);
 }
 const old=createHeroAnimationState();old.ingest(p,0);
 const frames=[],events=[],hits=[],uses=[];
 let limit=({idle:96,walk:66,brake:66,turn:70,hurt:50,down:60,rescue:500,attack:42,chain:76,corridor:85})[mode]||64;
 let atk=0,prev=p.attackSerial,revived=false,contact=null;
 for(let f=0;f<limit;f++){
   const notes=[];
   const move=mode==='walk'||mobile||mode==='brake'&&f<30||mode==='turn';
   const theta=mode==='turn'?d+Math.max(0,Math.min(1,(f-20)/16))*Math.PI:d;
   const speed=move?(mobile?.57:.8):0;
   setInput(g,'a',{x:speed*Math.cos(theta),y:speed*Math.sin(theta)});
   if(f===release&&(mode==='hurt'||mode==='down'))strike(g,p,mode==='down'?9999:22);
   if(f===release&&auto)p.skills[0].cooldown=0;
   const before=g.sequence;
   if(f)tick(g,1/fps);
   if(auto&&p.attackSerial>prev){
     atk++;prev=p.attackSerial;uses.push([f,'attack',rnd(p.attackAngle),atk]);
     notes.push('普攻 '+atk);if(mode==='attack'||mode==='chain'&&atk===3)p.skills[0].cooldown=100;
   }
   if(mode==='brake'&&f===30)notes.push('松开方向');
   if(mode==='turn'&&(f===20||f===36))notes.push(f===20?'开始转向':'反向完成');
   if(f===release&&['hurt','down'].includes(mode)){
     assert.equal(p.dead,mode==='down');assert(p.hp<p.maxHp);
     notes.push(mode==='down'?'生命归零':'受击扣血');
   }
   if(cast&&(f===release||mode==='switch'&&f===release+9)){
     const slot=mode==='switch'?(f===release?'primary':'utility'):slots.includes(mode)?mode:'primary';
     const split=mode==='split';
     if(id==='shade'&&slot==='primary')setInput(g,'a',{x:dx,y:dy});
     const aim={x:p.x+dx*(split?230:265)-(split?dy*230:0),y:p.y+dy*(split?230:265)+(split?dx*230:0)};
     const start=point(p),oldCast=p.castSerial;
     assert(activateAbility(g,'a',slot,aim));
     setInput(g,'a',{x:speed*dx,y:speed*dy});
     const angle=oldCast!==p.castSerial?p.castAngle:Math.atan2(p.facingY,p.facingX);
     uses.push([f,slot,rnd(angle),1]);
     const dist=Math.hypot(p.x-px-start[0],p.y-py-start[1]);
     if(id==='shade'&&slot==='primary'||id==='blade'&&slot==='secondary'){
       assert(Math.abs(dist-(id==='shade'?230:265))<.001);
       assert(Math.hypot(p.x-px-dx*dist,p.y-py-dy*dist)<.001);
       notes.push('落点 '+rnd(dist));
     }
     if(id==='shade'&&slot==='secondary')assert.equal(g.projectiles.length,3);
     if(id==='bloom'&&slot==='secondary')assert.equal(g.projectiles[0].kind,'seed');
     if(slot==='utility')assert(id==='gale'?p.spiritCount===1:p.shield>0);
     if(id==='gale'&&slot==='secondary')assert(p.petBuffUntil>g.elapsed);
     if(id==='blade'&&slot==='primary')assert(g.effects.some(e=>e.kind==='bladeSlash'));
     if(id==='bloom'&&slot==='primary')assert(g.zones.some(z=>z.kind==='garden'));
     if(id==='shade'&&slot==='primary')assert(Math.abs(g.projectiles[0].angle-angle)<1e-8);
     notes.unshift((f===release?'生效 ':'覆盖收势 ')+characters.find(c=>c.id===id).abilities.find(a=>a.slot===slot).name);
   }
   if(mode==='corridor'&&f===25){
     setInput(g,'b',{x:dx,y:dy});assert(activateAbility(g,'b','primary'));
     assert(Math.hypot(b.x-px-115*dx,b.y-py-115*dy)<.001);
     assert(g.zones.some(z=>z.kind==='corridor'));setInput(g,'b',{});notes.push('影步穿庭 · 回廊成立');
   }
   for(const e of g.effects)if(e.source==='rescue'&&Number(e.id.replace(/\D/g,''))>before){
     assert(Math.hypot(e.x-b.x,e.y-b.y)<.001);
     contact=[f,...point(e),e.amount,rnd(b.reviveProgress),!b.dead];
     hits.push(contact);notes.push('救援命中 +'+e.amount);
     if(!b.dead){assert(b.invulnerable>2.9);revived=true;limit=f+32;notes.push('起身保护');p.skills[0].cooldown=100;}
   }
   if(cast&&f===uses.at(-1)?.[0]+39){assert(p.actionTime<1e-7);notes.push('动作计时结束');}
   if(notes.length)events.push([f,notes.join(' · ')]);
   const track=old.ingest(p,f/fps);
   frames.push({
     xy:point(p),dir:rnd(Math.atan2(p.facingY,p.facingX)),hp:rnd(p.hp),dead:p.dead,
     shield:rnd(p.shield),remaining:rnd(p.actionTime),old:track?[track.key,track.elapsedMs,rnd(track.angle)]:null,
     spirit:p.spiritCount,shots:g.projectiles.filter(b=>!b.enemy).map(b=>[...point(b),b.kind,rnd(b.angle)]),
     ...(b&&mode!=='down'?{ally:[...point(b),b.dead,rnd(b.reviveProgress),b.reviveRequired]}:{}),
     ...(g.zones.length?{zones:g.zones.map(z=>[z.kind,...point(z),z.radius,rnd(z.x2-px)||0,rnd(z.y2-py)||0])}:{}),
     ...(g.pets.length?{pets:g.pets.map(p=>[...point(p),p.hp>0,p.boosted])}:{}),
     ...(target&&mode!=='rescue'?{enemy:[...point(target),rnd(target.hp)]}:{})
   });
 }
 assert(g.status==='playing');
 if(mode==='rescue')assert(revived,id+' 未完成救援');
 if(mode==='chain')assert.equal(atk,3);
 if(mode==='switch')assert.equal(uses.length,2);
 return {frames,events,hits,uses};
}
function probe(id){
 const rows=[['前招','后招','间隔帧','毫秒','原动作剩余秒','后招接收','原槽冷却秒','生效后动作','前招序号','后招序号']];
 for(const slot of slots)for(const delay of [0,1,3,6,9,12,18,24,30,38,39,40])for(const next of slots){
   const {g,p}=newWorld(id,0);
   if(id==='gale'&&(slot==='secondary'||next==='secondary')&&![slot,next].includes('utility')){
     assert(activateAbility(g,'a','utility'));for(let n=0;n<45;n++)tick(g,1/fps);
   }
   if(id==='gale'&&slot==='secondary'&&next==='utility'){
     assert(activateAbility(g,'a','utility'));for(let n=0;n<460;n++)tick(g,1/fps);
   }
   assert(activateAbility(g,'a',slot));
   for(let n=0;n<delay;n++)tick(g,1/fps);
   const left=rnd(p.actionTime),serial=p.attackSerial,ok=activateAbility(g,'a',next);
   assert.equal(ok,next!==slot);assert.equal(p.attackSerial,serial+Number(ok));
   rows.push([slot,next,delay,rnd(delay*1000/fps),left,ok,rnd(p.abilityCooldowns[slot]),p.action,serial,p.attackSerial]);
 }
 for(const blocked of ['paused','dead','choices','finished']){
   const {g,p}=newWorld(id,0);
   if(blocked==='paused')g.paused=true;if(blocked==='dead')p.dead=true;
   if(blocked==='choices')p.choices=[{}];if(blocked==='finished')g.status='finished';
   for(const next of slots){assert(!activateAbility(g,'a',next));rows.push([blocked,next,'','','',false]);}
 }
 return rows;
}
for(const [i,id] of ids.entries()){
 const ch=characters.find(c=>c.id===id), job='S'+(19+i);
 const data=output.heroes[id]={name:ch.name,job,clips:{}};
 const modes=['idle','walk','brake','turn','hurt','down','rescue','attack',...slots,'switch'];
 if(id==='shade')modes.push('split');if(id==='bloom')modes.push('corridor');if(id==='blade')modes.push('chain');
 for(const mode of modes){
   const name=titles[mode]||ch.abilities.find(a=>a.slot===mode).name;
   data.clips[mode]={name,takes:dirs.map((_,d)=>sample(id,mode,d))};
 }
 const checks=probe(id);
 const dir='运行记录/1218/'+job+'/';
 fs.writeFileSync(dir+'打断.csv',csv(checks));
 const rows=[['动作','方向','序号','毫秒','事件','主角X','主角Y','动作剩余秒','原表现层选帧键','接触X','接触Y','累计','救起']];
 for(const {name,takes} of Object.values(data.clips))takes.forEach((take,d)=>{
  for(const [f,s] of take.events){const r=take.frames[f],hit=take.hits.find(h=>h[0]===f);
    rows.push([name,dirs[d],f,rnd(f*1000/fps),s,rnd(px+r.xy[0]),rnd(py+r.xy[1]),r.remaining,r.old?.[0],hit?px+hit[1]:'',hit?py+hit[2]:'',hit?.[4],hit?.[5]]);
  }
 });
 fs.writeFileSync(dir+'事件.csv',csv(rows));
 console.log(job,modes.length*8,'方向子单',rows.length-1,'事件',checks.length-1,'打断探针',data.clips.rescue.takes[0].hits.at(-1),'救起');
}
{
 const {g,p}=newWorld('gale',0), records=[];
 const log=label=>records.push({label,state:g.status,live:g.pets.filter(a=>a.hp>0).length,total:p.spiritCount,cd:rnd(p.abilityCooldowns.utility),revive:rnd(g.pets[0]?.reviveLeft||0)});
 assert(!activateAbility(g,p.id,'secondary'));log('无宠 · 强化拒绝');
 assert(activateAbility(g,p.id,'utility'));log('唤灵');
 for(let i=0;i<470;i++)tick(g,1/fps);
 hurtPet(g,g.pets[0],9999);assert(g.pets[0].reviveLeft>0);log('风灵倒下');
 assert(activateAbility(g,p.id,'utility'));log('再唤一只');
 assert(activateAbility(g,p.id,'secondary'));assert(g.pets.every(a=>a.hp>0));log('强化救回');
 strike(g,p,9999);tick(g,1/fps);assert(g.status!=='playing');log('结算');
 output.wind=records;
}
fs.writeFileSync('实测.js','globalThis.REPLAY='+JSON.stringify(output)+';\n');
