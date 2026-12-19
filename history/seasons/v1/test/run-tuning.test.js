import test from 'node:test';
import assert from 'node:assert/strict';
import {activateAbility,catalog,createGame,RUN_RULES,spawnEnemy,tick,setInput} from '../game.js';
import {ARENA_RULES,CAMP,playerArena} from '../public/world.js';
import {PET_RULES,syncPets} from '../pets.js';

function game(character='shade'){
 const g=createGame({players:[{id:'p',character}],seed:42});g.spawnBudget=-1e6;g.players[0].x=1200;g.players[0].y=900;g.players[0].skills=[];return g;
}

test('the 12-minute run ends on time and the 8th scheduled boss leaves a 2-minute fight window',()=>{
 assert.equal(RUN_RULES.duration,720);assert.equal(RUN_RULES.bossInterval,75);assert.equal(RUN_RULES.bossCount,8);
 const g=game();g.fieldBossCount=100;g.bossSpawnCount=7;g.time=599.99;tick(g,.02);
 assert.equal(g.bossSpawnCount,8);assert.equal(g.bossLog.at(-1).at,600);assert.ok(g.bossLog.at(-1).id);
 assert.ok(g.time<720);g.bossSpawnCount=8;g.enemies=[];g.time=719.99;tick(g,.02);
 assert.equal(g.time,720);assert.equal(g.status,'defeat');
});

test('the arena shrinks into a centered 1400 by 900 final ring with the four monuments at its corners',()=>{
 assert.deepEqual(ARENA_RULES,{start:60,end:720,minWidth:1400,minHeight:900});
 const atStart=playerArena(60),atEnd=playerArena(720);
 assert.deepEqual(atStart,{left:0,top:0,right:4800,bottom:3200,progress:0});
 assert.equal(atEnd.left,1700);assert.equal(atEnd.top,1150);assert.equal(atEnd.right,3100);assert.equal(atEnd.bottom,2050);
 assert.equal((atEnd.left+atEnd.right)/2,CAMP.x);assert.equal((atEnd.top+atEnd.bottom)/2,CAMP.y);
 for(const site of catalog.explorationSites){assert.ok(site.x>atEnd.left&&site.x<atEnd.right);assert.ok(site.y>atEnd.top&&site.y<atEnd.bottom);assert.ok(Math.hypot(site.x-CAMP.x,site.y-CAMP.y)>CAMP.safeRadius);}
});

test('scheduled and wild bosses spawn centrally inside the current arena, not at remote seasonal landmarks',()=>{
 for(const [time,fieldBoss] of [[60,true],[75,false]]){
  const g=game();g.time=time-.01;g.fieldBossCount=fieldBoss?0:100;g.bossSpawnCount=fieldBoss?100:0;tick(g,.02);
  const enemy=g.enemies.find(e=>fieldBoss?e.fieldBoss:e.scheduledBoss);assert.ok(enemy);
  const arena=playerArena(g.time);assert.ok(enemy.x>=arena.left&&enemy.x<=arena.right);assert.ok(enemy.y>=arena.top&&enemy.y<=arena.bottom);
  assert.ok(Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y)<1100);
 }
});

test('ordinary enemies and both boss spawn paths remain near the center outside the small camp circle late in the run',()=>{
 for(const time of [700,719.9])for(const [kind,options] of [['grunt',{}],['fast',{}],['tank',{}],['boss',{region:catalog.regions[0]}],['mini',{fieldBoss:true,region:catalog.regions[0]}]]){
  const g=createGame({players:[{id:'p'}],seed:117}),p=g.players[0];g.spawnBudget=-1e6;g.fieldBossCount=100;g.bossSpawnCount=8;g.time=time;p.x=CAMP.x+300;p.y=CAMP.y;
  const enemy=spawnEnemy(g,kind,options),arena=playerArena(time);
  assert.ok(enemy,`${kind} spawns at ${time}s`);
  assert.ok(enemy.x>=arena.left+enemy.radius+24&&enemy.x<=arena.right-enemy.radius-24,`${kind} x inside arena`);
  assert.ok(enemy.y>=arena.top+enemy.radius+24&&enemy.y<=arena.bottom-enemy.radius-24,`${kind} y inside arena`);
  assert.ok(Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y)>=CAMP.radius+enemy.radius,`${kind} outside small camp`);
  assert.ok(Math.hypot(enemy.x-p.x,enemy.y-p.y)>=(p.radius||16)+enemy.radius+24,`${kind} does not spawn overlapping its target`);
  Object.assign(enemy,{x:CAMP.x+650,y:CAMP.y,homeX:CAMP.x+650,homeY:CAMP.y,speed:500,baseSpeed:500,attackCd:999});
  tick(g,.1);
  const centerDistance=Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y);
  assert.ok(centerDistance<CAMP.safeRadius,`${kind} is not held outside the former ward`);
  assert.ok(centerDistance>=CAMP.wardRadius+enemy.radius-1e-9,`${kind} full body stays outside the small camp`);
  assert.ok(enemy.x>=playerArena(g.time).left+enemy.radius&&enemy.x<=playerArena(g.time).right-enemy.radius);
  assert.ok(enemy.y>=playerArena(g.time).top+enemy.radius&&enemy.y<=playerArena(g.time).bottom-enemy.radius);
 }
});

test('a late monument boss is not pushed to the legacy 620-unit ward',()=>{
 const g=createGame({players:[{id:'p'}],seed:117}),p=g.players[0],site=catalog.explorationSites.find(s=>s.id==='winter-tablet');
 g.spawnBudget=-1e6;g.fieldBossCount=100;g.bossSpawnCount=8;g.time=700;p.x=site.x;p.y=site.y;p.skills=[];
 for(let i=0;i<21;i++)tick(g,.1);
  const boss=g.enemies.find(e=>e.monumentSiteId===site.id);
  assert.ok(boss,'the winter tablet summons its guardian');
 p.x=CAMP.x+200;p.y=CAMP.y;Object.assign(boss,{speed:500,baseSpeed:500,attackCd:999});tick(g,.1);
 const centerDistance=Math.hypot(boss.x-CAMP.x,boss.y-CAMP.y);
 assert.ok(centerDistance<CAMP.safeRadius);
 assert.ok(centerDistance>=CAMP.wardRadius+boss.radius-1e-9,'the monument guardian body does not cross the small ring');
 const arena=playerArena(g.time);
 assert.ok(boss.x>=arena.left+boss.radius&&boss.x<=arena.right-boss.radius);
 assert.ok(boss.y>=arena.top+boss.radius&&boss.y<=arena.bottom-boss.radius);
});

test('all monsters and pets stay inside the shrinking arena through spawn, pursuit, recall, and boundary tightening',()=>{
 const g=createGame({players:[{id:'p',character:'gale'}],seed:73}),p=g.players[0];g.spawnBudget=-1e6;g.fieldBossCount=100;g.bossSpawnCount=8;p.x=3000;p.y=1900;p.skills=[];
 g.time=620;const regular=spawnEnemy(g,'grunt'),boss=spawnEnemy(g,'boss');p.petLevels={dragon:1,dog:2,spirit:1};p.spiritCount=1;syncPets(g,p);
 const inside=(a,r)=>a.x>=r.left+(a.radius||0)-1e-7&&a.x<=r.right-(a.radius||0)+1e-7&&a.y>=r.top+(a.radius||0)-1e-7&&a.y<=r.bottom-(a.radius||0)+1e-7;
 assert.ok(inside(regular,playerArena(g.time)));assert.ok(inside(boss,playerArena(g.time)));assert.ok(g.pets.every(pet=>inside(pet,playerArena(g.time))));
 regular.x=20;regular.y=20;boss.x=4780;boss.y=3180;for(const pet of g.pets){pet.x=20;pet.y=20;}
 tick(g,.1);assert.ok(g.enemies.every(e=>inside(e,playerArena(g.time))));assert.ok(g.pets.every(pet=>inside(pet,playerArena(g.time))));
 p.x=3000;p.y=1900;g.time=719.8;for(const e of g.enemies){e.x=20;e.y=20;}for(const pet of g.pets){pet.x=4780;pet.y=3180;}
 tick(g,.1);assert.ok(g.enemies.every(e=>inside(e,playerArena(g.time))));assert.ok(g.pets.every(pet=>inside(pet,playerArena(g.time))));
 assert.ok(playerArena(g.time).progress>.999);
});

test('manual A attack is a server-side rising-edge action that reuses each character starter attack cooldown',()=>{
 for(const character of ['shade','bloom','gale','blade']){
  const g=createGame({players:[{id:'p',character}],seed:5}),p=g.players[0];g.spawnBudget=-1e6;p.skills[0].cooldown=0;p.x=1200;p.y=900;p.aimX=1350;p.aimY=900;
  const target=spawnEnemy(g,'grunt');Object.assign(target,{x:1250,y:900,speed:0,damage:0,attackCd:999});
  setInput(g,'p',{x:0,y:0,attack:true,aimX:1350,aimY:900});const serial=p.attackSerial,cooldown=p.skills[0].cooldown;
  assert.ok(serial>0,`${character} reports attack animation`);assert.ok(cooldown>0,`${character} starts its regular attack cooldown`);
  const hp=target.hp,projectileCount=g.projectiles.length,zoneCount=g.zones.length;setInput(g,'p',{x:0,y:0,attack:true,aimX:1350,aimY:900});
  assert.equal(p.attackSerial,serial);assert.equal(target.hp,hp);assert.equal(g.projectiles.length,projectileCount);assert.equal(g.zones.length,zoneCount);
  setInput(g,'p',{x:0,y:0,attack:false});p.skills[0].cooldown=.1;setInput(g,'p',{x:0,y:0,attack:true,aimX:1350,aimY:900});
  assert.equal(p.attackSerial,serial);assert.equal(p.skills[0].cooldown,.1);
 }
});

test('all three character active cooldowns are halved without shortening action durations',()=>{
 for(const definition of catalog.characters){
  const g=game(definition.id),p=g.players[0];
  if(definition.id==='gale'){p.petLevels.spirit=1;syncPets(g,p);}
  for(const ability of definition.abilities){
   assert.equal(activateAbility(g,p.id,ability.slot),true);
   assert.equal(p.abilityCooldowns[ability.slot],ability.cooldown/2,`${definition.id}/${ability.slot}`);
   assert.equal(p.actionTime,.65,'visual action duration is not a cooldown');
   p.abilityCooldowns[ability.slot]=0;
  }
 }
 const auto=game('shade'),p=auto.players[0];p.skills=[{id:'shadowOrb',level:1,branch:null,cooldown:0}];
 const target=spawnEnemy(auto,'tank');target.x=p.x+150;target.y=p.y;target.speed=0;target.attackCd=999;tick(auto,.01);
 assert.ok(Math.abs(p.skills[0].cooldown-.56)<1e-9);
 const archer=game('shade'),a=archer.players[0];a.skills=[{id:'shadowOrb',level:1,branch:null,cooldown:0}];setInput(archer,a.id,{attack:true,aimX:a.x+500,aimY:a.y});
 assert.equal(Math.round(Math.hypot(archer.projectiles[0].vx,archer.projectiles[0].vy)),720);assert.ok(Math.hypot(archer.projectiles[0].vx,archer.projectiles[0].vy)>=a.speed*3);
 const monster=spawnEnemy(auto,'grunt');assert.ok(monster.attackCd>=.9&&monster.attackCd<=1.9);
 assert.equal(PET_RULES.dragon.cooldown,.525);assert.equal(PET_RULES.dog.cooldown,.36);assert.equal(PET_RULES.spirit.cooldown,.425);
 assert.deepEqual(Object.values(catalog.difficulties).map(d=>d.id),['beginner','normal','hard','nightmare']);
});
