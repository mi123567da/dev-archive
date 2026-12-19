import test from 'node:test';import assert from 'node:assert/strict';
import {createGame,tick,spawnEnemy,catalog,snapshot} from '../game.js';import {enemyGrowth,merchantItems,gearStats} from '../campaign.js';import {REGIONS,CAMP} from '../public/world.js';
function scene(difficulty='normal'){const g=createGame({players:[{id:'a'},{id:'b'}],difficulty,seed:89});g.spawnBudget=-1e6;g.players.forEach((p,i)=>Object.assign(p,{skills:[],hp:1e9,maxHp:1e9,nextXp:1e9,x:700+i*150,y:500}));return g;}
test('420 initial gold; only field bosses drop one difficulty-scaled coin reward',()=>{
 for(const [difficulty,reward] of Object.entries({beginner:45,normal:50,hard:65,nightmare:83})){
  const g=scene(difficulty);assert.ok(g.players.every(p=>p.gold===420));
  for(const kind of ['mini','boss']){const e=spawnEnemy(g,kind);e.x=4200;e.y=2800;e.hp=0;}tick(g,.01);
  assert.equal(g.coins,0);assert.ok(!g.pickups.some(p=>p.kind==='coin'));assert.ok(g.players.every(p=>p.gold===420));
  const boss=spawnEnemy(g,'mini',{fieldBoss:true,region:REGIONS[0]});boss.hp=0;tick(g,.01);const coins=g.pickups.filter(p=>p.kind==='coin');assert.equal(coins.length,1);assert.equal(coins[0].value,reward);assert.equal(g.bossKills,0);
  coins[0].x=g.players[0].x;coins[0].y=g.players[0].y;tick(g,.01);assert.equal(g.coins,reward);assert.ok(g.players.every(p=>p.gold===420+reward&&p.earnedGold===reward));tick(g,.01);assert.equal(g.coins,reward);
 }
});
test('ordinary kill gold follows low/middle/high visual growth tiers and is shared exactly',()=>{
 const g=scene();g.players.forEach(p=>{p.gold=0;p.starterGold=0;});
 let total=0;for(const [tier,reward] of [[0,.1],[1,.2],[2,.4]]){
  const e=spawnEnemy(g,'grunt');e.tier=tier;e.x=4200;e.y=2800;e.hp=0;tick(g,.01);
  const coin=g.pickups.find(p=>p.kind==='coin');assert.ok(coin);assert.equal(coin.value,reward);
  coin.x=g.players[0].x;coin.y=g.players[0].y;tick(g,.01);total=Math.round((total+reward)*100)/100;assert.equal(g.coins,total);assert.ok(g.players.every(p=>p.gold===total));g.pickups=[];
 }
});
test('summons, self-destructors, bosses and monument guardians never duplicate ordinary kill gold',()=>{
 const g=scene();g.players.forEach(p=>{p.gold=0;p.starterGold=0;});
 for(const options of [{summonerId:'owner'},{selfDestructed:true},{kind:'mini'},{kind:'boss'}]){
  const e=spawnEnemy(g,options.kind||'fast');Object.assign(e,options,{x:4200,y:2800,hp:0});tick(g,.01);
 }
 assert.equal(g.pickups.filter(p=>p.kind==='coin').length,0);assert.equal(g.coins,0);assert.ok(g.players.every(p=>p.gold===0));
});
test('field bosses use a one-minute cadence and never overflow the shared boss cap',()=>{
 const g=scene();g.time=59.9;tick(g,.09);assert.equal(g.fieldBossCount,0);tick(g,.01);assert.equal(g.fieldBossCount,1);
 const first=g.enemies.find(e=>e.fieldBoss);assert.ok(Math.hypot(first.x-CAMP.x,first.y-CAMP.y)>=CAMP.radius+first.radius);assert.ok(g.players.every(p=>Math.hypot(p.x-first.x,p.y-first.y)>=250));
 g.players[0].choices=[{id:'pause'}];g.time=74.99;tick(g,.1);assert.equal(g.bossSpawnCount,0);g.players[0].choices=[];tick(g,.02);assert.equal(g.bossSpawnCount,1);assert.ok(g.enemies.includes(first));
 g.time=700;tick(g,.01);assert.equal(g.enemies.filter(e=>e.kind==='mini'||e.kind==='boss').length,2);assert.equal(g.status,'playing');
 assert.equal(snapshot(g).fieldBossCount,1);
});
test('late bullets speed up through the 12-minute cap while retaining triple original range; capped normal mobs still take damage',()=>{
 const speeds=[];for(const minute of [0,6,11]){const g=scene();g.time=minute*60;g.fieldBossCount=minute;g.bossSpawnCount=8;const e=spawnEnemy(g,'ranged',{region:REGIONS[0]});Object.assign(e,{x:1100,y:500,attackCd:0,baseSpeed:0,speed:0});tick(g,.01);const b=g.projectiles.find(b=>b.enemy);assert.ok(b);const speed=Math.hypot(b.vx,b.vy);speeds.push(speed);assert.ok(Math.abs((b.ttl+.01)*speed-205*3.8*3)<1e-6);}
 assert.ok(speeds[1]>speeds[0]&&speeds[2]>speeds[1]);assert.ok(Math.abs(speeds[2]/speeds[0]-1.4565)<1e-6);
 const g=scene(),p=g.players[0];g.time=700;g.fieldBossCount=11;g.bossSpawnCount=8;p.runGear=Object.fromEntries(merchantItems.filter(i=>i.season==='spring').map(i=>[i.slot,{...i,level:4}]));p.power=1.4+gearStats(p).power;p.crit=0;
 const e=spawnEnemy(g,'grunt',{region:REGIONS[0]});Object.assign(e,{x:1100,y:500,baseSpeed:0,speed:0,attackCd:999});const initial=e.hp;
 for(let i=0;i<2;i++){g.projectiles.push({id:'test-hit'+i,x:e.x,y:e.y,vx:0,vy:0,damage:e.maxHp*.05,radius:10,ttl:1,pierce:1,hit:new Set(),ownerId:p.id,kind:'shadowOrb'});tick(g,.01);}
 assert.ok(e.hp>=0&&e.hp<initial,`${e.hp}/${initial}`);assert.ok(enemyGrowth(g,'grunt').hp>5&&enemyGrowth(g,'grunt').hp<6);
});
test('bestiary covers every regional creature and boss without instance IDs; attacks synchronize sound events',()=>{
 assert.equal(catalog.bestiary.length,96);for(const r of REGIONS)assert.equal(catalog.bestiary.filter(e=>e.season===r.id).length,24);
 assert.ok(catalog.bestiary.every(e=>e.name&&e.description&&e.hp>0&&!('id' in e)));
 for(const character of ['shade','bloom','gale']){const g=createGame({players:[{id:'a',character}]});g.spawnBudget=-1000;const p=g.players[0];p.x=700;p.y=500;const e=spawnEnemy(g,'tank');e.x=900;e.y=500;tick(g,.1);assert.equal(snapshot(g).players[0].attackSerial,1);assert.ok(p.attackSound);}
});

test('fast enemy bullets hit along their swept path instead of skipping through players',()=>{
 const g=scene(),p=g.players[0];p.regen=0;const hp=p.hp;
 g.projectiles.push({id:'fast-shot',x:p.x-100,y:p.y,vx:2200,vy:0,radius:6,damage:10,ttl:2,enemy:true,kind:'enemy',season:'spring'});
 tick(g,.1);assert.ok(p.hp<hp);assert.equal(g.projectiles.length,0);
});
