import {createGame,tick,setInput,choose,rerollChoices,snapshot} from './copy/app/game.js';
import {campAction} from './copy/app/campaign.js';
import {regionAt} from './copy/app/public/world.js';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {createHash} from 'node:crypto';
export function blade(o){
 const id='lead',g=createGame({seed:o.seed,difficulty:o.difficulty,preset:'standard',players:[{id,name:'旅人甲',character:'blade',stars:5,recoveryTraining:3,permanentGear:Object.fromEntries(['head','chest','weapon','charm','legs','boots'].map(k=>[k,'spring']))}]});
 const p=g.players[0],skill=p.skills[0],arr=[],facts=[],decisions=[],selected=[],confirmed=[];
 for(let i=0;i<3;i++)assert.equal(campAction(g,id,{action:'upgrade',slot:'head'}),null);
 const begin=o.tickStart-o.skip;
 for(let n=0;n<o.tickStart+o.length;n++){
  while(p.choices.length){
   const rolls=[];let pick=null;
   while(!pick){
    rolls.push(p.choices.map(c=>c.id));
    pick=p.choices.find(c=>c.skillId==='blade'&&(c.kind!=='branch'||c.branch==='tempo'));
    if(!pick&&skill.level<5&&p.gold>=25&&!rerollChoices(g,id,p.choicesReadyAt))continue;
    pick||=p.choices.find(c=>c.kind==='characterPath')||p.choices.find(c=>c.kind==='pet')||p.choices.find(c=>c.skillId==='orbit')||p.choices[0];
   }
   assert(choose(g,id,pick.id,p.choicesReadyAt));decisions.push({n,level:p.level,rolls,pick:pick.id,gold:p.gold});
  }
  const input=n<51?{x:-1,y:-1}:{x:0,y:0};
  setInput(g,id,input);
  const old=g.stats.damage;
  tick(g,1/30);
  if(n<begin)continue;
  const state=structuredClone(snapshot(g)),f=n-begin;
  const slashes=g.effects.filter(a=>a.kind==='bladeSlash'&&a.ttl>.318);
  const crit=g.effects.filter(a=>a.kind==='hit'&&a.source==='blade'&&a.ttl>.157);
  const event={n,sec:+g.time.toFixed(3),serial:p.attackSerial,level:skill.level,branch:skill.branch,dir:+(p.attackAngle||0).toFixed(4),kills:g.kills,delta:+(g.stats.damage-old).toFixed(3),nEnemies:g.enemies.length,hit:crit.map(a=>a.amount),arc:slashes.length,position:[Math.round(p.x),Math.round(p.y)],hp:Math.round(p.hp)};
  if(n>=1810&&n<=1879)confirmed.push({input,state,event});
  if(n>=1831&&n<=1879&&slashes.length)selected.push(event);
  arr.push({input,state});
  facts.push({...event,f,season:regionAt(p.x,p.y).id,move:state.players[0].moving,dead:p.dead,choices:p.choices.length,combo:[]});
 }
 const switches=selected.filter((a,i)=>i&&Math.cos(a.dir)*Math.cos(selected[i-1].dir)<0).length;
 assert.equal(selected.length,9);assert.equal(switches,7);
 assert(selected.every((a,i)=>a.n===1831+6*i&&a.serial===183+i));
 assert(facts.every(t=>!t.choices&&!t.dead&&t.season==='spring'&&t.level===5&&t.branch==='tempo'));
 const digest=createHash('sha256').update(JSON.stringify(confirmed)).digest('hex');
 assert.equal(digest,'ddc9491d9a376b4b82b8148c4eba25e511c61ce45d43f71671176587f5195ff9');
 const proof={seed:o.seed,stars:5,recoveryTraining:3,permanentGear:'spring x6',headUpgrades:3,decisions,selected,switches,digest,from:facts[o.skip],to:facts.at(-1)};
 fs.writeFileSync('replay/blade-proof.json',JSON.stringify(proof,null,1));
 console.log('blade',proof.from.sec,proof.to.sec,selected.length,switches,digest);
 fs.writeFileSync('replay/blade.json',JSON.stringify(arr));
 fs.writeFileSync('replay/blade-events.json',JSON.stringify(facts));
}