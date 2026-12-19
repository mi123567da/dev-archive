import test from 'node:test';
import assert from 'node:assert/strict';
import { createGame, tick, setInput, spawnEnemy } from '../game.js';
import { CAMP, inCamp } from '../public/world.js';

test('entering the small camp ring freezes world time, enemies and attacks but permits walking out',()=>{
 const g=createGame({seed:83,players:[{id:'p'}]}),p=g.players[0];g.spawnBudget=-9999;p.x=CAMP.x+70;p.y=CAMP.y;p.skills=[];p.regen=0;g.time=42;g.elapsed=42;
 const enemy=spawnEnemy(g,'grunt');Object.assign(enemy,{x:CAMP.x+720,y:CAMP.y,speed:140,baseSpeed:140,attackCd:0});
 const shot={id:'frozen-shot',x:CAMP.x+260,y:CAMP.y,vx:-180,vy:0,damage:10,radius:6,enemy:true,ttl:2,hit:new Set()};g.projectiles=[shot];
 setInput(g,p.id,{x:1,y:0});const enemyStart={x:enemy.x,y:enemy.y},shotStart={x:shot.x,y:shot.y},hp=p.hp;
 for(let i=0;i<20&&inCamp(p);i++)tick(g,.1);
 assert.equal(g.time,42);assert.equal(g.elapsed,42);assert.deepEqual({x:enemy.x,y:enemy.y},enemyStart);assert.deepEqual({x:shot.x,y:shot.y},shotStart);assert.equal(p.hp,hp);
 assert.ok(p.x>CAMP.x+CAMP.radius&&!inCamp(p),'player movement alone can leave the camp pause');
 tick(g,.1);assert.ok(g.time>42&&g.elapsed>42,'the run resumes after leaving the inner ring');
});

test('one living player entering camp pauses the shared co-op simulation',()=>{
 const g=createGame({seed:84,players:[{id:'inside'},{id:'outside'}]});g.spawnBudget=-9999;const [inside,outside]=g.players;inside.x=CAMP.x;inside.y=CAMP.y;outside.x=3200;outside.y=1500;inside.skills=[];outside.skills=[];
 const enemy=spawnEnemy(g,'grunt');Object.assign(enemy,{x:outside.x-100,y:outside.y,speed:180,baseSpeed:180,attackCd:999});const before={x:enemy.x,y:enemy.y,time:g.time};
 setInput(g,outside.id,{x:-1,y:0});tick(g,.1);
 assert.equal(g.time,before.time);assert.deepEqual({x:enemy.x,y:enemy.y},{x:before.x,y:before.y});assert.ok(outside.x<3200,'either player can still move to leave the shared pause');
});
