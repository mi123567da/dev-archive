import test from 'node:test';
import assert from 'node:assert/strict';
import {createGame,tick,spawnEnemy,catalog,snapshot,activateAbility} from '../game.js';
import {CAMP,WORLD,REGIONS,seasonWeights,regionAt,mixColor} from '../public/world.js';
import {campAction,merchantItems,affinity,enemyGrowth,refreshEnemyGrowth,upgradeStar,runeReward,awardGold} from '../campaign.js';
import {syncPets,hurtPet} from '../pets.js';
function game(){const g=createGame({players:[{id:'p',character:'gale'},{id:'q',character:'bloom'}],seed:301});g.spawnBudget=-10000;return g;}
function clearChoices(g){for(const p of g.players)p.choices=[];}
function kit(g,id,season){const p=g.players.find(p=>p.id===id);p.gold=5000;for(const item of merchantItems.filter(i=>i.season===season))assert.equal(campAction(g,id,{action:'buy',itemId:item.id}),null);}
test('four original map areas form one continuous world and preserve all encounter species',()=>{
 assert.equal(catalog.stages.length,1);assert.deepEqual(WORLD,{width:4800,height:3200});assert.equal(catalog.encounters.length,16);
 for(const r of REGIONS){assert.equal(regionAt(r.x,r.y).id,r.id);assert.equal(seasonWeights(r.x,r.y)[r.index],1);}
 assert.deepEqual(seasonWeights(CAMP.x,CAMP.y),[.25,.25,.25,.25]);
 for(let x=0;x<=4800;x+=101)for(let y=0;y<=3200;y+=113){const w=seasonWeights(x,y);assert.ok(w.every(a=>a>=0&&a<=1));assert.ok(Math.abs(w.reduce((a,b)=>a+b,0)-1)<1e-10);}
 const colors=REGIONS.map(r=>r.color);assert.equal(mixColor(2400-.001,1600,colors),mixColor(2400+.001,1600,colors));
 const g=game();for(const r of REGIONS){const ids=new Set();for(let i=0;i<4;i++)ids.add(spawnEnemy(g,'special',{region:r}).featuredId);assert.equal(ids.size,4);assert.deepEqual([...ids].sort(),catalog.encounters.slice(r.index*4,r.index*4+4).map(e=>e.featured.id).sort());}
});
test('75-second boundaries queue eight bosses without exceeding the simultaneous cap',()=>{
 const g=game();g.players.forEach((p,i)=>Object.assign(p,{x:700+i*80,y:500}));g.fieldBossCount=100;g.time=600;
 tick(g,.01);assert.equal(g.bossSpawnCount,2);
 while(g.bossSpawnCount<8){
  const defeated=g.bossSpawnCount;for(const e of g.enemies.filter(e=>e.scheduledBoss&&e.hp>0))e.hp=0;tick(g,.01);clearChoices(g);tick(g,.01);
  assert.equal(g.bossKills,defeated);assert.equal(g.bossSpawnCount,Math.min(8,defeated+2));assert.ok(g.enemies.filter(e=>e.kind==='mini'||e.kind==='boss').length<=2);assert.equal(g.bossLog.at(-1).season,REGIONS[(g.bossSpawnCount-1)%4].id);
 }
 assert.equal(g.status,'playing');clearChoices(g);for(const e of g.enemies.filter(e=>e.scheduledBoss&&e.hp>0))e.hp=0;tick(g,.01);
 assert.equal(g.status,'victory');assert.equal(g.bossKills,8);assert.ok(g.bossLog.every(e=>e.defeated));
});
test('camp validates funds, identity, range, slots and upgrade bounds without charging rejected actions',()=>{
 const g=game(),p=g.players[0];assert.equal(campAction(g,'missing',{action:'buy',itemId:'weapon-spring'}),'请先回到地图中央营地');
 p.gold=1000;const gold=p.gold;assert.equal(campAction(g,'p',{action:'buy',itemId:'weapon-spring'}),null);assert.equal(p.gold,gold-105);assert.equal(p.runGear.weapon.season,'spring');
 const paid=p.gold;assert.ok(campAction(g,'p',{action:'buy',itemId:'weapon-winter'}));assert.equal(p.gold,paid);
 assert.equal(campAction(g,'p',{action:'forge',slot:'weapon',season:'winter'}),null);assert.equal(p.gold,paid-8);
 assert.equal(campAction(g,'p',{action:'upgrade',slot:'weapon'}),null);assert.equal(campAction(g,'p',{action:'upgrade',slot:'weapon'}),null);assert.equal(campAction(g,'p',{action:'upgrade',slot:'weapon'}),null);const final=p.gold;assert.ok(campAction(g,'p',{action:'upgrade',slot:'weapon'}));assert.equal(p.gold,final);assert.equal(p.runGear.weapon.level,4);
 p.x=100;p.y=100;assert.ok(campAction(g,'p',{action:'forge',slot:'weapon',season:'spring'}));assert.equal(p.gold,final);
 p.x=CAMP.x;p.y=CAMP.y;p.gold=0;assert.ok(campAction(g,'p',{action:'buy',itemId:'head-spring'}));assert.equal(p.gold,0);assert.equal(p.runGear.head,undefined);
});
test('six slots and elemental forging alter real attack and incoming damage by the enemy element',()=>{
 const g=game(),p=g.players[0];kit(g,'p','spring');assert.equal(Object.keys(p.runGear).length,6);assert.equal(p.maxHp,210);assert.ok(Math.abs(affinity(p,'spring').attack-2.33)<1e-8);assert.equal(affinity(p,'summer').attack,.65);assert.equal(affinity(p,'spring').mitigation,.48);
 function hit(season){const g=game(),p=g.players[0];kit(g,'p','spring');p.x=1200;p.y=900;p.skills=[];p.regen=0;g.players[1].x=1250;g.players[1].y=950;g.players[1].skills=[];
  const e=spawnEnemy(g,'tank',{region:REGIONS.find(r=>r.id===season)});e.x=p.x;e.y=p.y;e.speed=0;e.attackCd=999;e.hp=e.maxHp=10000;const hp=p.hp;tick(g,.01);return hp-p.hp;}
 assert.ok(Math.abs(hit('summer')/hit('spring')-1/.52)<1e-8);
 function attack(season){const g=game(),p=g.players[0];kit(g,'p','spring');p.x=1200;p.y=900;p.skills=[];p.petLevels.dog=1;syncPets(g,p);const e=spawnEnemy(g,'tank',{region:REGIONS.find(r=>r.id===season)});e.x=1250;e.y=900;e.speed=0;e.attackCd=999;e.hp=e.maxHp=10000;activateAbility(g,'p','primary');return 10000-e.hp;}
 assert.ok(Math.abs(attack('spring')/attack('summer')-2.33/.65)<1e-6);
});
test('camp ward blocks damage in both directions and pets survive sanctuary; outside revive still works',()=>{
 const g=game(),p=g.players[0];p.skills=[];p.petLevels.spirit=1;syncPets(g,p);const pet=g.pets[0],e=spawnEnemy(g,'tank',{region:REGIONS[0]});e.x=p.x+30;e.y=p.y;e.speed=0;e.attackCd=999;e.hp=e.maxHp=1000;
 const hp=p.hp;activateAbility(g,'p','primary');assert.equal(e.hp,1000);hurtPet(g,pet,9999);assert.ok(pet.hp>0);tick(g,.01);assert.equal(p.hp,hp);assert.ok(Math.hypot(e.x-CAMP.x,e.y-CAMP.y)>=CAMP.wardRadius+e.radius-1e-9);
 p.x=700;p.y=400;pet.x=740;pet.y=400;hurtPet(g,pet,99999);assert.equal(pet.reviveLeft,30);p.abilityCooldowns.secondary=0;activateAbility(g,'p','secondary');assert.ok(pet.hp>0);assert.equal(pet.reviveLeft,0);
});
test('monsters chase across seasonal seams and pets can reach the enlarged lower right map',()=>{
 const g=game(),p=g.players[0];p.x=4200;p.y=2600;g.players[1].x=p.x+50;g.players[1].y=p.y;p.skills=[];g.players[1].skills=[];p.petLevels.dog=1;syncPets(g,p);const pet=g.pets[0];tick(g,.01);assert.ok(pet.x>4000&&pet.y>2400);
 const e=spawnEnemy(g,'grunt',{region:REGIONS[0]});e.x=3900;e.y=2400;e.attackCd=999;const distance=Math.hypot(e.x-p.x,e.y-p.y);tick(g,.1);assert.ok(Math.hypot(e.x-p.x,e.y-p.y)<distance);assert.equal(e.season,'spring');
});
test('dense waves preserve bosses at the entity limit and cannot grow without bound',()=>{
 const g=game();g.difficulty='nightmare';g.players.forEach((p,i)=>Object.assign(p,{x:700+i*80,y:500,hp:1e9,maxHp:1e9,skills:[]}));g.fieldBossCount=100;g.spawnBudget=0;g.time=300;for(let i=0;i<700;i++){tick(g,.1);clearChoices(g);}assert.ok(g.enemies.length>=200);assert.ok(g.enemies.length<=240);const before=g.enemies.find(e=>e.scheduledBoss).id;
 g.time=700;tick(g,.1);assert.equal(g.bossSpawnCount,3);assert.ok(g.enemies.some(e=>e.id===before));assert.ok(g.enemies.filter(e=>e.scheduledBoss).length<=3);assert.ok(g.enemies.length<=240);
});
test('runes upgrade each hero independently to five stars, cannot overspend, and gear resets each run',()=>{
 const p={runes:625,stars:{}};for(let i=0;i<5;i++)assert.equal(upgradeStar(p,'gale'),null);assert.equal(p.stars.gale,5);assert.equal(p.runes,0);assert.ok(upgradeStar(p,'gale'));assert.ok(upgradeStar(p,'shade'));assert.equal(p.stars.shade,undefined);assert.ok(upgradeStar(p,'cheat'));
 const g=createGame({players:[{id:'p',character:'gale',stars:5}]});assert.equal(g.players[0].maxHp,220);assert.equal(g.players[0].power,1.4);assert.equal(g.players[0].gold,420);assert.deepEqual(g.players[0].runGear,{});
 g.kills=300;g.bossKills=8;assert.equal(runeReward(g,true),170);assert.equal(runeReward(g,false,true),65);awardGold(g,30);assert.equal(g.players[0].gold,450);assert.equal(snapshot(g).players[0].stars,5);
});

test('all three paid upgrades raise live enemy and boss stats without healing their health fraction',()=>{
 const g=game();kit(g,'p','spring');const p=g.players[0],foe=spawnEnemy(g,'tank',{region:REGIONS[0]}),boss=spawnEnemy(g,'boss',{region:REGIONS[0]});
 foe.hp=foe.maxHp*.4;boss.hp=boss.maxHp*.25;const oldHp=foe.maxHp,oldDamage=foe.damage,bossHp=boss.maxHp;
 for(const item of Object.values(p.runGear))for(let n=0;n<3;n++)assert.equal(campAction(g,p.id,{action:'upgrade',slot:item.slot}),null);g.players.forEach((player,i)=>{player.x=700+i*100;player.y=500;});
 tick(g,.01);assert.ok(foe.maxHp>oldHp*1.2);assert.ok(foe.damage>oldDamage*1.08);assert.ok(boss.maxHp>bossHp*1.2);assert.ok(Math.abs(foe.hp/foe.maxHp-.4)<1e-9);assert.ok(Math.abs(boss.hp/boss.maxHp-.25)<1e-9);
 const previous=foe.maxHp;g.time=720;refreshEnemyGrowth(g,foe);assert.ok(foe.maxHp>previous);assert.equal(enemyGrowth(g,'tank').minute,12);const capped=foe.maxHp;g.time=1800;refreshEnemyGrowth(g,foe);assert.equal(foe.maxHp,capped);
  const key=enemyGrowth(g,'tank').key;g.players.forEach(player=>{player.x=CAMP.x;player.y=CAMP.y;});assert.equal(campAction(g,p.id,{action:'forge',slot:'weapon',season:'winter'}),null);assert.equal(enemyGrowth(g,'tank').key,key);
});

test('six differently priced passives affect casting, defense, attack, movement, healing and crit through three upgrades',()=>{
 assert.equal(new Set(catalog.slots.map(s=>s.price)).size,6);
 for(const slot of catalog.slots){
  const g=game(),p=g.players[0];p.gold=5000;const before={maxHp:p.maxHp,power:p.power,speed:p.speed,regen:p.regen};
  assert.equal(campAction(g,'p',{action:'buy',itemId:slot.id+'-spring'}),null);
  for(let i=0;i<3;i++)assert.equal(campAction(g,'p',{action:'upgrade',slot:slot.id}),null);
  const expected=slot[slot.passiveStat]*1.9;
  assert.ok(Math.abs(p[slot.passiveStat]-(before[slot.passiveStat]||0)-expected)<1e-8,slot.id);
  const stateBefore=JSON.stringify({power:p.power,speed:p.speed,regen:p.regen,castSpeed:p.castSpeed,armor:p.armor,crit:p.crit,maxHp:p.maxHp});
  assert.equal(campAction(g,'p',{action:'forge',slot:slot.id,season:'winter'}),null);
  assert.equal(JSON.stringify({power:p.power,speed:p.speed,regen:p.regen,castSpeed:p.castSpeed,armor:p.armor,crit:p.crit,maxHp:p.maxHp}),stateBefore,'reforging preserves upgraded passives');
  g.players.forEach((player,i)=>{player.x=700+i*100;player.y=500;});
  if(slot.id==='head'){assert.equal(activateAbility(g,'p','primary'),true);const base=catalog.characters.find(c=>c.id===p.character).abilities.find(a=>a.slot==='primary').cooldown;assert.ok(Math.abs(p.abilityCooldowns.primary-base/(2*1.152))<1e-8);p.skills=[{id:'star',level:1,cooldown:1}];tick(g,.1);assert.ok(Math.abs(p.skills[0].cooldown-(1-.1152))<1e-8);}
  if(slot.id==='charm'){p.hp=50;tick(g,.1);assert.ok(Math.abs(p.hp-(50+(.65+1.33)*.1))<1e-8);}
 }
 function damage(armor){const g=game(),p=g.players[0];p.skills=[];g.players[1].skills=[];p.regen=0;p.x=1200;p.y=900;g.players[1].x=1300;g.players[1].y=900;p.armor=armor;const e=spawnEnemy(g,'tank',{region:REGIONS[0]});e.x=p.x;e.y=p.y;e.speed=0;e.attackCd=999;const hp=p.hp;tick(g,.01);return hp-p.hp;}
 assert.ok(Math.abs(damage(.228)/damage(0)-.772)<1e-8);
 function attack(crit){const g=game(),p=g.players[0];p.x=1200;p.y=900;g.players[1].x=1300;g.players[1].y=900;p.crit=crit;const e=spawnEnemy(g,'tank',{region:REGIONS[0]});e.x=p.x+50;e.y=p.y;e.hp=e.maxHp=10000;activateAbility(g,'p','primary');return 10000-e.hp;}
 assert.ok(Math.abs(attack(1)/attack(0)-1.6)<1e-8);
});
