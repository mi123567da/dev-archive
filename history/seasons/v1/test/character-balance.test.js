import test from 'node:test';
import assert from 'node:assert/strict';
import {activateAbility,createGame,spawnEnemy,tick} from '../game.js';
import {PET_RULES} from '../pets.js';

const step=(g,seconds)=>{for(let t=0;t<seconds-1e-8;t+=.05)tick(g,Math.min(.05,seconds-t));};
function attackSample(character){
 const g=createGame({players:[{id:'p',character}],difficulty:'normal',seed:29}),p=g.players[0];
 g.time=300;g.elapsed=300;g.bossSpawnCount=8;g.fieldBossCount=100;g.spawnBudget=-1e6;
 p.x=1200;p.y=900;p.targetId='target';p.characterPath=({shade:'hunt',bloom:'thorns',gale:'tempest',blade:'duelist'})[character];p.pathLevel=3;
 const target=spawnEnemy(g,'tank');Object.assign(target,{id:'target',x:1330,y:900,hp:1e8,maxHp:1e8,speed:0,damage:0,attackCd:999,radius:18});
 const skill=p.skills[0];skill.level=5;skill.branch=({shade:'dense',bloom:'garden',gale:'fang',blade:'edge'})[character];skill.cooldown=0;
 if(character==='gale')for(let i=0;i<PET_RULES.maxSpirits;i++){p.abilityCooldowns.utility=0;assert.equal(activateAbility(g,p.id,'utility'),true);}
 const start=target.hp;step(g,8);return {damage:start-target.hp,hp:p.hp,maxHp:p.maxHp,enemies:g.enemies.length,petCount:g.pets.length};
}

function denseClearSample(character){
 const g=createGame({players:[{id:'p',character}],difficulty:'normal',seed:61}),p=g.players[0];g.time=300;g.elapsed=300;g.bossSpawnCount=8;g.fieldBossCount=100;g.spawnBudget=-1e6;
 p.x=1200;p.y=900;p.characterPath=({shade:'hunt',bloom:'thorns',gale:'tempest',blade:'duelist'})[character];p.pathLevel=3;
 p.skills[0].level=5;p.skills[0].branch=({shade:'dense',bloom:'garden',gale:'fang',blade:'edge'})[character];p.skills[0].cooldown=0;
 if(character==='gale')for(let i=0;i<PET_RULES.maxSpirits;i++){p.abilityCooldowns.utility=0;activateAbility(g,p.id,'utility');}
 const total=30,ids=[];
 for(let i=0;i<total;i++){
  const angle=i*Math.PI*2/total,e=spawnEnemy(g,'grunt');
  Object.assign(e,{x:p.x+Math.cos(angle)*44,y:p.y+Math.sin(angle)*44,hp:500,maxHp:500,baseMaxHp:500,speed:0,baseSpeed:0,damage:10,baseDamage:10,attackCd:0});ids.push(e.id);
 }
 p.targetId=ids[0];step(g,8);
 return {kills:total-g.enemies.filter(e=>e.hp>0).length,hp:p.hp};
}

test('four starter roles deal measurable damage against the same stationary target',()=>{
 const samples=Object.fromEntries(['shade','bloom','gale','blade'].map(character=>[character,attackSample(character)]));
 for(const [character,sample] of Object.entries(samples)){
  assert.ok(sample.damage>0,`${character} must contribute real output`);
  assert.ok(sample.hp>0&&Number.isFinite(sample.hp),`${character} survives the controlled encounter`);
  assert.equal(sample.enemies,1);
 }
 assert.equal(samples.gale.petCount,PET_RULES.maxSpirits);
 const otherDps=Object.entries(samples).filter(([name])=>name!=='gale').map(([,sample])=>sample.damage/8).sort((a,b)=>a-b);
 const medianOtherDps=otherDps[1],galeRatio=(samples.gale.damage/8)/medianOtherDps;
 assert.ok(galeRatio>=1&&galeRatio<=1.7,`gale sustained single-target DPS must stay near but above other-role median: ${JSON.stringify({samples,medianOtherDps,galeRatio})}`);
 const dense=Object.fromEntries(['shade','bloom','gale','blade'].map(character=>[character,denseClearSample(character)]));
 for(const [character,sample] of Object.entries(dense)){
  assert.ok(sample.kills>0,`${character} clears enemies in a 30-enemy dense encounter`);
  assert.ok(sample.hp>0,`${character} survives the dense encounter`);
 }
 const others=Object.entries(dense).filter(([name])=>name!=='gale').map(([,sample])=>sample.kills).sort((a,b)=>a-b);
 assert.ok(dense.gale.kills>=others[1]*.35&&dense.gale.kills<=others[1]*1.35,`gale keeps group value without dominating kills: ${JSON.stringify(dense)}`);
});

test('all four roles retain survival and server pressure remains bounded under a dense encounter',()=>{
 for(const character of ['shade','bloom','gale','blade']){
  const g=createGame({players:[{id:'p',character}],difficulty:'normal',seed:61}),p=g.players[0];g.spawnBudget=-1e6;p.x=1200;p.y=900;p.skills=[];p.regen=0;
  for(let i=0;i<18;i++){
   const angle=i*Math.PI*2/18,e=spawnEnemy(g,'grunt');
   Object.assign(e,{x:p.x+Math.cos(angle)*28,y:p.y+Math.sin(angle)*28,hp:500,maxHp:500,baseMaxHp:500,speed:0,baseSpeed:0,damage:10,baseDamage:10,attackCd:0});
  }
  step(g,8);
  assert.ok(g.enemies.length<=112,`${character} stays under normal-mode enemy cap`);
  assert.ok(p.hp>0&&Number.isFinite(p.hp),`${character} survives pressure from an 18-enemy ring`);
  assert.ok(p.hp<p.maxHp,`${character} took pressure damage rather than skipping combat (${p.hp}/${p.maxHp})`);
 }
});
