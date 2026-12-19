import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {randomUUID} from 'node:crypto';
import {WebSocket} from 'ws';
import {createService} from '../server.js';
import {equipment} from '../content.js';

async function peer(url,token){
  const ws=new WebSocket(url),queue=[],waiters=[];
  ws.on('message',data=>{
    const m=JSON.parse(data);const index=waiters.findIndex(w=>w.match(m));
    if(index>=0){const w=waiters.splice(index,1)[0];clearTimeout(w.timeout);w.resolve(m);}else queue.push(m);
  });
  await new Promise((resolve,reject)=>{ws.once('open',resolve);ws.once('error',reject);});
  const take=(type,extra=()=>true)=>new Promise((resolve,reject)=>{
    const match=m=>m.type===type&&extra(m),index=queue.findIndex(match);
    if(index>=0)return resolve(queue.splice(index,1)[0]);
    const w={match,resolve,timeout:setTimeout(()=>{const i=waiters.indexOf(w);if(i>=0)waiters.splice(i,1);reject(new Error(`Waiting for ${type}, queue: ${queue.map(m=>m.type).join(',')}`));},4000)};
    waiters.push(w);
  });
  const send=m=>ws.send(JSON.stringify(m));
  send({type:'hello',name:'测试旅人',...(token?{token}:{})});
  const hello=await take('welcome');
  return {ws,take,send,hello,queue,close:()=>ws.close()};
}

const wait = ms => new Promise(resolve=>setTimeout(resolve,ms));
async function sync(p) { const sent=randomUUID();p.send({type:'ping',sent});await p.take('pong',m=>m.sent===sent); }
function discard(p,...types) { for(let i=p.queue.length-1;i>=0;i--)if(types.includes(p.queue[i].type))p.queue.splice(i,1); }
async function disconnect(p) { const closed=new Promise(resolve=>p.ws.once('close',resolve));p.close();await closed; }
async function fixture(t,label,count=2) {
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),`seasons-${label}-`));
  const service=createService({dataFile:path.join(dir,'profiles.json')}),addr=await service.listen(0);
  const url=`ws://127.0.0.1:${addr.port}/ws`,peers=[];
  const connect=async token=>{const p=await peer(url,token);peers.push(p);return p;};
  t.after(async()=>{for(const p of peers)p.ws.terminate();await service.close();fs.rmSync(dir,{recursive:true,force:true});});
  for(let i=0;i<count;i++)await connect();
  const [a,b]=peers;
  a.send({type:'create',stage:0,difficulty:'normal',character:'shade'});
  const room=(await a.take('room')).room;
  if(b){b.send({type:'join',code:room.code,character:'bloom'});await b.take('room');}
  return {service,url,peers,connect,a,b,room:service.rooms.get(room.code)};
}
async function startRound(a,b) {
  await sync(a);discard(a,'room','state');if(b){await sync(b);discard(b,'room','state');}
  a.send({type:'ready',ready:true});if(b)b.send({type:'ready',ready:true});
  await a.take('room',m=>m.room.status==='lobby'&&m.room.players.every(p=>p.ready));
  a.send({type:'start'});await a.take('room',m=>m.room.status==='playing');
  return (await a.take('state',m=>m.state.status==='playing')).state;
}

test('two real network peers: room limits, authority, movement, reconnect, exactly-once payout and persisted progression',async t=>{
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-test-'));
  const dataFile=path.join(dir,'profiles.json');
  const service=createService({dataFile});
  const addr=await service.listen(0);const base=`http://127.0.0.1:${addr.port}`,url=base.replace('http','ws')+'/ws';
  const sockets=[];t.after(async()=>{for(const p of sockets)p.ws.terminate();await service.close();fs.rmSync(dir,{recursive:true,force:true});});
  assert.equal((await (await fetch(base+'/api/health')).json()).game,'seasons-together');
  assert.equal((await fetch(base+'/data/profiles.json')).status,404);
  assert.equal((await fetch(base+'/%2e%2e%2fserver.js')).status,404);
  const a=await peer(url),b=await peer(url),c=await peer(url);sockets.push(a,b,c);
  assert.equal(a.hello.profile.coins,0);assert.equal(a.hello.catalog.stages.length,1);
  a.send({type:'create',stage:15,difficulty:'normal',character:'shade'});
  assert.match((await a.take('error')).message,/尚未解锁/);
  a.send({type:'create',stage:0,difficulty:'normal',character:'shade'});
  const {room}=await a.take('room');
  b.send({type:'join',code:room.code,character:'bloom'});
  await b.take('room',m=>m.room.players.length===2);
  c.send({type:'join',code:room.code});assert.match((await c.take('error')).message,/两名/);
  b.send({type:'start'});assert.match((await b.take('error')).message,/房主/);
  a.send({type:'start'});assert.match((await a.take('error')).message,/准备/);
  a.send({type:'ready',ready:true});b.send({type:'ready',ready:true});
  await a.take('room',m=>m.room.players.every(p=>p.ready));
  a.send({type:'start'});
  const initial=(await a.take('state')).state;
  assert.equal(initial.players.length,2);
  const ax=initial.players.find(p=>p.id===a.hello.playerId).x;
  a.send({type:'input',x:1,y:0,dash:false,coins:99999,hp:99999});
  const moved=await b.take('state',m=>m.state.players.find(p=>p.id===a.hello.playerId).x>ax+8);
  assert.ok(moved.state.players.find(p=>p.id===a.hello.playerId).x<ax+200);
  assert.equal(service.profiles[a.hello.playerId].coins,0);
  a.send({type:'choose',choiceId:'give-me-free-coins'});assert.match((await a.take('error')).message,/强化已失效/);
  const disconnected=new Promise(resolve=>b.ws.once('close',resolve));b.close();await disconnected;
  await a.take('state',m=>m.state.paused&&String(m.state.notice).includes('重新连接'));
  const resumed=await peer(url,b.hello.token);sockets.push(resumed);
  assert.equal(resumed.hello.playerId,b.hello.playerId);
  assert.equal((await resumed.take('room')).room.code,room.code);
  const running=service.rooms.get(room.code);
  assert.equal(running.disconnectedAt,0);
  const runPlayer=running.game.players.find(p=>p.id===a.hello.playerId);runPlayer.earnedGold=500;runPlayer.gold+=500;
  running.game.status='victory';running.game.reward=300;
  const result=await a.take('result');
  assert.equal(result.result.coins,300);assert.equal(result.result.bankedCoins,500);assert.equal(result.profile.coins,500);assert.equal(result.profile.runes,40);assert.equal(result.profile.unlockedStage,0);
  a.send({type:'start'});await a.take('error');
  assert.equal(service.profiles[a.hello.playerId].runes,40);
  a.send({type:'leave'});await a.take('left');
  a.send({type:'buy',itemId:'prism'});assert.match((await a.take('error')).message,/局外商店已关闭/);
  a.send({type:'permanent',action:'buyGear',slot:'boots',season:'spring'});let permanent=(await a.take('profile')).profile;assert.equal(permanent.coins,50);assert.equal(permanent.permanentGear.boots,'spring');
  a.send({type:'permanent',action:'setSeason',slot:'boots',season:'winter'});permanent=(await a.take('profile')).profile;assert.equal(permanent.coins,50);assert.equal(permanent.permanentGear.boots,'winter');
  a.send({type:'starUpgrade',character:'shade'});const upgraded=(await a.take('profile')).profile;
  assert.equal(upgraded.runes,10);assert.equal(upgraded.stars.shade,1);
  const disk=JSON.parse(fs.readFileSync(dataFile,'utf8'));assert.equal(disk[a.hello.playerId].runes,10);assert.equal(disk[a.hello.playerId].stars.shade,1);

});

test('disconnect timeout ends the room and gives only a partial reward',async t=>{
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-disconnect-'));
  const service=createService({dataFile:path.join(dir,'profiles.json')});const addr=await service.listen(0);
  const a=await peer(`ws://127.0.0.1:${addr.port}/ws`),b=await peer(`ws://127.0.0.1:${addr.port}/ws`);
  t.after(async()=>{a.ws.terminate();b.ws.terminate();await service.close();fs.rmSync(dir,{recursive:true,force:true});});
  a.send({type:'create',stage:0,difficulty:'normal',character:'shade'});const r=(await a.take('room')).room;
  b.send({type:'join',code:r.code});await b.take('room');
  a.send({type:'ready',ready:true});b.send({type:'ready',ready:true});await a.take('room',m=>m.room.players.length===2&&m.room.players.every(p=>p.ready));
  a.send({type:'start'});await a.take('state');
  const closed=new Promise(resolve=>b.ws.once('close',resolve));b.close();await closed;
  const room=service.rooms.get(r.code);room.game.coins=40;room.disconnectedAt=Date.now()-90001;
  const end=await a.take('result');assert.equal(end.result.victory,false);assert.equal(end.result.coins,20);
});

test('solo pause freezes the simulation, discards queued controls and preserves choice pauses',async t=>{
  const {a,room}=await fixture(t,'solo-pause',1);
  a.send({type:'pause',paused:true});assert.match((await a.take('error')).message,/开始后/);
  await startRound(a);
  a.send({type:'pause',paused:'yes'});assert.match((await a.take('error')).message,/状态不正确/);
  a.send({type:'input',x:1,y:1,dash:true});a.send({type:'pause',paused:true});
  const paused=(await a.take('state',m=>m.state.pauseReason==='manual')).state;
  assert.deepEqual(paused.pausedBy,[{id:a.hello.playerId,name:'测试旅人'}]);
  const player=room.game.players[0],time=room.game.time,x=player.x,y=player.y;
  assert.deepEqual(player.input,{x:0,y:0,dash:false});assert.equal(player.dashQueued,false);
  a.send({type:'input',x:1,y:0,dash:true});await sync(a);await wait(130);
  assert.equal(room.game.time,time);assert.equal(player.x,x);assert.equal(player.y,y);assert.equal(player.dashQueued,false);
  player.choices=[{id:'test-choice',name:'测试强化',description:'等待选择'}];
  a.send({type:'pause',paused:false});
  const choosing=(await a.take('state',m=>m.state.pauseReason==='choices')).state;
  assert.equal(choosing.paused,true);assert.deepEqual(choosing.pausedBy,[]);
  await wait(100);assert.equal(room.game.time,time);
  player.choices=[];
  player.x=1000;player.y=600;
  await a.take('state',m=>m.state.time>paused.time&&m.state.pauseReason===null);
  assert.equal(player.x,1000);assert.equal(player.y,600);assert.equal(player.dashCd,0);
});

test('each player owns their pause and disconnect takes priority while reconnect preserves it',async t=>{
  const {a,b,connect,room}=await fixture(t,'shared-pause');await startRound(a,b);
  b.send({type:'input',x:-1,y:0,dash:true});await sync(b);a.send({type:'input',x:1,y:0,dash:true});
  a.send({type:'pause',paused:true});await a.take('state',m=>m.state.pauseReason==='manual');
  for(const player of room.game.players){assert.deepEqual(player.input,{x:0,y:0,dash:false});assert.equal(player.dashQueued,false);}
  b.send({type:'pause',paused:false});await sync(b);
  assert.deepEqual([...room.pausedBy],[a.hello.playerId]);
  b.send({type:'pause',paused:true});
  const both=(await a.take('state',m=>m.state.pausedBy?.length===2)).state;
  assert.deepEqual(new Set(both.pausedBy.map(p=>p.id)),new Set([a.hello.playerId,b.hello.playerId]));
  a.send({type:'pause',paused:false});
  await a.take('state',m=>m.state.pauseReason==='manual'&&m.state.pausedBy.length===1&&m.state.pausedBy[0].id===b.hello.playerId);
  const time=room.game.time;
  await disconnect(b);
  const disconnected=(await a.take('state',m=>m.state.pauseReason==='disconnected')).state;
  assert.equal(disconnected.paused,true);assert.equal(disconnected.pausedBy[0].id,b.hello.playerId);
  a.send({type:'pause',paused:false});await sync(a);await wait(100);assert.equal(room.game.time,time);
  const restored=await connect(b.hello.token);
  const resumed=(await restored.take('state')).state;
  assert.equal(resumed.pauseReason,'manual');assert.equal(resumed.pausedBy[0].id,b.hello.playerId);
  await wait(100);assert.equal(room.game.time,time);
  room.game.players.forEach((p,i)=>{p.x=1000+i*80;p.y=600;});
  restored.send({type:'pause',paused:false});
  await a.take('state',m=>m.state.pauseReason===null&&m.state.time>resumed.time);
  assert.equal(room.pausedBy.size,0);
});

test('retry validates phase, host and connections, clears results and settles a new round only once',async t=>{
  const {a,b,connect,service,room}=await fixture(t,'continue');
  a.send({type:'continue',next:false});assert.match((await a.take('error')).message,/结算/);
  await startRound(a,b);
  a.send({type:'continue',next:false});assert.match((await a.take('error')).message,/结算/);
  a.send({type:'pause',paused:true});await a.take('state',m=>m.state.pauseReason==='manual');
  room.game.status='defeat';room.game.reward=40;room.game.kills=1200;
  const first=await a.take('result');assert.equal(first.profile.runes,40);
  b.send({type:'continue',next:false});assert.match((await b.take('error')).message,/房主/);
  a.send({type:'continue',next:'false'});assert.match((await a.take('error')).message,/请选择/);
  a.send({type:'continue',next:true});assert.match((await a.take('error')).message,/通关后/);
  a.send({type:'pause',paused:true});assert.match((await a.take('error')).message,/开始后/);
  await disconnect(b);
  await a.take('room',m=>m.room.status==='ended'&&m.room.players.some(p=>!p.connected));
  a.send({type:'continue',next:false});assert.match((await a.take('error')).message,/重新连接/);
  const restored=await connect(b.hello.token);await restored.take('result');
  const code=room.code,oldGame=room.game;
  await sync(a);discard(a,'room');
  a.send({type:'continue',next:false});
  const lobby=(await a.take('room',m=>m.room.status==='lobby'&&m.room.players.every(p=>!p.ready))).room;
  assert.equal(lobby.code,code);assert.equal(lobby.stage,0);assert.equal(lobby.players.length,2);
  assert.deepEqual(lobby.players.map(p=>p.id),[a.hello.playerId,b.hello.playerId]);
  assert.equal(room.game,undefined);assert.equal(room.result,undefined);assert.equal(room.settled,undefined);assert.equal(room.endedAt,undefined);assert.equal(room.pausedBy.size,0);
  assert.equal(service.profiles[a.hello.playerId].runes,40);
  const again=await connect(b.hello.token);await again.take('room');await sync(again);
  assert.equal(again.queue.some(m=>m.type==='state'||m.type==='result'),false,'reconnecting in lobby must not replay the previous result');
  a.send({type:'start'});assert.match((await a.take('error')).message,/准备/);
  await startRound(a,again);assert.notEqual(room.game,oldGame);assert.equal(room.game.stage,0);
  room.game.status='victory';room.game.reward=75;
  const second=await a.take('result');assert.equal(second.profile.runes,80);assert.equal(second.profile.unlockedStage,0);
  await wait(130);assert.equal(a.queue.filter(m=>m.type==='result').length,0);assert.equal(service.profiles[a.hello.playerId].runes,80);
  const state=(await a.take('state',m=>m.state.status==='victory')).state;
  assert.equal(state.paused,false);assert.equal(state.pauseReason,null);assert.deepEqual(state.pausedBy,[]);
});

test('single map has no next stage and can be replayed after host transfer',async t=>{
 const {a,b,service,room}=await fixture(t,'single-world');await startRound(a,b);
 room.game.status='victory';await a.take('result');a.send({type:'continue',next:true});assert.match((await a.take('error')).message,/最后一关/);
 a.send({type:'leave'});await a.take('left');await b.take('room',m=>m.room.hostId===b.hello.playerId&&m.room.players.length===1);
 b.send({type:'continue',next:true});assert.match((await b.take('error')).message,/最后一关/);
 b.send({type:'continue',next:false});const lobby=(await b.take('room',m=>m.room.status==='lobby')).room;assert.equal(lobby.stage,0);assert.equal(lobby.code,room.code);
 await startRound(b);assert.equal(room.game.time,0);assert.equal(room.game.players[0].gold,420);assert.deepEqual(room.game.players[0].runGear,{});assert.equal(service.profiles[b.hello.playerId].runes,40);
});

test('abandon while paused settles both members in the same room and duplicate requests never repay',async t=>{
  const {a,b,service,room}=await fixture(t,'abandon'),code=room.code;
  a.send({type:'abandon'});assert.match((await a.take('error')).message,/进行中/);
  await startRound(a,b);
  a.send({type:'pause',paused:true});await a.take('state',m=>m.state.pauseReason==='manual');
  room.game.coins=55;room.game.kills=1650;for(const p of room.game.players){p.earnedGold=70;p.gold+=70;}
  b.send({type:'abandon'});
  const firstA=await a.take('result'),firstB=await b.take('result');
  assert.equal(firstA.result.victory,false);assert.equal(firstA.result.coins,27.5);assert.equal(firstA.result.bankedCoins,35);assert.equal(firstA.result.bankRate,.5);
  assert.deepEqual(firstA.result,firstB.result);assert.equal(firstA.profile.runes,27);assert.equal(firstB.profile.runes,27);
  assert.equal(room.status,'ended');assert.equal(room.code,code);assert.equal(room.players.length,2);
  b.send({type:'abandon'});a.send({type:'abandon'});
  assert.match((await b.take('error')).message,/进行中/);assert.match((await a.take('error')).message,/进行中/);
  for(const p of [a,b]){await sync(p);assert.equal(p.queue.some(m=>m.type==='left'||m.type==='result'),false);assert.equal(service.profiles[p.hello.playerId].runes,27);assert.equal(service.profiles[p.hello.playerId].coins,35);}
  discard(a,'room');a.send({type:'continue',next:false});
  const lobby=(await a.take('room',m=>m.room.status==='lobby'&&m.room.players.every(p=>!p.ready))).room;
  assert.equal(lobby.code,code);assert.equal(lobby.players.length,2);assert.equal(room.result,undefined);
  await startRound(a,b);room.game.coins=31;room.game.kills=930;for(const p of room.game.players){p.earnedGold=30;p.gold+=30;}
  a.send({type:'abandon'});a.send({type:'abandon'});
  const secondA=await a.take('result'),secondB=await b.take('result');
  assert.equal(secondA.result.coins,15.5);assert.equal(secondA.result.bankedCoins,15);assert.equal(secondA.profile.runes,42);assert.equal(secondA.profile.coins,50);assert.equal(secondB.profile.runes,42);assert.equal(secondB.profile.coins,50);
  assert.match((await a.take('error')).message,/进行中/);
  await wait(100);
  for(const p of [a,b]){assert.equal(p.queue.some(m=>m.type==='left'||m.type==='result'),false);assert.equal(service.profiles[p.hello.playerId].runes,42);}
  assert.equal(room.status,'ended');assert.equal(room.code,code);assert.equal(room.players.length,2);
});


test('character abilities and teammate signals are authoritative and respect room pauses',async t=>{
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-cooperation-'));
  const service=createService({dataFile:path.join(dir,'profiles.json')});const address=await service.listen(0);
  const url=`ws://127.0.0.1:${address.port}/ws`,a=await peer(url),b=await peer(url);
  t.after(async()=>{a.ws.terminate();b.ws.terminate();await service.close();fs.rmSync(dir,{recursive:true,force:true});});
  a.send({type:'create',stage:0,difficulty:'normal',character:'shade'});const room=(await a.take('room')).room;
  b.send({type:'join',code:room.code,character:'bloom'});await b.take('room');
  a.send({type:'ready',ready:true});b.send({type:'ready',ready:true});await a.take('room',m=>m.room.players.length===2&&m.room.players.every(p=>p.ready));
  a.send({type:'start'});await a.take('state');const running=service.rooms.get(room.code);
  for(const player of running.game.players){player.x=1800;player.y=1100;}
  a.send({type:'pause',paused:true});await b.take('state',m=>m.state.pauseReason==='manual');
  b.send({type:'ability'});b.send({type:'ping',sent:7});await b.take('pong',m=>m.sent===7);assert.equal(running.game.zones.length,0);
  a.send({type:'pause',paused:false});await a.take('state',m=>!m.state.paused);
  b.send({type:'ability'});await a.take('state',m=>m.state.effects.some(e=>e.kind==='garden'));
  a.send({type:'ability'});const combined=await b.take('state',m=>m.state.teamCue==='协作技 · 花影回廊');
  assert.ok(combined.state.players.find(p=>p.id===a.hello.playerId).abilityCd>0);
  const x=running.game.players[0].x;a.send({type:'ability'});a.send({type:'ping',sent:8});await a.take('pong',m=>m.sent===8);assert.equal(running.game.players[0].x,x);
  a.send({type:'signal',x:1400,y:800});const signaled=await b.take('state',m=>m.state.effects.some(e=>e.kind==='signal'));
  assert.equal(signaled.state.effects.find(e=>e.kind==='signal').ownerId,a.hello.playerId);
});


test('camp and rune transactions reject forged prices, player identity, range and repeated purchases',async t=>{
 const {a,b,service,room}=await fixture(t,'camp-trade');
 a.send({type:'starUpgrade',character:'shade'});assert.match((await a.take('error')).message,/离开房间/);
 await startRound(a,b);const player=room.game.players.find(p=>p.id===a.hello.playerId),other=room.game.players.find(p=>p.id===b.hello.playerId);
 a.send({type:'campVisit',open:true});await a.take('state',m=>m.state.shoppingBy?.includes(a.hello.playerId));
 a.send({type:'camp',action:'buy',itemId:'weapon-spring',price:0,playerId:other.id});await a.take('campResult');assert.equal(player.gold,315);assert.equal(other.gold,420);assert.equal(player.runGear.weapon.season,'spring');assert.deepEqual(other.runGear,{});
 a.send({type:'camp',action:'buy',itemId:'weapon-winter'});assert.match((await a.take('error')).message,/已有装备/);assert.equal(player.gold,315);
 a.send({type:'camp',action:'upgrade',slot:'__proto__'});assert.match((await a.take('error')).message,/不存在/);assert.equal(Object.prototype.level,undefined);assert.equal(player.gold,315);
 player.x=100;player.y=100;a.send({type:'camp',action:'forge',slot:'weapon',season:'winter'});assert.match((await a.take('error')).message,/中央营地/);assert.equal(player.gold,315);
 player.x=2400;player.y=1600;a.send({type:'camp',action:'forge',slot:'weapon',season:'winter'});await a.take('campResult');assert.equal(player.gold,307);assert.equal(player.runGear.weapon.season,'winter');
 room.game.kills=900;room.game.bossKills=8;room.game.status='victory';const result=await a.take('result');assert.equal(result.profile.runes,190);
 a.send({type:'leave'});await a.take('left');a.send({type:'starUpgrade',character:'shade',cost:0});const saved=(await a.take('profile')).profile;assert.equal(saved.runes,160);assert.equal(saved.stars.shade,1);
 a.send({type:'starUpgrade',character:'admin'});assert.match((await a.take('error')).message,/不存在/);assert.equal(service.profiles[a.hello.playerId].runes,160);
 a.send({type:'create',stage:0,difficulty:'normal',character:'shade'});await a.take('room',m=>m.room.players.length===1);a.send({type:'start'});const state=(await a.take('state',m=>m.state.players[0].stars===1)).state;assert.equal(state.players[0].maxHp,140);assert.deepEqual(state.players[0].runGear,{});assert.equal(state.players[0].gold,420);
});

test('shop requires both campers, freezes the world and enforces real-time inactivity and re-entry cooldown',async t=>{
 const {a,b,room}=await fixture(t,'shop-session');await startRound(a,b);const [p,q]=room.game.players;
 a.send({type:'camp',action:'buy',itemId:'head-spring'});assert.match((await a.take('error')).message,/打开/);
 q.x=1000;q.y=600;a.send({type:'campVisit',open:true});assert.match((await a.take('error')).message,/所有旅人/);assert.equal(room.shoppingBy.size,0);
 q.x=2400;q.y=1600;a.send({type:'campVisit',open:true});await a.take('state',m=>m.state.pauseReason==='shop');
 const before=room.game.time;p.abilityCooldowns.utility=5;const cooldown=p.abilityCooldowns.utility;a.send({type:'input',seq:1,x:1,y:0});await wait(130);assert.equal(room.game.time,before);assert.equal(p.abilityCooldowns.utility,cooldown);
 b.send({type:'campVisit',open:true});await b.take('state',m=>m.state.shoppingBy?.length===2);a.send({type:'campVisit',open:false});await a.take('state',m=>m.state.shoppingBy?.length===1&&!m.state.shoppingBy.includes(a.hello.playerId));assert.equal(room.game.time,before);
  b.send({type:'campVisit',open:false});await b.take('state',m=>m.state.pauseReason==='camp');p.x=1000;p.y=600;q.x=1080;q.y=600;await a.take('state',m=>m.state.pauseReason===null);await wait(90);assert.ok(room.game.time>before);p.x=q.x=2400;p.y=q.y=1600;
 await sync(a);discard(a,'state');a.send({type:'campVisit',open:true});await a.take('state',m=>m.state.shoppingBy?.includes(a.hello.playerId));room.shopActivity.set(a.hello.playerId,Date.now()-8000);const touched=room.shopActivity.get(a.hello.playerId);
 a.send({type:'campVisit',open:true});a.send({type:'camp',action:'buy',itemId:'forged'});await a.take('error');await sync(a);assert.equal(room.shopActivity.get(a.hello.playerId),touched);
 a.send({type:'camp',action:'buy',itemId:'head-spring'});await a.take('campResult');assert.ok(room.shopActivity.get(a.hello.playerId)>touched+7000);
 room.shopActivity.set(a.hello.playerId,Date.now()-29000);assert.equal(room.shoppingBy.has(a.hello.playerId),true);assert.equal(room.shopCooldowns.has(a.hello.playerId),false);
 room.shopActivity.set(a.hello.playerId,Date.now()-30001);await a.take('campEjected');assert.ok(room.shopCooldowns.get(a.hello.playerId)>Date.now()+19000);assert.equal(room.shoppingBy.size,0);
 a.send({type:'campVisit',open:true});assert.match((await a.take('error')).message,/20秒/);room.shopCooldowns.set(a.hello.playerId,Date.now()-1);discard(a,'state');a.send({type:'campVisit',open:true});await a.take('state',m=>m.state.shoppingBy?.includes(a.hello.playerId));
  discard(b,'state');await disconnect(a);await b.take('state',m=>m.state.pauseReason==='disconnected');assert.equal(room.shoppingBy.size,0);assert.ok(room.disconnectedAt);
});

test('legacy profiles receive new progression fields without losing valid old progression',async()=>{
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-migrate-')),dataFile=path.join(dir,'profiles.json');
  fs.writeFileSync(dataFile,JSON.stringify({legacy:{name:'老旅人',coins:321,runes:9,stars:{shade:2},level:4,unlockedStage:5,permanentGear:{weapon:'winter',hacked:'spring',head:'invalid'},recoveryTraining:99}}));
  const service=createService({dataFile});await service.listen(0);
  try{const p=service.profiles.legacy;assert.equal(p.coins,321);assert.equal(p.runes,9);assert.equal(p.stars.shade,2);assert.equal(p.level,4);assert.equal(p.unlockedStage,5);assert.equal(p.experience,0);assert.deepEqual(p.permanentGear,{weapon:'winter'});assert.equal(p.recoveryTraining,3);assert.deepEqual(p.owned,[]);assert.deepEqual(p.equipped,{});}finally{await service.close();fs.rmSync(dir,{recursive:true,force:true});}
});

test('developer unlock cannot recreate removed stages or grant out-of-run equipment',async t=>{
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-unlock-')),dataFile=path.join(dir,'profiles.json');
  const service=createService({dataFile});const addr=await service.listen(0);
  const a=await peer(`ws://127.0.0.1:${addr.port}/ws`);
  t.after(async()=>{a.ws.terminate();await service.close();fs.rmSync(dir,{recursive:true,force:true});});
  assert.equal(a.hello.profile.unlockedStage,0);
  a.send({type:'create',stage:15,difficulty:'normal',character:'shade'});
  assert.match((await a.take('error')).message,/尚未解锁/);
  a.send({type:'unlock',password:'wrong'});
  assert.match((await a.take('error')).message,/密码错误/);
  process.env.SEASONS_DEV_CODE = String(1).repeat(6);
  a.send({type:'unlock',password:process.env.SEASONS_DEV_CODE});
  const unlocked=(await a.take('profile')).profile;
  assert.equal(unlocked.unlockedStage,0);
  assert.deepEqual(unlocked.owned,[]);
  a.send({type:'create',stage:15,difficulty:'normal',character:'shade'});
  assert.match((await a.take('error')).message,/尚未解锁/);
});
