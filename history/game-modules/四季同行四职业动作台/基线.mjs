import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {characters} from './对照源/content.js';
import {createGame,activateAbility,setInput} from './对照源/game.js';
import {fileURLToPath} from 'node:url';
process.chdir(path.dirname(fileURLToPath(import.meta.url)));
const folder='对照源/public/assets/animations/', manifest=JSON.parse(fs.readFileSync(folder+'manifest.json'));
const jobs=['S19','S20','S21','S22'],prefix=['shadow_','bloom_','gale_','blade_'];
const csv=rows=>'\uFEFF'+rows.map(row=>row.map(x=>'"'+String(x??'').replaceAll('"','""')+'"').join(',')).join('\r\n')+'\r\n';
const summary=[['编号','状态','证据','下一步']];
const details=['检查影步实际起落与追射方向，旧影步复用普攻图','花庭、种弹与护盾均仅有光效帧，补身体姿势','区分三槽共享的 gale_cast，补无宠拒绝与先唤灵后强化','回风斩复用普攻图，补踏叶与反刃动作、打断实测'];
for(const [i,id] of jobs.entries()){
 const ch=characters.find(c=>c.id===['shade','bloom','gale','blade'][i]),dir=path.resolve('运行记录','1218',id);
 fs.mkdirSync(dir,{recursive:true});
 const skills=[['角色','槽位','技能','前置','成功','状态','动作秒','实装冷却秒','castKey','位移','弹数','护盾','区域','风灵数']];
 for(const a of ch.abilities){
  const g=createGame({seed:1218,players:[{id:'a',name:'测试',character:ch.id}]}),p=g.players[0],{x,y}=p;
  setInput(g,'a',{x:1,y:0});
  const fire=()=>{const ok=activateAbility(g,'a',a.slot,{x:x+240,y});skills.push([ch.name,a.slot,a.name,skills.some(r=>r[2]===a.name)?'已唤灵':'初始',ok,p.action,p.actionTime,p.abilityCooldowns[a.slot],p.castKey,Math.hypot(p.x-x,p.y-y),g.projectiles.length,p.shield,g.zones.map(z=>z.kind).join('/'),p.spiritCount]);return ok;};
  if(ch.id==='gale'&&a.slot==='secondary'){assert(!fire());assert(activateAbility(g,'a','utility'));}
  assert(fire());assert(!activateAbility(g,'a',a.slot));
 }
 const frames=[['动作','序号','朝向','时长ms','锚点X','锚点Y','宽','高','SHA256','源路径']],unique=new Set();
 for(const [key,a] of Object.entries(manifest.animations)){
  if(!key.startsWith(prefix[i])&&key!=='hero_walk_'+ch.id) continue;
  for(const [idx,f] of a.frames.entries()){
   const bytes=fs.readFileSync(folder+f.src),sha=crypto.createHash('sha256').update(bytes).digest('hex'),anchor=f.anchor||a.anchor;
   unique.add(sha);frames.push([key,idx,a.facing,f.durationMs,anchor.x,anchor.y,bytes.readUInt32BE(16),bytes.readUInt32BE(20),sha,f.src]);
  }
 }
 const files=['技能基线.csv','旧帧.csv'].map((f,j)=>{const file=path.join(dir,f);fs.writeFileSync(file,csv([skills,frames][j]));return file;});
 console.log(id,ch.name,skills.length-1,'技能试放',frames.length-1,'帧',unique.size,'不同文件');
 summary.push([id,'基线实跑，动作样板制作中',files.join('|'),details[i]+'。待 S18、S14 及样板复审。']);
}
if(!fs.existsSync('结果.csv'))fs.writeFileSync('结果.csv',csv(summary),{flag:'wx'});
