import test from 'node:test';
import assert from 'node:assert/strict';
import {createGame,tick,catalog,rerollChoices,choose,snapshot} from '../game.js';
import {CAMP} from '../public/world.js';
import {campAction,permanentAction,bankRunGold,PERMANENT_RULES} from '../campaign.js';

test('permanent shop validates prices, owns one starter item per slot and switches its season freely',()=>{
 const profile={coins:699,permanentGear:{},recoveryTraining:0};
 assert.match(permanentAction(profile,{action:'buyGear',slot:'legs',season:'spring'}),/700/);
 profile.coins=700;assert.equal(permanentAction(profile,{action:'buyGear',slot:'legs',season:'spring'}),null);
 assert.equal(profile.coins,0);assert.equal(profile.permanentGear.legs,'spring');
 assert.match(permanentAction(profile,{action:'buyGear',slot:'legs',season:'summer'}),/永久解锁/);
 assert.equal(permanentAction(profile,{action:'setSeason',slot:'legs',season:'winter'}),null);
 assert.equal(profile.permanentGear.legs,'winter');
 assert.match(permanentAction(profile,{action:'setSeason',slot:'weapon',season:'winter'}),/尚未解锁/);
 assert.equal(PERMANENT_RULES.gearMultiplier,10);
});

test('recovery training uses the three configured prices and cannot exceed level three',()=>{
 const profile={coins:1850,recoveryTraining:0};
 for(const cost of PERMANENT_RULES.recoveryCosts){const before=profile.coins;assert.equal(permanentAction(profile,{action:'recoveryUpgrade'}),null);assert.equal(profile.coins,before-cost);}
 assert.equal(profile.recoveryTraining,3);assert.match(permanentAction(profile,{action:'recoveryUpgrade'}),/满级/);
});

test('permanent starter gear and recovery training apply at the beginning of every run',()=>{
 const g=createGame({players:[{id:'p',permanentGear:{legs:'winter',charm:'spring'},recoveryTraining:2}]});
 const p=g.players[0];
 assert.equal(p.runGear.legs.season,'winter');assert.equal(p.runGear.legs.level,1);
 assert.equal(p.runGear.charm.season,'spring');
 assert.ok(p.power>1);assert.ok(p.regen>.65);
});

test('three recovery levels add exactly 1.05 health per second without removing combat pressure',()=>{
 const base=createGame({players:[{id:'base'}]}),trained=createGame({players:[{id:'trained',recoveryTraining:3}]});
 for(const g of [base,trained]){g.spawnBudget=-1e6;g.players[0].x=CAMP.x+700;g.players[0].y=CAMP.y;g.players[0].skills=[];g.players[0].hp=50;}
 for(let i=0;i<100;i++){tick(base,.1);tick(trained,.1);}
 const extra=trained.players[0].hp-base.players[0].hp;assert.ok(Math.abs(extra-10.5)<.01);assert.ok(Math.abs(trained.players[0].regen-1.7)<1e-9);
});

test('starter gold is spent first and only unspent battle earnings enter the permanent wallet',()=>{
 const g=createGame({players:[{id:'p'}]}),p=g.players[0],profile={coins:10};
 p.earnedGold=100;p.gold+=100;
 assert.equal(campAction(g,p.id,{action:'buy',itemId:'weapon-spring'}),null);
 assert.equal(p.starterGold,315);assert.equal(p.earnedGold,100);
 assert.equal(bankRunGold(profile,p),100);assert.equal(profile.coins,110);assert.equal(bankRunGold(profile,p),0);
});

test('spending uses earned gold only after starter gold and abandoning banks half once',()=>{
 const g=createGame({players:[{id:'p'}]}),p=g.players[0],profile={coins:0};
 p.starterGold=20;p.earnedGold=100;p.gold=120;
 assert.equal(campAction(g,p.id,{action:'buy',itemId:'head-spring'}),null);
 assert.equal(p.starterGold,0);assert.equal(p.earnedGold,70);assert.equal(bankRunGold(profile,p,PERMANENT_RULES.abandonBankRate),35);assert.equal(bankRunGold(profile,p),0);
});

test('monuments summon a shared-cooldown boss after two seconds and only its defeat drops the large reward',()=>{
 const g=createGame({players:[{id:'a'},{id:'b'}],difficulty:'normal'}),[a,b]=g.players,site=catalog.explorationSites[0];g.spawnBudget=-1e6;b.x=2400;b.y=800;a.x=site.x;a.y=site.y;
 for(let i=0;i<19;i++)tick(g,.1);assert.equal(g.enemies.some(e=>e.monumentSiteId===site.id),false);assert.equal(a.earnedGold,0);
 for(let i=0;i<2;i++)tick(g,.1);const boss=g.enemies.find(e=>e.monumentSiteId===site.id);assert.ok(boss);assert.ok(g.monumentCooldowns[site.id]>74&&g.monumentCooldowns[site.id]<=75);assert.equal(a.earnedGold,0);
 a.x=boss.x;a.y=boss.y;boss.hp=0;for(let i=0;i<20;i++)tick(g,.1);assert.equal(a.earnedGold,90);assert.equal(b.earnedGold,90);assert.ok(g.monumentCooldowns[site.id]>72);
 a.x=site.x;a.y=site.y;for(let i=0;i<30;i++)tick(g,.1);assert.equal(g.enemies.some(e=>e.monumentSiteId===site.id),false);
});

test('fractional run gold survives spending and permanent settlement without flooring early',()=>{
 const g=createGame({players:[{id:'p'}]}),p=g.players[0],profile={coins:0};
 p.gold=50.7;p.starterGold=0;p.earnedGold=50.7;
 assert.equal(campAction(g,p.id,{action:'buy',itemId:'head-spring'}),null);assert.equal(p.gold,.7);assert.equal(p.earnedGold,.7);
 assert.equal(bankRunGold(profile,p),.7);assert.equal(profile.coins,.7);
 assert.equal(bankRunGold(profile,p),0);
});

test('skill reroll costs 25 gold, spends starter funds first and rejects invalid refreshes',()=>{
 const g=createGame({players:[{id:'p'}]}),p=g.players[0];p.x=700;p.y=500;p.nextXp=1;g.pickups.push({id:'xp',x:p.x,y:p.y,kind:'xp',value:1,age:0});tick(g,.01);assert.equal(p.choices.length,3);
 const before=p.choices.map(c=>c.id);assert.equal(rerollChoices(g,p.id),null);assert.equal(p.gold,395);assert.equal(p.starterGold,395);assert.equal(p.earnedGold,0);assert.equal(p.choices.length,3);assert.notDeepEqual(p.choices.map(c=>c.id),before);
 p.gold=0;assert.match(rerollChoices(g,p.id),/金币不足/);p.choices=[];assert.match(rerollChoices(g,p.id),/没有可刷新/);
});

test('choice selection waits until 2000ms and reroll starts a stable new wait window',()=>{
 const g=createGame({players:[{id:'p'}]}),p=g.players[0];p.x=700;p.y=500;p.nextXp=1;g.pickups.push({id:'xp-delay',x:p.x,y:p.y,kind:'xp',value:1,age:0});tick(g,.01);
 const first=p.choices[0],ready=p.choicesReadyAt;assert.ok(first);assert.ok(ready>0);
 assert.equal(choose(g,p.id,first.id,ready-1),false,'1999ms is still locked');
 assert.match(rerollChoices(g,p.id,ready-1),/等待2秒/,'reroll cannot skip the first wait');
 assert.equal(snapshot(g).choiceDeadlines[p.id],ready);assert.equal(snapshot(g).choiceDeadlines[p.id],ready,'snapshots retain the original deadline');
 assert.equal(rerollChoices(g,p.id,ready),null,'choice and reroll unlock at 2000ms');
 const nextReady=p.choicesReadyAt,nextChoice=p.choices[0];assert.ok(nextReady>ready,'reroll installs a new future deadline');
 assert.match(rerollChoices(g,p.id,nextReady-1),/等待2秒/,'reroll remains locked during the new wait');
 assert.equal(choose(g,p.id,nextChoice.id,nextReady-1),false,'new choices are locked for 1999ms');
 assert.equal(choose(g,p.id,nextChoice.id,nextReady),true,'new choices unlock at 2000ms');
});
