import test from 'node:test';
import assert from 'node:assert/strict';
import {createGame,tick,spawnEnemy} from '../game.js';
import {CAMP,playerArena} from '../public/world.js';
import {resolveBodies} from '../public/collision.js';

function fieldScene(difficulty='normal') {
  const g=createGame({players:[{id:'a'},{id:'b'}],difficulty,seed:117});
  g.spawnBudget=-1e6;
  g.players.forEach((p,index)=>Object.assign(p,{skills:[],regen:0,hp:1e9,maxHp:1e9,x:700+index*100,y:500}));
  return g;
}

test('the small camp pauses encounters while ordinary spawns only avoid actor overlap',()=>{
  assert.equal(CAMP.radius,155);
  const idle=createGame({players:[{id:'idle'}],seed:9});
  idle.spawnBudget=5;
  const before=idle.time;
  for(let i=0;i<1200;i++)tick(idle,.1);
  assert.equal(idle.time,before);
  assert.equal(idle.enemies.length,0);

  const g=fieldScene();
  for(let i=0;i<80;i++){
    const enemy=spawnEnemy(g,'grunt');
    assert.ok(Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y)>=CAMP.radius+enemy.radius);
    assert.ok(g.players.every(player=>Math.hypot(enemy.x-player.x,enemy.y-player.y)>=(player.radius||16)+enemy.radius));
  }
});

test('late-arena spawn candidates are accepted inside the former 720-unit exclusion ring',()=>{
  for(const time of [700,719.9]){
    const g=createGame({players:[{id:'p'}],seed:117}),p=g.players[0];g.spawnBudget=-1e6;g.time=time;
    p.x=CAMP.x+300;p.y=CAMP.y;
    const enemy=spawnEnemy(g,'grunt'),arena=playerArena(time);
    assert.ok(enemy,`spawn exists at ${time}s`);
    assert.ok(enemy.x>=arena.left+enemy.radius+24&&enemy.x<=arena.right-enemy.radius-24);
    assert.ok(enemy.y>=arena.top+enemy.radius+24&&enemy.y<=arena.bottom-enemy.radius-24);
    assert.ok(Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y)>=CAMP.radius+enemy.radius);
    assert.ok(Math.hypot(enemy.x-p.x,enemy.y-p.y)>=250,'even the late-arena fallback keeps a visible spawn buffer');
    assert.ok(Math.hypot(enemy.x-p.x,enemy.y-p.y)<720,`spawn is not held outside the former ring at ${time}s`);
  }
});

test('late monument guardians spawn near all four stones without overlapping the caller or leaving the arena',()=>{
  const sites=[
    {id:'spring-tablet',x:1780,y:1230},
    {id:'summer-tablet',x:3020,y:1230},
    {id:'autumn-tablet',x:3020,y:1970},
    {id:'winter-tablet',x:1780,y:1970},
  ];
  for(const site of sites){
    const g=createGame({players:[{id:'p'}],seed:61021}),p=g.players[0];
    g.time=700;g.elapsed=700;g.spawnBudget=-1e6;g.bossSpawnCount=8;g.fieldBossCount=12;
    p.x=site.x;p.y=site.y;p.skills=[];p.hp=p.maxHp=1e8;p.nextXp=1e12;
    g.monumentCooldowns[site.id]=0;
    for(let i=0;i<21;i++)tick(g,.1);
    const guardian=g.enemies.find(e=>e.monumentSiteId===site.id),arena=playerArena(g.time);
    assert.ok(guardian,`${site.id} should awaken a guardian`);
    const callerGap=Math.hypot(guardian.x-p.x,guardian.y-p.y);
    assert.ok(callerGap>=p.radius+guardian.radius+24,`${site.id} guardian overlaps or spawns too close to caller: ${callerGap.toFixed(1)}`);
    assert.ok(Math.hypot(guardian.x-CAMP.x,guardian.y-CAMP.y)>=CAMP.radius+guardian.radius-1e-7,`${site.id} guardian enters the camp circle`);
    assert.ok(guardian.x>=arena.left+guardian.radius+24&&guardian.x<=arena.right-guardian.radius-24&&guardian.y>=arena.top+guardian.radius+24&&guardian.y<=arena.bottom-guardian.radius-24,`${site.id} guardian body must stay inside the current arena`);
  }
});

test('enemies can reach and damage an adventurer just outside camp but camp occupants remain immune and paused',()=>{
  const g=fieldScene(),p=g.players[0];g.players[1].dead=true;p.x=CAMP.x+CAMP.radius+10;p.y=CAMP.y;p.regen=0;
  const enemy=spawnEnemy(g,'grunt');Object.assign(enemy,{x:CAMP.x+CAMP.radius,y:CAMP.y,homeX:CAMP.x+CAMP.radius,homeY:CAMP.y,speed:0,baseSpeed:0,attackCd:999});
  const before=p.hp;tick(g,.01);
  assert.ok(Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y)<300,'no legacy 620-unit ward remains');
  assert.ok(Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y)>=CAMP.radius+enemy.radius-1e-9,'the enemy body stays outside the small ring');
  assert.ok(p.hp<before,'a player outside the inner camp circle can be hit');

  p.x=CAMP.x;p.y=CAMP.y;const campHp=p.hp,campTime=g.time;tick(g,.1);
  assert.equal(g.time,campTime,'entering camp pauses encounter time');
  assert.equal(p.hp,campHp,'camp occupants remain immune');
  assert.ok(Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y)>=CAMP.radius+enemy.radius-1e-9);
});

test('small-camp clearance includes the full body radius for normal, large and boss enemies',()=>{
  for(const [kind,options] of [['fast',{}],['grunt',{}],['tank',{}],['boss',{}],['mini',{fieldBoss:true}]]){
    const g=createGame({players:[{id:'p'}],seed:29}),enemy=spawnEnemy(g,kind,options);
    enemy.x=CAMP.x;enemy.y=CAMP.y;resolveBodies(g);
    const centerDistance=Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y);
    assert.ok(centerDistance>=CAMP.wardRadius+enemy.radius-1e-9,`${kind} body remains outside the camp circle`);

    g.players[0].x=CAMP.x;g.players[0].y=CAMP.y;enemy.x=CAMP.x;enemy.y=CAMP.y;tick(g,.1);
    const restingDistance=Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y);
    assert.ok(restingDistance>=CAMP.wardRadius+enemy.radius-1e-9,`${kind} stays out during camp rest`);
  }
});

test('normal mode caps living bosses at two and queues overdue phase bosses',()=>{
  const g=fieldScene();
  g.time=59.99;tick(g,.02);
  assert.equal(g.enemies.filter(e=>e.fieldBoss).length,1);
  g.time=74.99;tick(g,.02);
  assert.equal(g.enemies.filter(e=>e.scheduledBoss).length,1);
  g.time=300;tick(g,.01);
  assert.equal(g.enemies.filter(e=>e.kind==='mini'||e.kind==='boss').length,2);
  assert.equal(g.bossSpawnCount,1);

  g.enemies.find(e=>e.scheduledBoss).hp=0;tick(g,.01);tick(g,.01);
  assert.equal(g.enemies.filter(e=>e.kind==='mini'||e.kind==='boss').length,2);
  assert.equal(g.bossSpawnCount,2);
});

test('ordinary enemies do not globally acquire players and sanctuary occupants cannot be attacked',()=>{
  const g=fieldScene(),player=g.players[0];
  g.players[1].dead=true;
  const enemy=spawnEnemy(g,'grunt');
  Object.assign(enemy,{x:2200,y:500,homeX:2200,homeY:500,attackCd:999});
  const farX=enemy.x;tick(g,.1);
  assert.equal(enemy.x,farX);

  player.x=1700;tick(g,.1);
  assert.ok(enemy.x<farX);

  player.x=CAMP.x;player.y=CAMP.y;const hp=player.hp;
  enemy.x=CAMP.x+20;enemy.y=CAMP.y;enemy.attackCd=0;tick(g,.1);
  assert.equal(player.hp,hp);
  assert.ok(Math.hypot(enemy.x-CAMP.x,enemy.y-CAMP.y)>=CAMP.radius+enemy.radius-1e-9);
});

test('difficulty controls battlefield density from small groups to a 240-enemy nightmare screen',()=>{
 for(const [difficulty,cap] of Object.entries({beginner:64,normal:112,hard:176,nightmare:240})){
  const g=fieldScene(difficulty);let count=0;while(spawnEnemy(g,'grunt'))count++;
  assert.equal(count,cap,difficulty);assert.equal(g.enemies.length,cap,difficulty);
 }
});
