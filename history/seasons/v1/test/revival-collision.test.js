import test from 'node:test';import assert from 'node:assert/strict';
import {createGame,tick,spawnEnemy,lockTarget,activateAbility,snapshot,rescueRequirement} from '../game.js';
import {resolveBodies,bodyRadius,projectMovement} from '../public/collision.js';
import {syncPets} from '../pets.js';import {outgoing,merchantItems} from '../campaign.js';
import {CAMP} from '../public/world.js';
function scene(character='shade'){const g=createGame({players:[{id:'a',character},{id:'b',character:'bloom'}],seed:33});g.spawnBudget=-9999;g.players.forEach((p,i)=>Object.assign(p,{x:700+i*160,y:500,regen:0,skills:[]}));return g;}
function step(g,seconds){for(let t=0;t<seconds;t+=.05)tick(g,.05);}

test('hostile bullet range is tripled without changing speed or damage, including delayed volleys',()=>{
 for(const [kind,season,phase,style,ttl,speed,damageFactor] of [
  ['ranged','spring',0,null,11.4,205,1],['boss','spring',0,null,15,178,.65],['boss','winter',0,null,18,122,.65],
  ['boss','summer',2,null,12,225,.65],['special','spring',0,'spiral',12,175,.7],['special','spring',0,'sniper',6,430,1]
 ]){
  const g=scene(),e=spawnEnemy(g,kind);Object.assign(e,{x:1100,y:500,season,phase,attackCd:0,speed:0,baseSpeed:0,...(style?{style}:{})});
  tick(g,.01);if(style==='sniper')step(g,1.05);
  const bullet=g.projectiles.find(b=>b.enemy);assert.ok(bullet,kind+style);assert.ok(Math.abs(bullet.ttl-ttl)<.13,`${kind}/${style}: ${bullet.ttl}`);
  assert.ok(Math.abs(Math.hypot(bullet.vx,bullet.vy)-speed)<1e-6);assert.ok(Math.abs(bullet.damage-e.damage*damageFactor)<1e-6);
 }
});
test('nearby standing cannot revive; all three starter attacks can target and rescue a corpse',()=>{
 for(const [character,id] of [['shade','shadowOrb'],['bloom','flower'],['gale','bat']]){
  const g=scene(character),[a,b]=g.players;b.hp=0;b.dead=true;b.downCount=1;a.x=b.x-60;step(g,4);assert.equal(b.dead,true);assert.equal(b.reviveProgress,0);
  assert.ok(lockTarget(g,a.id,b.id));a.skills=[{id,level:5,branch:null,cooldown:0}];step(g,8);assert.equal(b.dead,false,character);assert.ok(b.hp>=b.maxHp*.55);assert.equal(b.downCount,1);
 }
});
test('each actual down increases required rescue damage until down ten; living allies never take friendly damage',()=>{
 const g=scene(),[a,b]=g.players,e=spawnEnemy(g,'tank');e.damage=e.baseDamage=10000;e.speed=e.baseSpeed=0;e.attackCd=999;a.hp=a.maxHp=1e6;
 for(let i=1;i<=12;i++){
  b.hp=1;b.invulnerable=0;b.hurtCd=0;e.x=b.x;e.y=b.y;a.x=b.x-200;a.y=b.y;tick(g,.01);assert.ok(b.dead);assert.equal(b.downCount,Math.min(i,10));assert.equal(b.reviveRequired,200+(Math.min(i,10)-1)*100);
  e.x=4000;e.y=3000;g.projectiles.push({id:'rescue'+i,x:b.x,y:b.y,vx:0,vy:0,radius:10,ttl:1,kind:'shadowOrb',damage:b.reviveRequired,pierce:Infinity,hit:new Set(),ownerId:a.id});tick(g,.01);assert.equal(b.dead,false);
  const hp=b.hp;g.projectiles.push({id:'friendly'+i,x:b.x,y:b.y,vx:0,vy:0,radius:10,ttl:1,kind:'shadowOrb',damage:99999,pierce:Infinity,hit:new Set(),ownerId:a.id});tick(g,.01);assert.equal(b.hp,hp);g.projectiles=[];
 }assert.equal(rescueRequirement(100),1100);assert.equal(snapshot(g).players[1].downCount,10);
});
test('mixed actors cannot overlap, including dense summons, walls and camp exclusion',()=>{
 const g=scene('gale');g.players.forEach(p=>{p.x=700;p.y=500;});g.players[0].petLevels.spirit=1;g.players[0].spiritCount=60;syncPets(g,g.players[0]);
 for(let i=0;i<60;i++){const e=spawnEnemy(g,'tank');e.x=700;e.y=500;}
 resolveBodies(g);const bodies=[...g.players,...g.enemies,...g.pets];
 for(let i=0;i<bodies.length;i++)for(let j=i+1;j<bodies.length;j++)assert.ok(Math.hypot(bodies[i].x-bodies[j].x,bodies[i].y-bodies[j].y)>=bodyRadius(bodies[i])+bodyRadius(bodies[j]),`${i}/${j}`);
 const x={x:100,y:100};projectMovement(x,{id:'self',radius:22},[{id:'other',hp:1,x:100,y:100,radius:25}]);assert.ok(Math.hypot(x.x-100,x.y-100)>=47);
 g.enemies[0].x=CAMP.x;g.enemies[0].y=CAMP.y;resolveBodies(g);assert.ok(Math.hypot(g.enemies[0].x-CAMP.x,g.enemies[0].y-CAMP.y)>=CAMP.wardRadius+g.enemies[0].radius-1e-9);
});
test('pets use exactly their owner elemental multiplier against both monsters and bosses capped at 65 to 200 percent',()=>{
 const hit=(season,kind,count)=>{const g=scene('gale'),p=g.players[0];p.runGear=Object.fromEntries(merchantItems.filter(i=>i.season==='spring').slice(0,count).map(i=>[i.slot,{...i,level:1}]));p.petLevels.spirit=1;syncPets(g,p);const pet=g.pets[0];pet.cooldown=0;
  const e=spawnEnemy(g,kind);e.x=pet.x+50;e.y=pet.y;e.season=season;e.hp=e.maxHp=1e6;e.damage=e.baseDamage=0;e.speed=e.baseSpeed=0;e.attackCd=999;tick(g,.01);return 1e6-e.hp;};
 assert.ok(Math.abs(hit('spring','boss',6)/hit('winter','boss',6)-2/.65)<1e-5);
 assert.ok(Math.abs(hit('spring','tank',6)/hit('winter','tank',6)-2.33/.65)<1e-5);
 assert.ok(Math.abs(hit('spring','boss',2)/hit('spring','tank',2)-1)<1e-5);
});
test('boss base HP is bounded and later waves grow by twenty percent through the 12-minute cap',()=>{
 const g=scene();g.time=180;assert.equal(spawnEnemy(g,'mini').baseMaxHp,6500*1.6);
 for(const [seconds,multiplier] of [[450,1],[540,1.2],[630,1.4],[720,1.6]]){g.time=seconds;assert.equal(spawnEnemy(g,'boss').baseMaxHp,Math.round(26000*1.6*multiplier));}
});
test('baseline bats live for three seconds and penetrate multiple enemies; shields expose a stable capacity',()=>{
 const g=scene('gale'),p=g.players[0];p.skills=[{id:'bat',level:1,cooldown:0}];const e=spawnEnemy(g,'tank');Object.assign(e,{x:p.x+200,y:p.y,speed:0,baseSpeed:0,damage:0,baseDamage:0,attackCd:999});tick(g,.01);const b=g.projectiles[0];assert.equal(b.pierce,Infinity);assert.ok(b.ttl>2.98&&b.ttl<3);p.skills=[];step(g,1);assert.ok(g.projectiles.includes(b));step(g,2.1);assert.ok(!g.projectiles.includes(b));
 const shield=scene(),a=shield.players[0];activateAbility(shield,a.id,'utility');const capacity=a.shield;a.shield-=12;const wire=snapshot(shield).players[0];assert.equal(wire.shieldMax,capacity);assert.equal(wire.shield,capacity-12);
});
