import test from 'node:test';import assert from 'node:assert/strict';
import {createGame,tick,spawnEnemy,setInput,activateAbility,snapshot} from '../game.js';
import {playerArena,REGIONS} from '../public/world.js';
import {affinity,merchantItems} from '../campaign.js';
import {MotionWorld} from '../public/motion.js';
function scene(){const g=createGame({players:[{id:'p',character:'shade'}],seed:2});g.spawnBudget=-1e6;const p=g.players[0];Object.assign(p,{x:1700,y:1000,hp:1e6,maxHp:1e6,regen:0,nextXp:1e9,skills:[]});return g;}
function step(g,seconds){for(let i=0;i<Math.round(seconds/.02);i++)tick(g,.02);}
function boss(g,phase){const e=spawnEnemy(g,'boss',{region:REGIONS[0]});Object.assign(e,{x:1500,y:1000,phase,attackCd:0,speed:0,baseSpeed:0});return e;}
test('boss elemental damage is 65 percent without matching gear and never exceeds 200 percent',()=>{
 const p={runGear:{}};assert.equal(affinity(p,'spring').bossAttack,.65);
 for(const item of merchantItems.filter(i=>i.season==='spring')){p.runGear[item.slot]={...item,level:4};const a=affinity(p,'spring');assert.ok(a.bossAttack>=.65&&a.bossAttack<=2);}
 assert.equal(affinity(p,'spring').bossAttack,2);assert.equal(affinity(p,'winter').bossAttack,.65);
});
test('shrinking arena constrains players, monsters, corpses and local prediction',()=>{
 const g=scene(),p=g.players[0];assert.equal(playerArena(60).left,0);assert.equal(playerArena(390).left,850);
 g.time=719.8;g.bossSpawnCount=8;g.fieldBossCount=12;p.x=100;p.y=100;const e=boss(g,0);e.x=400;e.y=400;e.attackCd=999;
 tick(g,.01);const a=playerArena(g.time);assert.ok(p.x>=a.left+22&&p.y>=a.top+22);assert.ok(e.x>=a.left+e.radius&&e.x<=a.right-e.radius);assert.ok(e.y>=a.top+e.radius&&e.y<=a.bottom-e.radius);
 setInput(g,p.id,{x:-1,y:-1,dash:true});tick(g,.02);assert.ok(p.x>=a.left+22);p.abilityCooldowns.secondary=0;activateAbility(g,p.id,'secondary');assert.ok(p.x>=a.left+22&&p.y>=a.top+22);
 p.dead=true;p.x=10;tick(g,.02);assert.ok(p.x>=a.left+22);
 const m=new MotionWorld();p.dead=false;m.ingest([p],0,{localId:p.id,arena:a});const rendered=m.sample(p,16,.016,{local:true,input:{x:-1,y:-1}});assert.ok(rendered.x>=a.left+22&&rendered.y>=a.top+22);assert.equal(snapshot(g).arena.left,playerArena(g.time).left);
});
test('boss slam warns, stays airborne, locks its landing point and can be escaped',()=>{
 const g=scene(),p=g.players[0],e=boss(g,3),hp=p.hp;tick(g,.02);const h=g.hazards.find(h=>h.kind==='bossSlam');assert.ok(h);assert.ok(snapshot(g).enemies[0].airborne);assert.equal(p.hp,hp);
 const landing={x:h.x,y:h.y};p.y+=400;step(g,1.5);assert.equal(p.hp,hp);assert.ok(Math.hypot(e.x-landing.x,e.y-landing.y)<1);assert.equal(e.airborneUntil,0);
 const hit=scene(),victim=hit.players[0];boss(hit,3);step(hit,1.5);assert.ok(victim.hp<victim.maxHp);
});
test('full-world shockwave hits far players once and dodge invulnerability avoids it',()=>{
 function run(dodge){const g=scene(),p=g.players[0];boss(g,4);tick(g,.02);assert.ok(g.effects.some(e=>e.kind==='waveWarning'));p.x=3300;step(g,1.4);assert.ok(g.zones.some(z=>z.kind==='shockwave'));step(g,1.5);if(dodge){setInput(g,p.id,{x:0,y:0,dash:true});tick(g,.02);assert.ok(p.invulnerable>.75);}step(g,.7);return p.hp;}
 assert.ok(run(false)<1e6);assert.equal(run(true),1e6);
});
test('pause freezes arena and boss warnings; slain bosses cancel their attacks',()=>{
 const g=scene(),p=g.players[0],e=boss(g,3);tick(g,.02);const ttl=g.hazards[0].ttl,time=g.time;p.choices=[{id:'pause'}];step(g,1);assert.equal(g.time,time);assert.equal(g.hazards[0].ttl,ttl);p.choices=[];e.hp=0;tick(g,.02);assert.equal(g.hazards.length,0);assert.equal(p.hp,1e6);
});
