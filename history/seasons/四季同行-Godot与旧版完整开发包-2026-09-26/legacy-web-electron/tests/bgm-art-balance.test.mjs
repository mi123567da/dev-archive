import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {recordingFor,TRACKS} from '../public/bgm-player.js';
import {alphaBounds,spriteFrame,monsterArchetype,monsterSpriteKey,enemyVisualHeight} from '../public/sprite-art.js';
import {affinity,incoming,enemyGrowth,enemyRadiusForTier,CAMP_RULES} from '../campaign.js';
import {createGame,setInput,tick,snapshot} from '../game.js';
test('all four offline BGM assets exist and mood routing is deterministic',()=>{
 for(const t of Object.values(TRACKS))assert.ok(fs.statSync(new URL('../public/music/'+t.file,import.meta.url)).size>100000);
 assert.equal(recordingFor({playing:false}),'town');assert.equal(recordingFor({playing:true,camp:true}),'town');
 assert.equal(recordingFor({playing:true,season:'spring'}),'field');assert.equal(recordingFor({playing:true,season:'winter'}),'field');
 assert.equal(recordingFor({playing:true,season:'summer'}),'explore');assert.equal(recordingFor({playing:true,season:'autumn'}),'explore');
 assert.equal(recordingFor({playing:true,boss:{id:'boss'},season:'winter'}),'battle');
});
test('sprite alpha cropping ignores transparent margins without changing source pixels',()=>{
 const data=new Uint8ClampedArray(4*4*4);data[(1*4+2)*4+3]=255;data[(2*4+1)*4+3]=32;
 const copy=data.slice();assert.deepEqual(alphaBounds(data,4,4),{x:1,y:1,width:2,height:2});assert.deepEqual(data,copy);
 assert.equal(alphaBounds(new Uint8ClampedArray(16),2,2),null);
});
test('four-phase sprite motion loops deterministically and stays visually bounded',()=>{
 const e={x:100,y:80,moving:true};const frames=Array.from({length:4},(_,i)=>spriteFrame(e,i/7,7));
 assert.equal(new Set(frames.map(v=>v.frame)).size,4);
 assert.ok(frames.every(v=>Math.abs(v.bob)<=2.2&&Math.abs(v.tilt)<.02));
 assert.equal(spriteFrame(e,4/7,7).frame,frames[0].frame);
});
test('every production monster kind maps to a redrawn archetype',()=>{
 const groups={grunt:['grunt','fast','bomber','minion'],ranged:['ranged','hexer','summoner','laser','venom'],boss:['boss','mini','tank','warden','charger','special']};
 for(const [expected,kinds] of Object.entries(groups))for(const kind of kinds)assert.equal(monsterArchetype(kind),expected,kind);
});
test('seasonal final bosses use dedicated evolutions and winter boss remains an owl line',()=>{
 for(const season of ['spring','summer','autumn','winter'])assert.equal(monsterSpriteKey({kind:'boss',season}),`boss-final-${season}`);
 assert.equal(monsterSpriteKey({kind:'mini',season:'winter'},2),'grunt-winter-2');
 assert.equal(monsterSpriteKey({kind:'tank',season:'winter'},1),'grunt-winter-1');
});
test('visual size tiers are stable and advanced enemies are never smaller',()=>{
 const order=['minion','fast','grunt','bomber','ranged','hexer','charger','tank','summoner','mini','boss'];
 const heights=order.map(kind=>enemyVisualHeight({kind}));
 for(let i=1;i<heights.length;i++)assert.ok(heights[i]>=heights[i-1],`${order[i-1]} -> ${order[i]}`);
 for(const kind of order)assert.equal(enemyVisualHeight({kind}),enemyVisualHeight({kind,radius:999,season:'winter'}));
 assert.ok(enemyVisualHeight({kind:'mini'})>enemyVisualHeight({kind:'summoner'}));
 assert.ok(enemyVisualHeight({kind:'boss'})>enemyVisualHeight({kind:'mini'}));
 for(const kind of order){const tierHeights=[0,1,2].map(tier=>enemyVisualHeight({kind,tier}));assert.ok(tierHeights[0]<tierHeights[1]&&tierHeights[1]<tierHeights[2],`${kind} tier scale`);}
 for(const kind of ['fast','grunt','ranged']){
  const heights=[0,1,2].map(tier=>enemyVisualHeight({kind,tier}));
  const ratios=heights.map(height=>height/heights[1]);
  assert.ok(Math.abs(ratios[0]-.85)<.02&&Math.abs(ratios[2]-1.2)<.02,`${kind} visual tier ratios ${ratios}`);
 }
 const bossHeights=[0,1,2].map(tier=>enemyVisualHeight({kind:'boss',tier}));
 const bossRatios=bossHeights.map(height=>height/bossHeights[1]);
 assert.ok(Math.abs(bossRatios[0]-.94)<.01&&Math.abs(bossRatios[2]-1.06)<.01,'Boss tiers keep the restrained legacy visual scale');
});
test('enemy growth assigns low, middle and high visual tiers monotonically across a 12-minute run',()=>{
 const at=minute=>enemyGrowth({time:minute*60,players:[{runGear:{}}]},'grunt').tier;
 assert.deepEqual([at(0),at(3),at(4),at(7),at(8),at(12)],[0,0,1,1,2,2]);
});
test('enemy collision body grows modestly with low, middle and high tier',()=>{
 for(const [kind,base] of [['fast',12],['grunt',16],['ranged',17]]){
  const radii=[0,1,2].map(tier=>enemyRadiusForTier(base,tier,kind));
  assert.ok(Math.abs(radii[0]/base-.92)<.01&&Math.abs(radii[2]/base-1.12)<.01,`${kind} collision tier radii ${radii}`);
 }
 const bossRadii=[0,1,2].map(tier=>enemyRadiusForTier(72,tier,'boss'));
 assert.ok(Math.abs(bossRadii[0]/72-1)<.01&&Math.abs(bossRadii[2]/72-1.08)<.01,'Boss collision tiers keep their restrained legacy scale');
});
test('balance gives off-element builds useful damage and keeps boss and armor caps',()=>{
 const p={runGear:{}};assert.equal(affinity(p,'spring').attack,.65);assert.equal(incoming(p,'spring'),1.8);
 p.runGear=Object.fromEntries(Array.from({length:6},(_,i)=>[i,{season:'spring',level:4}]));
 assert.ok(Math.abs(affinity(p,'spring').attack-2.96)<1e-9);assert.equal(affinity(p,'spring').bossAttack,2);assert.ok(affinity(p,'spring').mitigation<.6);
 assert.deepEqual(CAMP_RULES.upgradeCosts,[35,60,95]);assert.equal(CAMP_RULES.forgeCost,8);
 const g={time:720,players:[p]};assert.ok(enemyGrowth(g,'grunt').hp<75);assert.ok(enemyGrowth(g,'boss').hp<3.1);
});
test('subsecond dash survives snapshot encoding for the new afterimage animation',()=>{
 const g=createGame({players:[{id:'p',character:'shade'}]});g.players[0].x=1800;g.players[0].y=1100;g.spawnBudget=-10000;setInput(g,'p',{x:1,y:0,dash:true});tick(g,1/30);
 assert.ok(snapshot(g).players[0].dashTime>0);assert.ok(snapshot(g).players[0].dashTime<1);
});
test('approved Shade attack and blink animation manifest references complete four-frame clips',()=>{
 const manifest=JSON.parse(fs.readFileSync(new URL('../public/assets/animations/manifest.json',import.meta.url),'utf8'));
 const attacks=manifest.animations.shadow_auto_attack,blink=manifest.animations.shadow_blink_afterimage;
 assert.equal(attacks.frames.length,4);assert.equal(blink.frames.length,4);
 assert.deepEqual(attacks.anchor,{point:'bottom-center',x:64,y:112});assert.deepEqual(blink.anchor,{point:'center',x:64,y:64});
 for(const [name,clip] of [['attack',attacks],['blink',blink]])for(const frame of clip.frames){
  assert.ok(frame.durationMs>0,`${name} frame duration`);
  assert.ok(fs.statSync(new URL(`../public/assets/animations/${frame.src}`,import.meta.url)).size>0,`${name} asset ${frame.src}`);
 }
 assert.equal(attacks.frames.reduce((sum,frame)=>sum+frame.durationMs,0),440);
 assert.equal(blink.frames.reduce((sum,frame)=>sum+frame.durationMs,0),300);
});
test('release candidate movement and attack clips reference packaged frames without touching redraw originals',()=>{
 const manifest=JSON.parse(fs.readFileSync(new URL('../public/assets/animations/manifest.json',import.meta.url),'utf8'));
 const bloom=manifest.animations.bloom_move_candidate,shade=manifest.animations.shadow_auto_attack;
 assert.equal(bloom.loop,true);assert.equal(bloom.frames.length,4);assert.equal(shade.frames.length,4);
 for(const clip of [bloom,shade])for(const frame of clip.frames){
  const path=new URL(`../public/assets/animations/${frame.src}`,import.meta.url);assert.ok(fs.statSync(path).size>1000,frame.src);
  assert.equal(frame.durationMs,110+(clip===bloom?10:0));
 }
 assert.ok(bloom.frames.every(frame=>frame.src.startsWith('bloom-production-v1/')));
 assert.ok(shade.frames.every(frame=>frame.src.startsWith('shade-archer-approved-v1/')));
});
test('approved Blade normal slash manifest keeps four body frames and separate four-frame FX',()=>{
 const manifest=JSON.parse(fs.readFileSync(new URL('../public/assets/animations/manifest.json',import.meta.url),'utf8'));
 const body=manifest.animations.blade_auto_attack,fx=manifest.animations.blade_auto_attack_fx;
 assert.equal(body.frames.length,4);assert.equal(fx.frames.length,4);
 assert.deepEqual(body.anchor,{point:'bottom-center',x:64,y:108});assert.deepEqual(fx.anchor,{point:'center',x:64,y:64});
 for(const [name,clip] of [['body',body],['fx',fx]])for(const frame of clip.frames){
  const path=new URL(`../public/assets/animations/${frame.src}`,import.meta.url),buffer=fs.readFileSync(path);
  assert.ok(buffer.length>24,`${name} asset exists`);assert.equal(buffer.readUInt32BE(16),128,`${name} frame width`);assert.equal(buffer.readUInt32BE(20),128,`${name} frame height`);
 }
 assert.equal(body.frames.reduce((sum,frame)=>sum+frame.durationMs,0),440);
 assert.equal(fx.frames.reduce((sum,frame)=>sum+frame.durationMs,0),440);
});
