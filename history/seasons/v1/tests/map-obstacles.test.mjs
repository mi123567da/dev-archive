import test from 'node:test';
import assert from 'node:assert/strict';
import { createGame, tick, spawnEnemy, setInput } from '../game.js';
import { CAMP, REGIONS, TREE_OBSTACLES, ROCK_OBSTACLES, WORLD_DECORATIONS, ARENA_RULES, playerArena } from '../public/world.js';
import { moveAgainstObstacles, segmentBlockedByObstacle } from '../public/collision.js';

function scene(){const g=createGame({seed:1928,players:[{id:'p'}]});g.spawnBudget=-9999;const p=g.players[0];p.skills=[];p.regen=0;return {g,p};}
function testTree(){return TREE_OBSTACLES.find(t=>t.x>500&&t.x<4300&&t.y>500&&t.y<2700&&Math.hypot(t.x-CAMP.x,t.y-CAMP.y)>800&&TREE_OBSTACLES.every(o=>o===t||Math.hypot(t.x-o.x,t.y-o.y)>90));}
function testRock(){return ROCK_OBSTACLES.find(r=>r.x>500&&r.x<4300&&r.y>400&&r.y<2800&&ROCK_OBSTACLES.every(o=>o===r||Math.hypot(o.x-r.x,o.y-r.y)>90));}

test('world tree obstacles are deterministic, match visible tree decorations, and avoid the camp',()=>{
 assert.equal(WORLD_DECORATIONS.length,2720);assert.ok(TREE_OBSTACLES.length>100);
 const tree=testTree();assert.ok(tree);assert.ok(Math.hypot(tree.x-CAMP.x,tree.y-CAMP.y)>800);
 const source=WORLD_DECORATIONS.find(d=>d.kind===7&&d.r>=.56&&Math.abs(d.x-tree.x)<1e-9&&Math.abs(d.y+7-tree.y)<1e-9);
 assert.ok(source,'every collision tree must come from the shared visible decoration');
 assert.equal(tree.radius,12+source.r*8);
 assert.equal(tree.projectileRadius,25+source.r*13);
 assert.ok(TREE_OBSTACLES.every(t=>Number.isFinite(t.x)&&Number.isFinite(t.y)&&t.radius>0&&t.projectileRadius>t.radius));
});

test('large visible boulders become obstacles while small stones and key areas stay clear',()=>{
 assert.ok(ROCK_OBSTACLES.length>=20&&ROCK_OBSTACLES.length<30);
 for(const rock of ROCK_OBSTACLES){
  const source=WORLD_DECORATIONS.find(d=>d.kind===3&&d.r>=.9&&d.x===rock.x&&d.y===rock.y);
  assert.ok(source,'every rock obstacle is one of the visible large-stone decorations');
  assert.equal(rock.radius,8+source.r*4);assert.equal(rock.projectileRadius,10+source.r*4);
  assert.ok(Math.hypot(rock.x-CAMP.x,rock.y-CAMP.y)>=CAMP.safeRadius,'camp and spawn buffer remain clear');
  assert.ok(REGIONS.every(region=>Math.hypot(rock.x-region.x,rock.y-region.y)>=250),'seasonal waystones remain accessible');
  const final=playerArena(ARENA_RULES.end);
  assert.ok(rock.x<final.left-100||rock.x>final.right+100||rock.y<final.top-100||rock.y>final.bottom+100,'the final arena and its approaches remain clear');
 }
 assert.ok(WORLD_DECORATIONS.filter(d=>d.kind===3&&d.r<.9).every(small=>!ROCK_OBSTACLES.some(r=>r.x===small.x&&r.y===small.y)),'small and medium stones remain visual decoration');
});

test('large rocks stop player and monster movement and block attack segments',()=>{
 const rock=testRock();assert.ok(rock,'fixture has an isolated large boulder');
 for(const {name,radius} of [{name:'player',radius:16},{name:'monster',radius:19}]){
  const actor={x:rock.x+70,y:rock.y,radius};moveAgainstObstacles(actor,rock.x-70,rock.y,radius);
  assert.ok(Math.hypot(actor.x-rock.x,actor.y-rock.y)>=rock.radius+radius-.1,`${name} cannot overlap the boulder`);
  assert.ok(actor.x<rock.x,`${name} stops on the approach side instead of tunneling through`);
 }
 assert.equal(segmentBlockedByObstacle({x:rock.x-70,y:rock.y},{x:rock.x+70,y:rock.y}),true,'the boulder blocks a projectile or attack segment');
});

test('trees stop player movement, including a long dash, and enemy pursuit at their trunks',()=>{
 const tree=testTree(),{g,p}=scene();p.x=tree.x-90;p.y=tree.y;p.speed=330;setInput(g,p.id,{x:1,y:0});tick(g,.1);
 assert.ok(Math.hypot(p.x-tree.x,p.y-tree.y)>=tree.radius+(p.radius||16)-.1,'player cannot cross the trunk');
 const dashScene=scene(),dashPlayer=dashScene.p;dashPlayer.x=tree.x-220;dashPlayer.y=tree.y;dashPlayer.speed=330;
 setInput(dashScene.g,dashPlayer.id,{x:1,y:0,dash:true});tick(dashScene.g,.1);tick(dashScene.g,.1);
 assert.ok(Math.hypot(dashPlayer.x-tree.x,dashPlayer.y-tree.y)>=tree.radius+(dashPlayer.radius||16)-.1,'long dash cannot tunnel through the trunk');
 const e=spawnEnemy(g,'grunt');Object.assign(e,{x:tree.x-220,y:tree.y,speed:3600,baseSpeed:3600,attackCd:999});p.x=tree.x+110;p.y=tree.y;tick(g,.1);
 assert.ok(Math.hypot(e.x-tree.x,e.y-tree.y)>=tree.radius+e.radius-.1,'pursuing monster cannot cross the trunk');
});

test('hostile projectiles and laser beams are blocked by tree cover',()=>{
 const tree=testTree(),{g,p}=scene();p.x=tree.x+90;p.y=tree.y;p.hurtCd=0;
 g.projectiles=[{id:'tree-shot',x:tree.x-60,y:tree.y,vx:3600,vy:0,angle:0,damage:40,radius:6,enemy:true,kind:'enemy',ttl:2,pierce:1,hit:new Set()}];
 const hp=p.hp;tick(g,.05);assert.equal(p.hp,hp,'tree intercepted the hostile projectile');assert.equal(g.projectiles.length,0);
 p.hurtCd=0;g.zones=[{id:'tree-laser',kind:'laserBeam',x:tree.x-80,y:tree.y,x2:tree.x+180,y2:tree.y,radius:15,ttl:1,pulse:0,damage:40}];
 tick(g,.05);assert.equal(p.hp,hp,'tree cover also blocks a hostile line beam');
 const rock=testRock(),rockScene=scene(),rockPlayer=rockScene.p;rockPlayer.x=rock.x+90;rockPlayer.y=rock.y;rockPlayer.hurtCd=0;
 rockScene.g.projectiles=[{id:'rock-shot',x:rock.x-60,y:rock.y,vx:3600,vy:0,angle:0,damage:40,radius:6,enemy:true,kind:'enemy',ttl:2,pierce:1,hit:new Set()}];
 const rockHp=rockPlayer.hp;tick(rockScene.g,.05);assert.equal(rockPlayer.hp,rockHp,'a large boulder intercepts a hostile projectile');assert.equal(rockScene.g.projectiles.length,0);
});

test('friendly flying projectiles stop at tree and boulder cover without hitting enemies behind it',()=>{
 const kinds=['shadowArrow','star','wind','seed'];
 for(const obstacle of [testTree(),testRock()])for(const kind of kinds){
  const {g,p}=scene();p.x=obstacle.x+500;p.y=obstacle.y;
  const target=spawnEnemy(g,'tank');Object.assign(target,{x:obstacle.x+200,y:obstacle.y,hp:10000,maxHp:10000,speed:0,baseSpeed:0,damage:0,baseDamage:0,attackCd:999});
  g.projectiles=[{id:`friendly-${kind}`,x:obstacle.x-60,y:obstacle.y,vx:3600,vy:0,angle:0,damage:40,radius:6,kind,ownerId:p.id,ttl:2,pierce:1,hit:new Set(),burstRadius:40}];
  tick(g,.1);
  assert.equal(g.projectiles.length,0,`${kind} must be intercepted by obstacle at ${obstacle.x},${obstacle.y}`);
  assert.equal(target.hp,10000,`${kind} must not reach an enemy behind cover`);
  if(kind==='seed'){
   const impact=g.effects.find(effect=>effect.kind==='seedBurst');assert.ok(impact,'seed projectiles still explode when intercepted');
   assert.ok(Math.hypot(impact.x-obstacle.x,impact.y-obstacle.y)<obstacle.projectileRadius+20,'seed burst occurs at the cover edge, not beyond it');
  }
 }
 const tree=testTree(),{g,p}=scene();p.x=tree.x+500;p.y=tree.y;
 const summon={id:'bat-summon',x:tree.x-60,y:tree.y,vx:3600,vy:0,angle:0,damage:40,radius:6,kind:'bat',ownerId:p.id,ttl:2,pierce:Infinity,hit:new Set(),homing:true,enduring:true,hitTimes:new Map()};
 g.projectiles=[summon];tick(g,.1);
 assert.ok(g.projectiles.includes(summon),'persistent homing bats are summons, not cover-blocked shots');
});
