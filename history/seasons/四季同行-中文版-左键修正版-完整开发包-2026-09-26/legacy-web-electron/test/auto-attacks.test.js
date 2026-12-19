import test from 'node:test';
import assert from 'node:assert/strict';
import {createGame,tick,catalog,choose,snapshot} from '../game.js';
import {TREE_OBSTACLES,ROCK_OBSTACLES} from '../public/world.js';
function scene(character,level=1,branch=null){const g=createGame({players:[{id:'p',character}],seed:55});g.spawnBudget=-10000;const p=g.players[0];Object.assign(p,{x:900,y:650,hp:10000,maxHp:10000,regen:0});Object.assign(p.skills[0],{level,branch,cooldown:0});return [g,p];}
function enemy(g,x=1100,y=650){const e={id:'enemy'+g.enemies.length,kind:'tank',season:'spring',x,y,hp:100000,maxHp:100000,radius:18,speed:0,damage:0,xp:0,attackCd:999,phase:0,angle:0,frozen:0,slow:0,vulnerable:0,orbitHits:{}};g.enemies.push(e);return e;}
function step(g,seconds){for(let t=0;t<seconds-1e-8;t+=.05)tick(g,Math.min(.05,seconds-t));}
test('flower is the bloom starter, pulses repeatedly without firing, expires, and never applies frost',()=>{
 const [g,p]=scene('bloom'),e=enemy(g);p.aimX=600;p.aimY=650;tick(g,.01);
 assert.equal(p.skills[0].id,'flower');assert.equal(g.projectiles.length,0);const f=g.zones[0];assert.equal(f.kind,'flower');assert.equal(f.x,e.x);assert.equal(f.radius,100);
 p.skills=[];const hp=e.hp;step(g,1.1);assert.ok(e.hp<hp-3);assert.equal(e.slow,0);assert.equal(e.frostUntil,undefined);step(g,7);assert.equal(g.zones.filter(z=>z.kind==='flower').length,0);
});
test('flower branches grow radius or concurrent count and replace only their owner oldest flower',()=>{
 const [wide]=scene('bloom',5,'expanse');enemy(wide);step(wide,.05);assert.equal(wide.zones[0].radius,260);
 for(const [level,cap] of [[3,2],[4,3],[5,4]]){const [g,p]=scene('bloom',level,'garden');const e=enemy(g);
  step(g,7);assert.equal(g.zones.filter(z=>z.kind==='flower').length,cap);const before=e.hp;step(g,.6);assert.ok(before-e.hp>=cap*3,'every flower continues damaging');
  g.zones.push({id:'peerFlower',kind:'flower',ownerId:'peer',x:100,y:100,radius:100,ttl:10,pulse:1,damage:1});const old=g.zones[0].id;p.skills[0].cooldown=0;tick(g,.01);
  assert.ok(!g.zones.some(z=>z.id===old));assert.ok(g.zones.some(z=>z.id==='peerFlower'));assert.equal(g.zones.filter(z=>z.ownerId===p.id).length,cap);
 }
});
test('shade starts with the compatible shadowOrb skill ID but fires a named, infinitely piercing shadow arrow',()=>{
 const [g,p]=scene('shade');p.y=500;const foes=Array.from({length:12},(_,i)=>enemy(g,950+i*45,p.y));tick(g,.01);const arrow=g.projectiles[0];
 assert.equal(p.skills[0].id,'shadowOrb');assert.equal(arrow.kind,'shadowArrow');assert.equal(arrow.source,'shadowArrow');assert.equal(arrow.name,'穿影箭');assert.equal(arrow.pierce,Infinity);
 const visible=snapshot(g).projectiles[0];assert.equal(visible.kind,'shadowArrow');assert.equal(visible.source,'shadowArrow');assert.equal(visible.name,'穿影箭');
 p.skills=[];assert.equal(Math.round(Math.hypot(arrow.vx,arrow.vy)),720);step(g,2.1);assert.ok(foes.every(e=>e.hp<e.maxHp));assert.equal(arrow.hit.size,12);const hp=foes[0].hp;step(g,1.7);assert.equal(foes[0].hp,hp);step(g,.3);assert.ok(!g.projectiles.includes(arrow));
});
test('automatic shadow arrows point at the nearest live enemy instead of the mouse aim vector',()=>{
 const [g,p]=scene('shade');p.x=900;p.y=650;p.skills[0].cooldown=0;
 const nearestEnemy=enemy(g,p.x+90,p.y),cursorSideEnemy=enemy(g,p.x,p.y+150);p.aimX=p.x;p.aimY=p.y+500;
 tick(g,.01);
 const arrow=g.projectiles.find(b=>b.kind==='shadowArrow');assert.ok(arrow);assert.equal(arrow.angle,0);
 assert.ok(arrow.vx>0&&Math.abs(arrow.vy)<1e-9,'the arrow travels straight toward the closest live enemy');
 assert.equal(arrow.targetId,undefined);
 assert.ok(nearestEnemy.x<p.x+100&&cursorSideEnemy.y>nearestEnemy.y,'fixture puts the nearest target to the right and cursor aim downward');
});
test('shadow arrows return and re-fire at most four times while subsequent attacks keep firing',()=>{
 const [g,p]=scene('shade',5,'echo');p.y=500;const e=enemy(g,1080,p.y);tick(g,.01);const first=g.projectiles[0];assert.equal(first.kind,'shadowArrow');step(g,1);assert.ok(first.returning);assert.ok(g.projectiles.some(b=>b.id!==first.id&&b.kind==='shadowArrow'));
 p.skills=[];const hp=e.hp;step(g,6.6);assert.equal(first.returns,4);assert.equal(first.returning,false);assert.ok(e.hp<hp-20,'outgoing and returning legs can hit again');assert.ok(g.projectiles.includes(first));step(g,2);assert.equal(first.returns,4);step(g,.5);assert.ok(!g.projectiles.includes(first));
});
test('shadow arrows are stopped by tree trunks before they can damage targets behind them',()=>{
 const [g,p]=scene('shade');
 const tree=TREE_OBSTACLES.find(t=>t.x>350&&t.x<4450&&t.y>350&&t.y<2850&&Math.hypot(t.x-2400,t.y-1600)>900);
 assert.ok(tree,'fixture has a forest tree away from the camp and world edges');
 p.x=tree.x-tree.projectileRadius-70;p.y=tree.y;
 const target=enemy(g,tree.projectileRadius+90,0);target.x=tree.x+tree.projectileRadius+90;target.y=tree.y;
 const arrow={id:'tree-arrow',kind:'shadowArrow',source:'shadowArrow',name:'穿影箭',ownerId:p.id,x:p.x,y:p.y,vx:500,vy:0,angle:0,radius:14,damage:50,ttl:2,pierce:Infinity,hit:new Set()};
 g.projectiles.push(arrow);p.skills=[];tick(g,.5);assert.equal(target.hp,target.maxHp);assert.ok(!g.projectiles.includes(arrow),'the arrow expires at the blocking tree');
});
test('shadow arrows are stopped by large boulders before they can damage targets behind them',()=>{
 const [g,p]=scene('shade'),rock=ROCK_OBSTACLES.find(r=>r.x>500&&r.x<4300&&r.y>400&&r.y<2800&&ROCK_OBSTACLES.every(o=>o===r||Math.hypot(o.x-r.x,o.y-r.y)>90));
 assert.ok(rock,'fixture has an isolated large boulder');p.x=rock.x-80;p.y=rock.y;
 const target=enemy(g,rock.x+100,rock.y),arrow={id:'rock-arrow',kind:'shadowArrow',source:'shadowArrow',name:'穿影箭',ownerId:p.id,x:p.x,y:p.y,vx:500,vy:0,angle:0,radius:14,damage:50,ttl:2,pierce:Infinity,hit:new Set()};
 g.projectiles.push(arrow);p.skills=[];for(let i=0;i<5&&g.projectiles.includes(arrow);i++)tick(g,.1);assert.equal(target.hp,target.maxHp);assert.ok(!g.projectiles.includes(arrow),'the arrow expires at the blocking boulder');
});
test('enduring bats repeatedly damage a target, remain after hits and expire at twenty active seconds',()=>{
 const [g,p]=scene('gale',5,'enduring'),e=enemy(g,1010);tick(g,.01);const bats=[...g.projectiles];p.skills=[];step(g,1);assert.ok(bats.every(b=>g.projectiles.includes(b)));const hp=e.hp;
 step(g,3);assert.ok(e.hp<hp-20);g.enemies=[];p.x=25;p.y=25;step(g,15.5);assert.ok(bats.every(b=>g.projectiles.includes(b)),'bats remain in the map even without targets');
 p.choices=[{id:'pause'}];step(g,5);assert.ok(bats.every(b=>g.projectiles.includes(b)));p.choices=[];step(g,.6);assert.equal(g.projectiles.length,0);
});
test('new branches are real level-three choices and character-exclusive',()=>{
 for(const [character,skill,branch] of [['bloom','flower','garden'],['shade','shadowOrb','echo'],['gale','bat','enduring']]){
  let found=false;
  for(let seed=1;seed<100&&!found;seed++){const [g,p]=scene(character,2);g.randomState=seed;p.petLevels.dragon=p.petLevels.dog=5;p.skills.push(...catalog.skills.filter(s=>!s.character).slice(0,5).map(s=>({id:s.id,level:5,cooldown:999})));g.pickups.push({id:'xp',x:p.x,y:p.y,kind:'xp',value:p.nextXp,age:0});tick(g,.01);
   assert.ok(!p.choices.some(c=>c.skillId&&catalog.skills.find(s=>s.id===c.skillId)?.character&&catalog.skills.find(s=>s.id===c.skillId).character!==character));
   const option=p.choices.find(c=>c.id===`branch:${skill}:${branch}`);if(option){assert.ok(choose(g,'p',option.id));assert.equal(p.skills[0].branch,branch);assert.equal(p.skills[0].level,3);found=true;}
  }assert.ok(found,branch);
 }
});
