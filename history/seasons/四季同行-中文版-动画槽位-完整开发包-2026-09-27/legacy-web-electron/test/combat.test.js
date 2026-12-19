import test from 'node:test';
import assert from 'node:assert/strict';
import {createGame as createWorld,tick,activateAbility,placeSignal,snapshot} from '../game.js';
function createGame(options){const g=createWorld(options);g.players.forEach((p,i)=>{p.x=1155+i*90;p.y=800;});return g;}

function scene(){const g=createGame({seed:44,players:[{id:'s',character:'shade'},{id:'b',character:'bloom'}]});g.spawnBudget=-10000;for(const p of g.players){p.skills=[];p.regen=0;}return g;}
function foe(g,kind,x,y,extra={}){const e={id:`e${g.enemies.length}`,kind,season:'spring',x,y,hp:1000,maxHp:1000,radius:20,speed:0,damage:10,xp:5,attackCd:999,angle:Math.PI,frozen:0,slow:0,vulnerable:0,orbitHits:{},...extra};g.enemies.push(e);return e;}
function shot(g,p,e,kind){g.projectiles.push({id:'shot',x:e.x,y:e.y,vx:0,vy:0,ttl:1,damage:10,radius:5,kind,enemy:false,ownerId:p.id,pierce:1,hit:new Set()});tick(g,.01);}

test('shadow ability moves, marks the path, leaves a lure and cannot be spammed',()=>{
  const g=scene(),p=g.players[0],start=p.x,e=foe(g,'grunt',p.x+100,p.y);
  assert.equal(activateAbility(g,p.id),true);assert.equal(p.x,start+230);for(let i=0;i<5;i++)tick(g,.05);
  assert.equal(e.shadowOwner,p.id);assert.ok(e.shadowUntil>g.elapsed);assert.equal(g.decoys.length,1);
  assert.equal(activateAbility(g,p.id),false);tick(g,.05);
  assert.ok(Math.cos(e.angle)<0,'ordinary enemies turn toward the decoy instead of chasing the teleported player');
  p.dead=true;p.abilityCd=0;assert.equal(activateAbility(g,p.id),false);
});

test('bloom ability heals, controls, and a partner crossing it clears enemy bullets',()=>{
  const g=scene(),[shade,bloom]=g.players,e=foe(g,'charger',1350,800);bloom.hp=50;
  assert.equal(activateAbility(g,bloom.id),true);tick(g,.05);
  assert.ok(bloom.hp>50);assert.ok(e.frozen>0);assert.equal(shade.abilityCd,0);
  activateAbility(g,shade.id);assert.ok(g.zones.some(z=>z.kind==='corridor'));
  assert.match(snapshot(g).teamCue,/花影回廊/);
  g.projectiles.push({id:'hostile',x:shade.x,y:shade.y,vx:0,vy:0,ttl:2,damage:50,radius:6,enemy:true});
  const hp=shade.hp;tick(g,.05);assert.equal(shade.hp,hp);assert.equal(g.projectiles.length,0);
});

test('partner bloom hits consume a shadow mark and interrupt nearby ordinary attacks',()=>{
  const g=scene(),[shade,bloom]=g.players,e=foe(g,'charger',shade.x+100,shade.y);
  activateAbility(g,shade.id);for(let i=0;i<5;i++)tick(g,.05);e.charge={wait:1,ttl:1,vx:100,vy:0};shot(g,bloom,e,'wind');
  assert.match(snapshot(g).teamCue,/花影共鸣/);assert.equal(e.shadowUntil,0);assert.equal(e.charge,null);assert.ok(e.frozen>0);
  const solo=scene(),one=solo.players[0],target=foe(solo,'grunt',one.x+100,one.y);activateAbility(solo,one.id);shot(solo,one,target,'wind');
  assert.ok(!solo.effects.some(e=>e.kind==='combo'),'a solo character cannot fake a two-player combo');
});

test('frost and lightning require different owners for shatter cooperation',()=>{
  for(const sameOwner of [false,true]){
    const g=scene(),[first,second]=g.players,e=foe(g,'tank',1300,800);
    first.skills=[{id:'frost',level:1,branch:null,cooldown:0}];tick(g,.05);assert.equal(e.frostOwner,first.id);first.skills=[];
    const caster=sameOwner?first:second;caster.skills=[{id:'lightning',level:1,branch:null,cooldown:0}];tick(g,.05);
    assert.equal(g.effects.some(e=>e.kind==='combo'&&e.label==='霜雷共振'),!sameOwner);
  }
});

test('warden shields front-facing star attacks, can be flanked and broken with wind',()=>{
  const g=scene(),[shade,bloom]=g.players,guard=foe(g,'warden',1300,800),ranged=foe(g,'ranged',1360,800);
  shot(g,shade,ranged,'star');assert.equal(ranged.hp,1000);assert.ok(g.effects.some(e=>e.kind==='shieldBlock'));
  shade.x=1500;shot(g,shade,ranged,'star');assert.equal(ranged.hp,993.5,'a flank bypasses the shield');
  shot(g,bloom,guard,'wind');assert.ok(guard.guardBrokenUntil>g.elapsed);
  shade.x=1155;shot(g,shade,ranged,'star');assert.ok(Math.abs(ranged.hp-987)<1e-8,'a broken shield cannot protect its allies');
});

test('hexer and charger coordinate a warned trap; killing the caster breaks the combo',()=>{
  const g=scene(),hexer=foe(g,'hexer',1000,800,{attackCd:0}),charger=foe(g,'charger',1100,700);
  tick(g,.05);assert.equal(charger.comboPartner,hexer.id);assert.ok(charger.charge.wait>1);
  assert.ok(g.hazards.some(h=>h.kind==='snare'&&h.partnerId===charger.id));assert.ok(g.effects.some(e=>e.label==='藤缚冲阵'));
  hexer.hp=0;tick(g,.05);assert.equal(charger.charge,null);assert.ok(!g.hazards.some(h=>h.kind==='snare'));
});

test('shielded volley has a telegraph and breaks when its shield partner is interrupted',()=>{
  const g=scene(),guard=foe(g,'warden',1300,800),ranged=foe(g,'ranged',1320,800,{attackCd:0});
  tick(g,.05);assert.ok(g.hazards.some(h=>h.kind==='volley'));assert.ok(g.effects.some(e=>e.label==='护阵齐射'));
  shot(g,g.players[1],guard,'wind');assert.ok(!g.hazards.some(h=>h.kind==='volley'));
});

test('signals clamp coordinates, rate-limit repeats and abilities reject upgrade pauses',()=>{
  const g=scene(),p=g.players[0];assert.equal(placeSignal(g,p.id,NaN,10),false);
  assert.equal(placeSignal(g,p.id,-900,99999),true);const signal=g.effects.find(e=>e.kind==='signal');
  assert.equal(signal.x,22);assert.equal(signal.y,3178);assert.equal(placeSignal(g,p.id,100,100),false);
  g.players[1].choices=[{id:'pending'}];assert.equal(activateAbility(g,p.id),false);
});


test('cosmetic attack effects cannot evict an unexpired danger warning',()=>{
  const g=scene(),p=g.players[0];foe(g,'tank',p.x+150,p.y);
  p.skills=[{id:'star',level:1,cooldown:0}];
  g.effects=[{id:'critical-warning',kind:'telegraph',x:p.x,y:p.y,radius:80,ttl:2,maxTtl:2,enemy:true},...Array.from({length:159},(_,i)=>({id:`cosmetic-${i}`,kind:'muzzle',x:0,y:0,radius:10,ttl:2,maxTtl:2}))];
  tick(g,.05);assert.ok(g.effects.some(e=>e.id==='critical-warning'));assert.ok(g.effects.length<=160);
});
