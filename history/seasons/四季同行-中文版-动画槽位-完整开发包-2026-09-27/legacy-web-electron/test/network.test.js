import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import {WebSocket} from 'ws';
import {createService,sendPacket,NETWORK_LIMITS} from '../server.js';

const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function fixture(t,options={}){
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-network-')),dataFile=path.join(dir,'profiles.json');
  if(options.profiles)fs.writeFileSync(dataFile,JSON.stringify(options.profiles));
  const service=createService({...options,dataFile}),address=await service.listen(0),base=`http://127.0.0.1:${address.port}`,peers=[];
  t.after(async()=>{for(const peer of peers)peer.ws.terminate();await service.close();fs.rmSync(dir,{recursive:true,force:true});});
  async function connect(token){
    const ws=new WebSocket(base.replace('http','ws')+'/ws'),queue=[],pending=[];
    ws.on('message',raw=>{const message=JSON.parse(raw),index=pending.findIndex(item=>item.match(message));if(index>=0){const item=pending.splice(index,1)[0];clearTimeout(item.timer);item.resolve(message);}else queue.push(message);});
    await new Promise((resolve,reject)=>{ws.once('open',resolve);ws.once('error',reject);});
    const take=(type,predicate=()=>true)=>new Promise((resolve,reject)=>{const match=m=>m.type===type&&predicate(m),index=queue.findIndex(match);if(index>=0)return resolve(queue.splice(index,1)[0]);const item={match,resolve,timer:setTimeout(()=>{pending.splice(pending.indexOf(item),1);reject(new Error(`timeout: ${type}`));},4000)};pending.push(item);});
    const send=message=>ws.send(JSON.stringify(message));send({type:'hello',name:'网络测试',stateProtocol:options.stateProtocol,...(token?{token}:{})});
    const hello=await take('welcome'),peer={ws,queue,take,send,hello};peers.push(peer);return peer;
  }
  return {dir,service,base,connect};
}
async function start(peer,service){peer.send({type:'create',stage:0,difficulty:'normal',character:'shade'});const lobby=(await peer.take('room')).room;peer.send({type:'start'});await peer.take('state');return service.rooms.get(lobby.code);}
async function sync(peer){const sent=crypto.randomUUID();peer.send({type:'ping',sent});await peer.take('pong',message=>message.sent===sent);}
const fakeSocket=()=>({readyState:WebSocket.OPEN,bufferedAmount:0,sent:[],callbacks:[],send(payload,options,callback){this.sent.push(payload);this.callbacks.push(callback);},terminate(){this.readyState=WebSocket.CLOSED;}});

test('tunnel receiver acknowledgements bound in-flight worlds and resume with the latest state',async t=>{
 const {service,connect}=await fixture(t,{stateProtocol:'delta-v2'}),a=await connect();
 a.send({type:'create',stage:0,difficulty:'normal',character:'shade'});const room=service.rooms.get((await a.take('room')).room.code);
 a.send({type:'start'});const first=await a.take('stateFrame');assert.equal(first.deliveryId,1);
 await wait(400);await sync(a);const frames=a.queue.filter(m=>m.type==='stateFrame');assert.equal(frames.length,3);
 a.send({type:'stateAck',deliveryId:999999});await sync(a);await wait(120);assert.equal(a.queue.filter(m=>m.type==='stateFrame').length,3);
 room.game.players[0].gold=987;a.send({type:'stateAck',deliveryId:4});
 const newest=await a.take('stateFrame',m=>m.deliveryId===5);assert.equal(newest.base,4);assert.ok(JSON.stringify(newest).includes('987'));assert.equal(a.ws.readyState,WebSocket.OPEN);
});

test('a slow receiver never queues repeated world states and recovers with the newest state',()=>{
  const ws=fakeSocket(),metrics={statePackets:0,stateBytes:0,skippedSnapshots:0,slowDisconnects:0};
  assert.equal(sendPacket(ws,'frame-1',{volatile:true,now:0,metrics}),true);
  for(let frame=2;frame<=30;frame++)assert.equal(sendPacket(ws,`frame-${frame}`,{volatile:true,now:frame*33,metrics}),false);
  assert.deepEqual(ws.sent,['frame-1']);assert.equal(metrics.skippedSnapshots,29);
  ws.callbacks.shift()();assert.equal(sendPacket(ws,'frame-31',{volatile:true,now:1100,metrics}),true);
  assert.deepEqual(ws.sent,['frame-1','frame-31']);assert.equal(metrics.statePackets,2);
});

test('persistent backpressure or excessive buffered data disconnects instead of accumulating seconds of delay',()=>{
  const stalled=fakeSocket();sendPacket(stalled,'frame',{volatile:true,now:0});sendPacket(stalled,'stale',{volatile:true,now:100});
  sendPacket(stalled,'stale',{volatile:true,now:100+NETWORK_LIMITS.slowTimeoutMs});assert.equal(stalled.readyState,WebSocket.CLOSED);assert.equal(stalled.sent.length,1);
  const full=fakeSocket();full.bufferedAmount=NETWORK_LIMITS.hardBufferedBytes+1;assert.equal(sendPacket(full,'control'),false);assert.equal(full.readyState,WebSocket.CLOSED);
});

test('input acknowledgements reject replay and forged identity, pause clears controls, reconnect restarts sequence',async t=>{
  const {service,connect}=await fixture(t),a=await connect(),room=await start(a,service),player=room.game.players[0];
  player.x=1800;player.y=1100;
  a.send({type:'input',seq:2,x:1,y:0,playerId:'forged',xPosition:99999});
  const ack=(await a.take('state',message=>message.state.players[0].inputAck===2)).state;
  assert.equal(ack.net.snapshotHz,20);assert.ok(ack.players[0].inputAgeMs>0);assert.ok(player.x<2700);assert.ok(player.input.x>0);
  a.send({type:'input',seq:1,x:-1,y:0});a.send({type:'input',seq:2,x:-1,y:0});a.send({type:'input',x:-1,y:0});a.send({type:'input',seq:2.5,x:-1,y:0});await sync(a);
  assert.equal(player.input.x,1);assert.equal(service.networkMetrics.staleInputs,4);
  a.send({type:'pause',paused:true});await a.take('state',message=>message.state.paused);
  const pausedX=player.x,pausedTime=room.game.time;a.send({type:'input',seq:99,x:-1,y:0,dash:true});await sync(a);await wait(80);
  assert.equal(room.game.time,pausedTime);assert.equal(player.x,pausedX);assert.equal(player.dashQueued,false);
  a.send({type:'pause',paused:false});await a.take('state',message=>!message.state.paused);
  a.send({type:'input',seq:3,x:0,y:1});await a.take('state',message=>message.state.players[0].inputAck===3);
  const closed=new Promise(resolve=>a.ws.once('close',resolve));a.ws.close();await closed;const resumed=await connect(a.hello.token);
  await resumed.take('state',message=>message.state.players[0].inputAck===null);
  resumed.send({type:'input',seq:1,x:-1,y:0});await resumed.take('state',message=>message.state.players[0].inputAck===1);assert.equal(player.input.x,-1);
});

test('A input edge reaches the authoritative attack once and does not bypass its cooldown',async t=>{
 const {service,connect}=await fixture(t),a=await connect(),room=await start(a,service),player=room.game.players[0];
 for(const member of room.game.players){member.choices=[];member.x=1800;member.y=1100;}
 player.skills[0].cooldown=0;const x=player.x,y=player.y;
 a.send({type:'input',seq:1,x:0,y:0,dash:false,attack:true,aimX:x+500,aimY:y});await sync(a);
 const serial=player.attackSerial;assert.ok(serial>0);assert.ok(player.skills[0].cooldown>0);assert.equal(room.game.projectiles.length,1);
 a.send({type:'input',seq:2,x:0,y:0,dash:false,attack:false});await sync(a);
 a.send({type:'input',seq:3,x:0,y:0,dash:false,attack:true,aimX:x+500,aimY:y});await sync(a);
 assert.equal(player.attackSerial,serial,'a new press during cooldown is ignored');assert.ok(player.skills[0].cooldown>0);
});

test('negotiated compression and 20Hz snapshots reduce wire traffic while real simulation time stays unchanged',async t=>{
  const {service,connect}=await fixture(t),a=await connect(),room=await start(a,service);assert.match(a.ws.extensions,/permessage-deflate/);
  room.game.players[0].x=1800;room.game.players[0].y=1100;
  const startBytes=a.ws._socket.bytesRead,startPackets=service.networkMetrics.statePackets,startRaw=service.networkMetrics.stateBytes,startTime=room.game.elapsed,startWall=performance.now();
  await wait(1100);
  const elapsed=(performance.now()-startWall)/1000,simulated=room.game.elapsed-startTime,packets=service.networkMetrics.statePackets-startPackets,raw=service.networkMetrics.stateBytes-startRaw,wire=a.ws._socket.bytesRead-startBytes;
  assert.ok(packets>=18&&packets<=26,`expected about 22 snapshots, got ${packets}`);assert.ok(Math.abs(simulated-elapsed)<.13);
  assert.ok(wire<raw*.7,`compressed ${wire}, JSON ${raw}`);
  t.diagnostic(`${(packets/elapsed).toFixed(1)} snapshots/s, ${simulated.toFixed(2)}s sim / ${elapsed.toFixed(2)}s wall; measured compressed wire ${wire} bytes vs ${raw} bytes JSON (${(100*(1-wire/raw)).toFixed(1)}% less)`);
});

test('a lost upstream movement stream expires instead of walking indefinitely',async t=>{
  const {service,connect}=await fixture(t),a=await connect(),room=await start(a,service),player=room.game.players[0];
  a.send({type:'input',seq:1,x:1,y:0});await a.take('state',message=>message.state.players[0].inputAck===1);await wait(1150);
  const stopped=player.x;assert.equal(player.input.x,0);await wait(100);assert.equal(player.x,stopped);
  a.send({type:'input',seq:2,x:-1,y:0});await a.take('state',message=>message.state.players[0].inputAck===2);assert.ok(player.x<stopped);
});

test('download serves only the selected application archive and runtime metadata follows the configured file',async t=>{
  const isolated=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-download-')),downloadFile=path.join(isolated,'四季同行.zip'),runtimeFile=path.join(isolated,'runtime.json');
  fs.writeFileSync(downloadFile,'application-archive-test');fs.writeFileSync(runtimeFile,JSON.stringify({pid:process.pid,updatedAt:Date.now(),publicUrl:'https://test-game.trycloudflare.com'}));
  t.after(()=>fs.rmSync(isolated,{recursive:true,force:true}));
  const {base}=await fixture(t,{downloadFile,runtimeFile});
  const response=await fetch(base+'/download');assert.equal(response.status,200);assert.equal(response.headers.get('content-type'),'application/zip');assert.match(response.headers.get('content-disposition'),/attachment/);assert.equal(await response.text(),'application-archive-test');
  const head=await fetch(base+'/download',{method:'HEAD'});assert.equal(head.status,200);assert.equal(await head.text(),'');assert.equal(Number(head.headers.get('content-length')),24);
  assert.deepEqual(await (await fetch(base+'/api/info')).json(),{publicUrl:'https://test-game.trycloudflare.com',downloadAvailable:true});
  assert.equal((await fetch(base+'/runtime.json')).status,404);assert.equal((await fetch(base+'/download/../server.js')).status,404);
  const other=await fixture(t);assert.equal((await fetch(other.base+'/download')).status,404);
});

test('legacy equipment stays archived while the outer shop is closed and run gear starts empty',async t=>{
 const token='1'.repeat(48),id=crypto.createHash('sha256').update(token).digest('hex');
 const {service,connect}=await fixture(t,{profiles:{[id]:{name:'已有存档',coins:2000,level:4,unlockedStage:5,owned:['prism','prism','unknown'],equipped:{weapon:'prism',armor:'unknown'}}}}),a=await connect(token);
 assert.deepEqual(a.hello.profile.owned,['prism']);assert.deepEqual(a.hello.profile.equipped,{weapon:'prism'});assert.equal(a.hello.profile.level,4);
 a.send({type:'buy',itemId:'emberCore'});assert.match((await a.take('error')).message,/局外商店已关闭/);assert.equal(service.profiles[id].coins,2000);
 const room=await start(a,service);assert.deepEqual(room.game.players[0].equipment,[]);assert.deepEqual(room.game.players[0].runGear,{});assert.equal(room.game.players[0].maxHp,120);
 a.send({type:'pause',paused:true});await a.take('state',m=>m.state.paused);const before=JSON.stringify(room.game.players[0].abilityCooldowns);a.send({type:'ability',slot:'utility'});await sync(a);assert.equal(JSON.stringify(room.game.players[0].abilityCooldowns),before);
});

test('one large crowded snapshot cannot kick the solo player while compression is still draining',()=>{
 const ws=fakeSocket();sendPacket(ws,'large-world',{volatile:true,now:0});ws.bufferedAmount=160*1024;
 for(let now=33;now<3500;now+=33){assert.equal(sendPacket(ws,'obsolete',{volatile:true,now}),false);assert.equal(ws.readyState,WebSocket.OPEN);}
 ws.bufferedAmount=0;ws.callbacks.shift()();assert.equal(sendPacket(ws,'current',{volatile:true,now:3600}),true);assert.equal(ws.sent.length,2);
});
test('solo high-frequency input is sampled without request-rate kicks and real reconnect keeps the run',async t=>{
 const {service,connect}=await fixture(t),a=await connect(),room=await start(a,service),id=a.hello.playerId;
 for(let i=1;i<=850;i++)a.send({type:'input',seq:i,x:0,y:0});await sync(a);assert.equal(a.ws.readyState,WebSocket.OPEN);assert.equal(room.status,'playing');assert.ok(service.networkMetrics.inputMessages<=120);
 room.game.players[0].gold=213;const before=room.game.time;const closed=new Promise(resolve=>a.ws.once('close',resolve));a.ws.close();await closed;
 const resumed=await connect(a.hello.token);const snapshot=(await resumed.take('state')).state;assert.equal(snapshot.players[0].gold,213);assert.ok(snapshot.time>=Math.round(before));assert.equal(room.game.players[0].id,id);assert.equal(room.settled,undefined);
});
