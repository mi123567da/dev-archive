import test from 'node:test';
import assert from 'node:assert/strict';
import {createGame as createWorld,tick,activateAbility,choose,snapshot,catalog} from '../game.js';
function createGame(options){const g=createWorld(options);g.players.forEach((p,i)=>{p.x=1155+i*90;p.y=800;});for(const site of catalog.explorationSites)g.monumentCooldowns[site.id]=9999;return g;}
import {syncPets,hurtPet} from '../pets.js';
const scene=(character='gale')=>{const g=createGame({players:[{id:'p',character}],seed:44});g.spawnBudget=-10000;g.players[0].skills=[];g.players[0].regen=0;return g;};
function step(g,seconds){for(let t=0;t<seconds-1e-8;t+=.05)tick(g,Math.min(.05,seconds-t));}
function enemy(g,kind='tank',extra={}){const p=g.players[0];const e={id:'e'+g.enemies.length,kind,season:'spring',x:p.x+100,y:p.y,hp:10000,maxHp:10000,radius:18,speed:0,damage:10,xp:0,attackCd:0,phase:0,angle:0,frozen:0,slow:0,vulnerable:0,orbitHits:{},...extra};g.enemies.push(e);return e;}
test('wind spirit can be summoned again after cooldown without replacing or reviving previous spirits',()=>{
 const g=scene(),p=g.players[0];assert.equal(activateAbility(g,'p','utility'),true);const pet=g.pets[0];assert.equal(pet.kind,'spirit');assert.equal(pet.maxHp,p.maxHp*1.35);
 assert.equal(activateAbility(g,'p','utility'),false);hurtPet(g,pet,9999);assert.equal(pet.reviveLeft,30);
 p.abilityCooldowns.utility=0;assert.equal(activateAbility(g,'p','utility'),true);assert.equal(g.pets.length,2);assert.equal(pet.hp,0);assert.equal(pet.reviveLeft,30);assert.equal(g.pets[1].hp,g.pets[1].maxHp);
 assert.equal(activateAbility(g,'p','utility'),false);step(g,29.9);assert.equal(pet.hp,0);step(g,.2);assert.ok(pet.hp>0);assert.equal(g.pets.length,2);
 assert.equal(activateAbility(g,'p','utility'),true);assert.equal(g.pets.length,3);
});

test('wind spirits cap at three with independent identities and fixed individual stats',()=>{
 const g=scene(),p=g.players[0];for(let i=0;i<3;i++){p.abilityCooldowns.utility=0;assert.ok(activateAbility(g,'p','utility'));}
 assert.equal(p.spiritCount,3);assert.equal(p.petLevels.spirit,1);assert.equal(g.pets.length,3);assert.equal(new Set(g.pets.map(a=>a.id)).size,3);
 assert.ok(g.pets.every(a=>a.level===1&&a.maxHp===p.maxHp*1.35&&Math.hypot(a.x-p.x,a.y-p.y)<51));
 p.abilityCooldowns.utility=0;assert.equal(activateAbility(g,'p','utility'),false);assert.equal(p.abilityCooldowns.utility,0);
 p.spiritCount=160;syncPets(g,p);assert.equal(g.pets.length,3);assert.equal(p.spiritCount,3);for(const pet of g.pets)hurtPet(g,pet,999999);assert.ok(g.pets.every(a=>a.reviveLeft===30));
 assert.ok(activateAbility(g,'p','secondary'));assert.ok(g.pets.every(a=>a.hp===a.maxHp&&a.reviveLeft===0&&a.boosted));
 p.abilityCooldowns.utility=0;assert.equal(activateAbility(g,'p','utility'),false);assert.equal(g.pets.length,3);assert.equal(g.pets.at(-1).maxHp,p.maxHp*1.35*1.5);
 const fresh=scene();assert.equal(fresh.players[0].spiritCount,0);assert.equal(fresh.pets.length,0);
});
test('pet revival freezes while choices pause the game and cannot be skipped by upgrading',()=>{
 const g=scene(),p=g.players[0];p.petLevels.dragon=1;syncPets(g,p);const pet=g.pets[0];hurtPet(g,pet,9999);p.choices=[{id:'pet:dragon:2',kind:'pet',petId:'dragon',petLevel:2}];step(g,5);assert.equal(pet.reviveLeft,30);
 assert.equal(choose(g,'p','pet:dragon:2'),true);assert.equal(pet.hp,0);assert.equal(pet.reviveLeft,30);
});
test('dragon grows and dogs increase to five; ownership is enforced by real offered upgrades',()=>{
 const g=scene('shade'),p=g.players[0];let learned=false;
 for(let i=0;i<30&&!learned;i++){
  g.pickups.push({id:'xp'+i,x:p.x,y:p.y,kind:'xp',value:p.nextXp,age:0});tick(g,.01);
  const petChoice=p.choices.find(c=>c.petId==='dragon');assert.equal(choose(g,'p','pet:dog:99'),false);
  const pick=petChoice||p.choices.find(c=>c.kind!=='characterPath')||p.choices[0];choose(g,'p',pick.id);learned=!!petChoice;
 }
 assert.ok(learned);const dragon=g.pets.find(a=>a.kind==='dragon'),size=dragon.radius,hp=dragon.maxHp;
 p.petLevels.dragon=5;p.petLevels.dog=5;syncPets(g,p);assert.ok(dragon.radius>size&&dragon.maxHp>hp);assert.equal(g.pets.filter(a=>a.kind==='dog').length,5);syncPets(g,p);assert.equal(g.pets.length,6);
});
test('wind buff heals, boosts pet damage and max HP by 50% for 10 seconds, expires without stacking, and branches differ',()=>{
 for(const path of ['tempest','renewal']){
  const g=scene(),p=g.players[0];p.characterPath=path;p.pathLevel=3;activateAbility(g,'p','utility');const pet=g.pets[0];pet.hp=20;
  assert.equal(activateAbility(g,'p','secondary'),true);assert.equal(pet.maxHp,p.maxHp*1.35*1.5);assert.equal(p.abilityCooldowns.secondary,path==='renewal'?2.75:5);assert.ok(pet.hp>100);
  const max=pet.maxHp;p.abilityCooldowns.secondary=0;activateAbility(g,'p','secondary');assert.equal(pet.maxHp,max);
  step(g,10.1);assert.equal(pet.maxHp,p.maxHp*1.35);assert.ok(pet.hp<=pet.maxHp);
 }
});
test('pets deal real damage and the damage branch increases output',()=>{
 const damage=[];for(const path of [null,'tempest']){const g=scene(),p=g.players[0];p.characterPath=path;p.pathLevel=3;p.petLevels.dog=1;syncPets(g,p);const e=enemy(g,'tank',{x:p.x+45,attackCd:999});step(g,3);damage.push(e.maxHp-e.hp);e.x=g.pets[0].x;e.y=g.pets[0].y;tick(g,.01);assert.ok(g.pets[0].hp<g.pets[0].maxHp);}
 assert.ok(damage[0]>0&&damage[1]>damage[0]*1.25);
});
test('laser warns before damage and is interrupted by freezing or killing the caster',()=>{
 const g=scene(),p=g.players[0],e=enemy(g,'laser',{x:p.x-100});const hp=p.hp;tick(g,.01);assert.ok(g.hazards.some(h=>h.kind==='laser'));assert.equal(p.hp,hp);
 step(g,1.1);assert.equal(p.hp,hp);step(g,.2);assert.ok(p.hp<hp);e.frozen=2;tick(g,.05);assert.equal(g.zones.some(z=>z.kind==='laserBeam'),false);
});
test('venom throws damaging poison and death explosion survives corpse removal, with only one warning',()=>{
 const g=scene(),p=g.players[0],e=enemy(g,'venom',{x:p.x+90});tick(g,.01);assert.ok(g.hazards.some(h=>h.kind==='poison'));step(g,1.2);assert.ok(p.hp<p.maxHp);g.zones=[];g.hazards=[];p.hurtCd=0;
 e.hp=0;tick(g,.01);assert.equal(g.enemies.length,0);assert.equal(g.hazards.filter(h=>h.kind==='venomDeath').length,1);const hp=p.hp;step(g,.7);assert.equal(p.hp,hp);step(g,.3);assert.ok(p.hp<hp);assert.equal(g.hazards.length,0);
});
test('final fight stays within the 12-minute clock, boss spawns only once, and nightmare is stronger',()=>{
 const g=scene();g.players[0].x=1155;g.players[0].y=800;g.fieldBossCount=100;g.bossSpawnCount=7;g.time=599.9;g.elapsed=599.9;g.miniSpawned=true;tick(g,.1);assert.equal(g.bossSpawnCount,8);g.time=719.9;step(g,.2);assert.equal(g.time,720);assert.equal(snapshot(g).time,720);assert.equal(g.status,'defeat');assert.equal(g.enemies.filter(e=>e.kind==='boss').length,1);
 const hard=createGame({difficulty:'hard',players:[{id:'p'}]}),night=createGame({difficulty:'nightmare',players:[{id:'p'}]});for(const a of [hard,night]){a.players[0].x=1155;a.players[0].y=800;a.fieldBossCount=100;a.bossSpawnCount=7;a.time=600;a.miniSpawned=true;tick(a,.01);}assert.ok(night.enemies[0].maxHp>hard.enemies[0].maxHp);assert.ok(catalog.difficulties.some(d=>d.id==='nightmare'));
});

test('E revives every dead owned pet immediately, buffs them, and respects ownership and cooldown',()=>{
 const g=createGame({players:[{id:'p',character:'gale'},{id:'ally',character:'gale'}]}),p=g.players[0],ally=g.players[1];g.spawnBudget=-9999;
 p.petLevels={dragon:1,dog:3,spirit:1};ally.petLevels={dragon:1,dog:0,spirit:0};syncPets(g,p);syncPets(g,ally);
 for(const pet of g.pets)hurtPet(g,pet,99999);
 assert.equal(activateAbility(g,'p','secondary'),true);
 const own=g.pets.filter(a=>a.ownerId==='p');assert.equal(own.length,5);assert.ok(own.every(a=>a.reviveLeft===0&&a.hp===a.maxHp&&a.boosted));
 assert.equal(g.pets.find(a=>a.ownerId==='ally').reviveLeft,30);
 assert.equal(activateAbility(g,'p','secondary'),false);assert.equal(p.abilityCooldowns.secondary,5);
});

test('wind-shadow requires a living shade teammate mark, grants haste, and has independent cooldown',()=>{
 const g=createGame({players:[{id:'p',character:'gale'},{id:'s',character:'shade'}]}),p=g.players[0];g.spawnBudget=-9999;g.players.forEach(a=>a.skills=[]);p.petLevels.spirit=1;syncPets(g,p);
 const e=enemy(g,'tank',{attackCd:999,x:p.x+80,damage:0});e.shadowOwner='s';e.shadowUntil=20;
 step(g,.5);assert.ok(p.petHasteUntil>g.elapsed);assert.equal(e.shadowUntil,0);assert.match(snapshot(g).teamCue,/风影追猎/);
 const haste=p.petHasteUntil;e.shadowUntil=20;step(g,1.1);assert.equal(p.petHasteUntil,haste);assert.equal(e.shadowUntil,20);
 g.players[1].dead=true;g.players[1].x=50;g.players[1].y=50;step(g,5);assert.equal(p.petHasteUntil,haste);
});
test('wind-bloom heals and shields near an allied garden once per cooldown, not from own garden',()=>{
 const g=createGame({players:[{id:'p',character:'gale'},{id:'b',character:'bloom'}]}),p=g.players[0],b=g.players[1];g.spawnBudget=-9999;g.players.forEach(a=>{a.skills=[];a.regen=0;a.hp=40;});p.petLevels.dog=1;syncPets(g,p);g.pets[0].hp=20;
 g.zones.push({id:'garden',kind:'garden',ownerId:'p',x:p.x,y:p.y,radius:175,ttl:5,pulse:999,healing:5});tick(g,.05);assert.equal(p.shield,0);
 g.zones[0].ownerId='b';tick(g,.05);assert.equal(p.hp,52);assert.equal(b.hp,52);assert.equal(p.shield,18);assert.equal(g.pets[0].hp,38);assert.match(snapshot(g).teamCue,/花风共生/);
 step(g,1);assert.equal(p.hp,52);assert.equal(g.pets[0].hp,38);
});

test('gale starts with homing bats, retargets after a kill, and ordinary heroes cannot roll the exclusive skill',()=>{
 const g=createGame({players:[{id:'p',character:'gale'}],seed:8}),p=g.players[0];g.spawnBudget=-9999;const e=enemy(g,'tank',{x:p.x+230,speed:0,damage:0,attackCd:999});p.skills[0].cooldown=0;
 assert.equal(p.skills[0].id,'bat');tick(g,.01);const bat=g.projectiles.find(b=>b.kind==='bat');assert.ok(bat&&bat.homing);assert.equal(bat.targetId,e.id);assert.ok(Math.abs(bat.damage-28.8)<1e-8);
 const other=enemy(g,'tank',{x:p.x+280,y:p.y+20,speed:0,damage:0,attackCd:999});e.hp=0;step(g,.8);assert.ok(other.hp<other.maxHp);
 const normal=scene('shade');for(let i=0;i<10;i++){normal.pickups.push({id:'xp'+i,x:normal.players[0].x,y:normal.players[0].y,kind:'xp',value:normal.players[0].nextXp,age:0});tick(normal,.01);assert.ok(!normal.players[0].choices.some(c=>c.skillId==='bat'));choose(normal,'p',normal.players[0].choices[0].id);}
});
