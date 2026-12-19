import {REGIONS} from '../public/world.js';
import test from 'node:test';
import assert from 'node:assert/strict';
import {encounters} from '../content.js';
import {createGame as createWorld,tick,activateAbility,catalog,spawnEnemy} from '../game.js';
function createGame(options){const g=createWorld(options);g.players.forEach((p,i)=>{p.x=1155+i*90;p.y=800;});return g;}
test('sixteen encounter templates retain all unique creatures and boss pairs in one world',()=>{
  assert.equal(new Set(encounters.map(e=>e.featured.id)).size,16);
  assert.equal(new Set(encounters.map(e=>e.featured.name)).size,16);
  assert.equal(new Set(encounters.map(e=>e.roster.join(','))).size,16);
  for(const stage of encounters){
    const g=createGame({stage:0,seed:400+stage.id,players:[{id:'p'}]});g.time=90;g.players[0].skills=[];g.players[0].hp=1e6;
    spawnEnemy(g,'special',{region:REGIONS[Math.floor(stage.id/4)],encounterId:stage.id});
    const featured=g.enemies.find(e=>e.kind==='special');assert.ok(featured,`stage ${stage.id} spawns its exclusive monster`);
    assert.equal(featured.featuredId,stage.featured.id);assert.equal(featured.style,stage.featured.style);
    assert.equal(catalog.encounters[stage.id].boss,stage.boss);
  }
});
test('equipped prism changes projectile behavior and a cloak blocks one hit only',()=>{
  const g=createGame({seed:1,players:[{id:'p',equipment:['prism','mossCloak']}]});g.spawnBudget=-10000;
  const p=g.players[0];p.regen=0;p.skills=[{id:"star",level:1,cooldown:0}];
  const e={id:'e',x:p.x+100,y:p.y,hp:1000,maxHp:1000,kind:'grunt',radius:16,speed:0,damage:10,xp:0,frozen:0,slow:0,vulnerable:0,attackCd:99,orbitHits:{}};g.enemies=[e];
  tick(g,.1);assert.ok(g.projectiles.some(b=>b.pierce===2&&b.gilded));
  e.x=p.x;const hp=p.hp;tick(g,.01);assert.equal(p.hp,hp);e.x=p.x;e.y=p.y;tick(g,.01);assert.ok(p.hp<hp);
});
test('kin branch heals a nearby partner when its owner uses a character ability',()=>{
  const g=createGame({players:[{id:'s',equipment:['kinBranch']},{id:'b',character:'bloom'}]});g.players[1].hp=50;
  activateAbility(g,'s');assert.equal(g.players[1].hp,62);
});


test('exclusive monster attacks create real delayed impacts, projectiles, healing and splits',()=>{
  for(const style of ['leaper','trap','sniper','spiral','sprayer','orbiter','healer','splitter']){
    const stage=encounters.find(e=>e.featured.style===style),g=createGame({stage:0,seed:902,players:[{id:'p'}]});g.time=90;
    const p=g.players[0];p.skills=[];p.regen=0;p.hp=p.maxHp=10000;
    spawnEnemy(g,'special',{region:REGIONS[Math.floor(stage.id/4)],encounterId:stage.id});
    const e=g.enemies.find(e=>e.kind==='special');assert.ok(e);g.enemies=[e];g.effects=[];g.projectiles=[];g.hazards=[];g.spawnBudget=-10000;
    e.x=p.x-150;e.y=p.y;e.speed=0;e.attackCd=0;e.frozen=0;e.hp=e.maxHp;
    if(style==='healer'){g.enemies.push({...e,id:'wounded',kind:'grunt',style:undefined,x:e.x+40,hp:1,attackCd:100});tick(g,.01);assert.ok(g.enemies.find(e=>e.id==='wounded').hp>1);}
    else if(style==='splitter'){e.hp=0;tick(g,.01);assert.equal(g.enemies.filter(child=>child.summonerId===e.id).length,3);}
    else if(['leaper','trap','sniper'].includes(style)){tick(g,.01);assert.ok(g.effects.some(e=>e.kind==='telegraph'));const hp=p.hp;for(let i=0;i<40;i++)tick(g,.05);assert.ok(p.hp<hp,style+' deals actual damage after warning');}
    else{tick(g,.01);assert.ok(g.projectiles.some(p=>p.enemy),style+' fires hostile projectiles');}
  }
});
