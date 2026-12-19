import test from 'node:test';
import assert from 'node:assert/strict';
import {createGame as createWorld,tick,choose,activateAbility,setInput,snapshot,catalog} from '../game.js';
function createGame(options){const g=createWorld(options);g.players.forEach((p,i)=>{p.x=1155+i*90;p.y=800;});return g;}

function scene(character='shade',equipment=[],coOp=false){
  const g=createGame({seed:304,players:[{id:'p',character,equipment},...(coOp?[{id:'ally',character:character==='shade'?'bloom':'shade'}]:[])]});
  g.spawnBudget=-10000;for(const site of catalog.explorationSites)g.monumentCooldowns[site.id]=9999;for(const p of g.players){p.skills=[];p.regen=0;}return g;
}
function foe(g,x=100,y=0,extra={}){
  const p=g.players[0],e={id:`foe${g.enemies.length}`,kind:'tank',season:'spring',x:p.x+x,y:p.y+y,hp:10000,maxHp:10000,radius:20,speed:0,damage:10,xp:0,attackCd:999,angle:Math.PI,frozen:0,slow:0,vulnerable:0,orbitHits:{},...extra};
  g.enemies.push(e);return e;
}
function step(g,seconds){for(let t=0;t<seconds-1e-8;t+=.05)tick(g,Math.min(.05,seconds-t));}
function gainLevel(g){
  const p=g.players[0];assert.equal(p.choices.length,0);
  g.pickups.push({id:`xp${p.level}`,x:p.x,y:p.y,kind:'xp',value:p.nextXp,age:0});tick(g,.01);
  for(const ally of g.players.slice(1))assert.equal(choose(g,ally.id,ally.choices[0].id),true);
  assert.equal(p.choices.length,3);
}
function takePath(g,pathId,level=3){
  const p=g.players[0];
  while(p.pathLevel<level){
    gainLevel(g);
    const pick=p.choices.find(c=>c.pathId===pathId)||p.choices.find(c=>c.kind!=='characterPath');
    assert.ok(pick);assert.equal(choose(g,p.id,pick.id),true);p.skills=[];
  }
}

test('each character has three independent active skills and two three-rank paths',()=>{
  for(const c of catalog.characters){
    assert.deepEqual(c.abilities.map(a=>a.slot),['primary','secondary','utility']);
    assert.equal(c.paths.length,2);assert.ok(c.paths.every(p=>p.levels.length===3));
    const g=scene(c.id),p=g.players[0];
    for(const slot of (c.id==='gale'?['utility','primary','secondary']:['primary','secondary','utility']))assert.equal(activateAbility(g,p.id,slot),true);
    const state=snapshot(g).players[0];assert.ok(Object.values(state.abilityCooldowns).every(cd=>cd>0));
    assert.equal(state.abilityCd,state.abilityCooldowns.primary);p.abilityCd=0;assert.equal(p.abilityCooldowns.primary,0);
    assert.equal(state.characterPath,null);assert.equal(state.pathLevel,0);
  }
});

test('four-character active-skill copy matches implementation and shade is presented as an archer',()=>{
  const shade=catalog.characters.find(c=>c.id==='shade');
  const shadeAuto=catalog.skills.find(s=>s.id==='shadowOrb');
  assert.match(shade.role,/弓箭/);assert.match(shade.description,/弓/);
  assert.equal(shadeAuto.name,'穿影箭');assert.equal(shadeAuto.icon,'🏹');
  assert.match(shadeAuto.description,/箭/);assert.doesNotMatch(shadeAuto.description,/影弹/);
  assert.ok(shadeAuto.branches.every(branch=>/箭/.test(branch.description)));

  const bloom=catalog.characters.find(c=>c.id==='bloom');
  assert.match(bloom.abilities.find(a=>a.slot==='primary').description,/普通怪减速并短暂打断/);
  assert.doesNotMatch(bloom.abilities.find(a=>a.slot==='primary').description,/缠住/);

  const gale=catalog.characters.find(c=>c.id==='gale');
  assert.equal(gale.abilities.find(a=>a.slot==='primary').name,'归队');
  assert.match(gale.abilities.find(a=>a.slot==='primary').description,/召回.*宠物/);
  assert.match(gale.abilities.find(a=>a.slot==='utility').description,/1 只新的永久风灵/);

  const blade=catalog.characters.find(c=>c.id==='blade');
  assert.match(blade.abilities.find(a=>a.slot==='utility').description,/42 点护盾.*3 秒.*10 点生命/);
});

test('all slots reject spam, invalid identifiers, death and pending choices without effects',()=>{
  for(const character of ['shade','bloom'])for(const slot of ['primary','secondary','utility']){
    const g=scene(character,[],true),p=g.players[0];
    for(const bad of ['',null,'__proto__','constructor','fourth',7,{}])assert.equal(activateAbility(g,p.id,bad),false);
    assert.equal(activateAbility(g,'intruder',slot),false);
    g.players[1].choices=[{id:'pending'}];assert.equal(activateAbility(g,p.id,slot),false);g.players[1].choices=[];
    g.paused=true;assert.equal(activateAbility(g,p.id,slot),false);g.paused=false;
    p.dead=true;assert.equal(activateAbility(g,p.id,slot),false);p.dead=false;
    assert.ok(Object.values(p.abilityCooldowns).every(cd=>cd===0));
    assert.equal(activateAbility(g,p.id,slot),true);const cd=p.abilityCooldowns[slot],entities=g.effects.length+g.zones.length+g.projectiles.length;
    assert.equal(activateAbility(g,p.id,slot),false);assert.equal(g.effects.length+g.zones.length+g.projectiles.length,entities);
    g.players[1].choices=[{id:'pending'}];step(g,1);assert.equal(p.abilityCooldowns[slot],cd);
    g.players[1].choices=[];step(g,cd+.1);assert.equal(p.abilityCooldowns[slot],0);assert.equal(activateAbility(g,p.id,slot),true);
  }
});

test('shade darts hit and mark targets, shield absorbs damage and actually counterattacks',()=>{
  const g=scene(),p=g.players[0],e=foe(g,100);
  activateAbility(g,p.id,'secondary');assert.equal(g.projectiles.length,3);step(g,.25);
  assert.ok(e.hp<e.maxHp);assert.equal(e.shadowOwner,p.id);
  g.projectiles=[];e.x=p.x;e.frozen=0;const hp=p.hp,enemyHp=e.hp;
  activateAbility(g,p.id,'utility');tick(g,.01);
  assert.equal(p.hp,hp);assert.equal(p.shield,18);assert.ok(e.hp<enemyHp);assert.ok(e.frozen>0);
  e.x=p.x+500;step(g,3.1);assert.equal(p.shield,0);
});

test('bloom seed explodes against a group and heals neither enemies nor baseline allies',()=>{
  const g=scene('bloom',[],true),p=g.players[0],a=foe(g,150),b=foe(g,155,60),far=foe(g,480);
  p.hp=50;g.players[1].hp=50;activateAbility(g,p.id,'secondary');step(g,.6);
  assert.ok(a.hp<a.maxHp&&b.hp<b.maxHp);assert.equal(far.hp,far.maxHp);assert.ok(a.slow>0&&b.slow>0);
  assert.equal(p.hp,50);assert.equal(g.players[1].hp,50);assert.ok(g.effects.some(e=>e.kind==='seedBurst'));
});

test('bloom shield protects a nearby partner, absorbs only its capacity and expires',()=>{
  const g=scene('bloom',[],true),p=g.players[0],ally=g.players[1];
  activateAbility(g,p.id,'utility');assert.equal(p.shield,30);assert.equal(ally.shield,30);
  const e=foe(g,ally.x-p.x,0,{damage:50/1.8}),hp=ally.hp;tick(g,.01);assert.equal(ally.hp,hp-20);assert.equal(ally.shield,0);
  e.x+=700;step(g,4.1);assert.equal(p.shield,0);
  p.abilityCooldowns.utility=0;ally.x=p.x+400;activateAbility(g,p.id,'utility');assert.equal(ally.shield,0);
});

test('all four paths are chosen from real three-way upgrades and reinforce twice without switching',()=>{
  for(const character of catalog.characters)for(const path of character.paths){
    const g=scene(character.id),p=g.players[0];
    gainLevel(g);assert.equal(p.level,2);assert.ok(p.choices.every(c=>c.kind!=='characterPath'));choose(g,p.id,p.choices[0].id);p.skills=[];
    gainLevel(g);assert.equal(p.level,3);assert.equal(p.choices.filter(c=>c.kind==='characterPath').length,2);
    const other=character.paths.find(c=>c.id!==path.id);
    assert.equal(choose(g,p.id,`path:${path.id}:3`),false);assert.equal(choose(g,p.id,`path:${path.id}:1`),true);
    assert.equal(p.characterPath,path.id);assert.equal(p.pathLevel,1);assert.equal(choose(g,p.id,`path:${other.id}:1`),false);
    takePath(g,path.id,3);assert.equal(p.level,8);assert.equal(p.pathLevel,3);
    gainLevel(g);assert.ok(p.choices.every(c=>c.kind!=='characterPath'));
    const state=snapshot(g).players[0];assert.equal(state.characterPath,path.id);assert.equal(state.pathLevel,3);
  }
});

test('deferring at level three offers both character paths again at level six',()=>{
  const g=scene(),p=g.players[0];
  while(p.level<6){gainLevel(g);if(p.level===6)break;choose(g,p.id,p.choices.find(c=>c.kind!=='characterPath').id);p.skills=[];}
  assert.equal(p.characterPath,null);assert.equal(p.choices.filter(c=>c.kind==='characterPath').length,2);
});

test('shade hunt increases burst and dart count while watch extends lures, shields and interrupts',()=>{
  const outputs={};
  for(const path of ['hunt','watch']){
    const g=scene(),p=g.players[0];takePath(g,path);const e=foe(g,100);
    activateAbility(g,p.id);step(g,.25);const damage=e.maxHp-e.hp,lure=g.decoys[0].ttl;
    activateAbility(g,p.id,'secondary');const darts=g.projectiles.length;step(g,.25);
    activateAbility(g,p.id,'utility');outputs[path]={damage,lure,darts,shield:p.shield,shieldTime:p.shieldTime,frozen:e.frozen};
  }
  assert.ok(outputs.hunt.damage>outputs.watch.damage,JSON.stringify(outputs));assert.equal(outputs.hunt.darts,7);assert.equal(outputs.watch.darts,3);
  assert.ok(outputs.watch.lure>outputs.hunt.lure);assert.equal(outputs.watch.shield,90);assert.equal(outputs.watch.shieldTime,6);
  assert.ok(outputs.watch.frozen>0);assert.equal(outputs.hunt.frozen,0);
});

test('bloom thorns adds damaging ground; verdant trades it for stronger healing and party shields',()=>{
  const outputs={};
  for(const path of ['thorns','verdant']){
    const g=scene('bloom',[],true),p=g.players[0];takePath(g,path);const e=foe(g,100,0,{damage:0});p.hp=30;g.players[1].hp=30;
    activateAbility(g,p.id);const garden=g.zones[0];tick(g,.01);const gardenDamage=e.maxHp-e.hp,gardenHeal=p.hp-30;
    g.zones=[];const before=p.hp;activateAbility(g,p.id,'secondary');step(g,.35);
    const healing=p.hp-before,ground=g.zones.some(z=>z.kind==='thorns');activateAbility(g,p.id,'utility');
    outputs[path]={gardenDamage,gardenHeal,radius:garden.radius,ttl:garden.maxTtl,healing,ground,shield:g.players[1].shield};
  }
  assert.ok(outputs.thorns.gardenDamage>0);assert.equal(outputs.verdant.gardenDamage,0);assert.equal(outputs.thorns.ground,true);
  assert.ok(outputs.verdant.gardenHeal>outputs.thorns.gardenHeal);assert.ok(outputs.verdant.radius>outputs.thorns.radius);assert.equal(outputs.verdant.ttl,8);
  assert.equal(outputs.verdant.healing,30);assert.equal(outputs.thorns.healing,0);assert.equal(outputs.verdant.shield,72);assert.equal(outputs.thorns.shield,30);
});

test('nine equipment choices have three alternatives per slot and sanitize conflicting input',()=>{
  assert.equal(catalog.equipment.length,9);
  for(const slot of ['weapon','armor','charm'])assert.equal(catalog.equipment.filter(e=>e.slot===slot).length,3);
  assert.deepEqual(scene('shade',['prism','prism','emberCore','thornVest','fake','hourglass']).players[0].equipment,['prism','thornVest','hourglass']);
});

test('ember crystal boosts active damage, hourglass shortens every active cooldown, thorn armor retaliates',()=>{
  const outcomes=[];
  for(const gear of [[],['emberCore','thornVest','hourglass']]){
    const g=scene('shade',gear),p=g.players[0],e=foe(g,100);activateAbility(g,p.id);step(g,.25);const damage=e.maxHp-e.hp;
    for(const slot of ['secondary','utility'])activateAbility(g,p.id,slot);
    outcomes.push({damage,cd:{...p.abilityCooldowns},maxHp:p.maxHp});
    if(gear.length){p.invulnerable=0;p.shield=0;e.x=p.x;const before=e.hp;tick(g,.01);assert.ok(e.hp<=before-18*.65+1e-7);}
  }
  assert.ok(Math.abs(outcomes[1].damage/outcomes[0].damage-1.25)<1e-8);assert.equal(outcomes[1].maxHp-outcomes[0].maxHp,24);
  for(const slot of ['primary','secondary','utility']){
    const elapsed=slot==='primary'?.25:0;
    assert.ok(Math.abs((outcomes[1].cd[slot]+elapsed)/(outcomes[0].cd[slot]+elapsed)-.85)<1e-9);
  }
});

test('frost seal slows, boots leave a slowing zone, pendant gathers all pickup categories farther away',()=>{
  const g=scene('shade',['frostSeal','windBoots']),p=g.players[0],e=foe(g,100);activateAbility(g,p.id,'secondary');step(g,.2);assert.ok(e.slow>0);
  setInput(g,p.id,{x:1,y:0,dash:true});tick(g,.01);assert.ok(g.zones.some(z=>z.kind==='frost'));g.projectiles=[];e.x=g.zones[0].x;e.y=g.zones[0].y;e.slow=0;step(g,.6);assert.ok(e.slow>0);
  for(const kind of ['xp','heal','coin'])for(const pendant of [false,true]){
    const run=scene('shade',pendant?['gatherPendant']:[]),hero=run.players[0],x=hero.x+(kind==='coin'?320:230);
    run.pickups.push({id:'pick',kind,x,y:hero.y,value:1,age:0});tick(run,.05);assert.equal(run.pickups[0].x<x,pendant,kind);
  }
});

test('kin branch heals a living nearby partner and shares its six-second trigger across active skills',()=>{
  const g=scene('shade',['kinBranch'],true),p=g.players[0],ally=g.players[1];ally.hp=50;
  activateAbility(g,p.id,'secondary');assert.equal(ally.hp,62);activateAbility(g,p.id,'utility');assert.equal(ally.hp,62);
  step(g,6.1);activateAbility(g,p.id,'primary');assert.equal(ally.hp,74);
});
