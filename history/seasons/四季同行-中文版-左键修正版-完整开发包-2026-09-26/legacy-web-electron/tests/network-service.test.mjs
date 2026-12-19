import assert from 'node:assert/strict';
import {once} from 'node:events';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import WebSocket from 'ws';
import {createService, NETWORK_LIMITS, sendPacket} from '../server.js';
import {StateDecoder} from '../public/state-codec.js';

async function until(predicate, description, timeout=2500){
  const deadline=Date.now()+timeout;
  while(Date.now()<deadline){if(predicate())return;await delay(10);}
  assert.fail(`Timed out: ${description}`);
}

async function fixture(t){
  const directory=await mkdtemp(path.join(os.tmpdir(),'seasons-network-test-'));
  const service=createService({dataFile:path.join(directory,'profiles.json'),runtimeFile:path.join(directory,'runtime.json')});
  const address=await service.listen(0,'127.0.0.1');
  const clients=[];
  t.after(async()=>{
    for(const client of clients)client.ws.terminate();
    await service.close();
    assert.equal(path.dirname(directory),os.tmpdir());
    assert.ok(path.basename(directory).startsWith('seasons-network-test-'));
    await rm(directory,{recursive:true,force:true});
  });
  async function connect({token,autoAck=true,protocol='delta-v2'}={}){
    const ws=new WebSocket(`ws://127.0.0.1:${address.port}/ws`);
    const client={ws,autoAck,packets:[],states:[],decodeFailures:0,decoder:new StateDecoder()};
    clients.push(client);
    client.send=message=>ws.send(JSON.stringify(message));
    client.wait=async(predicate,after=0)=>{
      await until(()=>client.packets.slice(after).some(predicate),'WebSocket response');
      return client.packets.slice(after).find(predicate);
    };
    ws.on('message',raw=>{
      const packet=JSON.parse(raw);client.packets.push(packet);
      if(packet.type==='stateFrame'){
        const state=client.decoder.decode(packet);
        if(state)client.states.push(state);else client.decodeFailures++;
        if(client.autoAck&&packet.deliveryId)client.send({type:'stateAck',deliveryId:packet.deliveryId});
      }else if(packet.type==='state')client.states.push(packet.state);
    });
    await once(ws,'open');
    client.send({type:'hello',name:'网络回归测试',token,stateProtocol:protocol});
    const welcome=await client.wait(packet=>packet.type==='welcome');
    client.token=welcome.token;client.id=welcome.playerId;
    return client;
  }
  async function startSingle(options){
    const client=await connect(options);
    client.send({type:'create',stage:0,difficulty:'normal',character:'shade'});
    await client.wait(packet=>packet.type==='room'&&packet.room.status==='lobby');
    client.send({type:'start'});
    await until(()=>client.states.length>0,'initial game state');
    return client;
  }
  return {service,address,connect,startSingle};
}

test('health reports the version used by the built application',async t=>{
  const {address}=await fixture(t);
  const metadata=JSON.parse(await readFile(new URL('../package.json',import.meta.url),'utf8'));
  const response=await fetch(`http://127.0.0.1:${address.port}/api/health`);
  assert.equal(response.status,200);
  assert.equal((await response.json()).version,metadata.version);
});

test('a full acknowledgement window skips snapshot construction and resumes from the last delivered delta',async t=>{
  const {service,startSingle}=await fixture(t);
  const client=await startSingle({autoAck:false});
  const room=[...service.rooms.values()][0];room.game.players[0].x=1800;room.game.players[0].y=1100;
  const frames=()=>client.packets.filter(packet=>packet.type==='stateFrame');
  await until(()=>frames().length>=4,'four unacknowledged frames');
  // Give the next scheduled opportunity a chance to establish backpressure.
  await until(()=>service.networkMetrics.skippedSnapshots>0,'backpressure');
  const built=service.networkMetrics.snapshotsBuilt;
  const tick=[...service.rooms.values()][0].netTick;
  const skipped=service.networkMetrics.skippedSnapshots;
  await until(()=>service.networkMetrics.skippedSnapshots>=skipped+3,'three dropped snapshot opportunities');
  assert.equal(service.networkMetrics.snapshotsBuilt,built,'do not allocate snapshots nobody can receive');
  assert.equal(frames().length,4,'bounded remote delivery window');
  assert.ok([...service.rooms.values()][0].netTick>tick,'authoritative simulation continues');
  const last=frames().at(-1);
  client.send({type:'stateAck',deliveryId:last.deliveryId+100});
  const beforeInvalidAck=service.networkMetrics.skippedSnapshots;
  await until(()=>service.networkMetrics.skippedSnapshots>beforeInvalidAck,'ignore unknown ACK');
  assert.equal(frames().length,4);
  client.autoAck=true;
  client.send({type:'stateAck',deliveryId:last.deliveryId});
  await until(()=>frames().length>=6,'delivery recovery');
  assert.equal(frames()[4].base,last.seq,'delta stays based on the last sent frame');
  assert.equal(client.decodeFailures,0);
  assert.ok(client.states.at(-1).net.tick>client.states[3].net.tick);
});

test('two players can ready, start, pause, resume, reject stale input, reconnect, resync and settle',async t=>{
  const {service,connect}=await fixture(t);
  const host=await connect(),guest=await connect();
  host.send({type:'create',stage:0,difficulty:'normal',character:'shade'});
  const lobby=await host.wait(packet=>packet.type==='room'&&packet.room.status==='lobby');
  guest.send({type:'join',code:lobby.room.code,character:'bloom'});
  await guest.wait(packet=>packet.type==='room'&&packet.room.players.length===2);
  host.send({type:'ready',ready:true});guest.send({type:'ready',ready:true});
  await host.wait(packet=>packet.type==='room'&&packet.room.players.length===2&&packet.room.players.every(player=>player.ready));
  host.send({type:'start'});
  await until(()=>host.states.length&&guest.states.length,'both peers receive states');
  host.send({type:'campVisit',open:true});
  await until(()=>guest.states.at(-1)?.pauseReason==='shop','shared shop pause');
  assert.ok(guest.states.at(-1).shoppingBy.includes(host.id));
  host.send({type:'campVisit',open:false});
  await until(()=>guest.states.at(-1)?.pauseReason==='camp','camp pause after shop closes');
  const room=[...service.rooms.values()][0];for(const player of room.game.players){player.x=1800;player.y=1100;}
  await until(()=>guest.states.at(-1)?.pauseReason===null,'resume after leaving camp');
  host.send({type:'input',seq:5,x:1,y:0});
  await until(()=>service.networkMetrics.inputMessages===1,'input accepted');
  host.send({type:'input',seq:4,x:-1,y:0});
  await until(()=>service.networkMetrics.staleInputs===1,'stale input rejected');
  host.send({type:'pause',paused:true});
  await until(()=>guest.states.at(-1)?.pauseReason==='manual','shared pause');
  const pausedTime=room.game.elapsed;
  await delay(100);assert.equal(room.game.elapsed,pausedTime);
  host.send({type:'pause',paused:false});
  await until(()=>guest.states.at(-1)?.pauseReason===null&&room.game.elapsed>pausedTime,'shared resume');
  guest.ws.terminate();
  await until(()=>host.states.at(-1)?.pauseReason==='disconnected','disconnect pause');
  const reconnected=await connect({token:guest.token});
  await until(()=>reconnected.states.length>0&&room.disconnectedAt===0,'restored player');
  const first=reconnected.packets.find(packet=>packet.type==='stateFrame');
  assert.equal(first.base,null);assert.equal(reconnected.id,guest.id);
  assert.equal(reconnected.states[0].players.length,2);
  const cursor=reconnected.packets.length;
  reconnected.send({type:'stateResync'});
  await reconnected.wait(packet=>packet.type==='stateFrame'&&packet.base===null,cursor);
  host.send({type:'abandon'});
  await host.wait(packet=>packet.type==='result');
  await reconnected.wait(packet=>packet.type==='result');
  assert.equal(room.status,'ended');
  assert.equal(host.decodeFailures+guest.decodeFailures+reconnected.decodeFailures,0);
});

test('one stalled player does not block a healthy peer',async t=>{
  const {connect}=await fixture(t);
  const host=await connect(),guest=await connect({autoAck:false});
  host.send({type:'create',stage:0,difficulty:'normal',character:'shade'});
  const lobby=await host.wait(packet=>packet.type==='room');
  guest.send({type:'join',code:lobby.room.code,character:'gale'});
  await guest.wait(packet=>packet.type==='room'&&packet.room.players.length===2);
  host.send({type:'ready',ready:true});guest.send({type:'ready',ready:true});
  await host.wait(packet=>packet.type==='room'&&packet.room.players.length===2&&packet.room.players.every(player=>player.ready));
  host.send({type:'start'});
  await until(()=>host.states.length>=8,'healthy peer keeps receiving snapshots');
  assert.equal(guest.states.length,4);
  assert.equal(host.decodeFailures+guest.decodeFailures,0);
});

test('legacy full-state and delta-v1 clients remain playable',async t=>{
  const {startSingle}=await fixture(t);
  for(const protocol of ['legacy','delta-v1']){
    const client=await startSingle({protocol});
    await until(()=>client.states.length>=3,`${protocol} ongoing state`);
    assert.equal(client.decodeFailures,0);
    client.send({type:'abandon'});
    await client.wait(packet=>packet.type==='result');
  }
});

test('server rejects early skill choices and accepts them once the authoritative deadline passes',async t=>{
 const {service,startSingle}=await fixture(t),client=await startSingle();
 const room=[...service.rooms.values()][0],player=room.game.players.find(p=>p.id===client.id);
 player.choices=[{id:'perk:power',kind:'perk'}];player.choicesReadyAt=Date.now()+1999;
 client.send({type:'choose',choiceId:'perk:power'});
 const rejected=await client.wait(packet=>packet.type==='error'&&/等待2秒/.test(packet.message));assert.ok(rejected);
 assert.equal(player.power,1);assert.equal(player.choices.length,1,'an early network request does not consume the offer');
 player.choicesReadyAt=Date.now()-1;
 client.send({type:'choose',choiceId:'perk:power'});
 await until(()=>player.choices.length===0,'server accepts choice after deadline');
 assert.ok(player.power>1,'accepted choice applies its effect');
});

test('transport drops disposable snapshots while writes are pending, but keeps control messages',()=>{
  const callbacks=[],sent=[],metrics={skippedSnapshots:0,slowDisconnects:0,statePackets:0,stateBytes:0};
  const ws={readyState:WebSocket.OPEN,bufferedAmount:0,terminate(){this.readyState=WebSocket.CLOSED;},send(payload,options,callback){sent.push(payload);callbacks.push(callback);}};
  assert.equal(sendPacket(ws,'first',{volatile:true,now:0,metrics}),true);
  assert.equal(sendPacket(ws,'obsolete',{volatile:true,now:1,metrics}),false);
  assert.equal(sendPacket(ws,'pause',{metrics}),true);
  callbacks[0]();
  assert.equal(sendPacket(ws,'latest',{volatile:true,now:2,metrics}),true);
  assert.deepEqual(sent,['first','pause','latest']);
  callbacks.at(-1)();ws.bufferedAmount=1;
  assert.equal(sendPacket(ws,'blocked',{volatile:true,now:3,metrics}),false);
  assert.equal(sendPacket(ws,'timeout',{volatile:true,now:3+NETWORK_LIMITS.slowTimeoutMs,metrics}),false);
  assert.equal(ws.readyState,WebSocket.CLOSED);
  assert.equal(metrics.slowDisconnects,1);
});

test('remote ACK timeouts and hard buffer limits still terminate stalled connections',()=>{
  const ws={readyState:WebSocket.OPEN,bufferedAmount:0,stateEncoder:{version:2},pendingStates:new Map([[1,100],[2,150],[3,200],[4,250]]),terminate(){this.readyState=WebSocket.CLOSED;},send(payload,options,callback){callback();}};
  const metrics={skippedSnapshots:0,slowDisconnects:0,statePackets:0,stateBytes:0};
  assert.equal(sendPacket(ws,'obsolete',{volatile:true,now:300,metrics}),false);
  assert.equal(sendPacket(ws,'pause',{now:300,metrics}),true,'control still bypasses the disposable delivery window');
  assert.equal(sendPacket(ws,'stalled',{volatile:true,now:100+NETWORK_LIMITS.slowTimeoutMs,metrics}),false);
  assert.equal(ws.readyState,WebSocket.CLOSED);assert.equal(metrics.slowDisconnects,1);
  ws.readyState=WebSocket.OPEN;ws.bufferedAmount=NETWORK_LIMITS.hardBufferedBytes+1;
  assert.equal(sendPacket(ws,'unsafe queue',{now:300,metrics}),false);
  assert.equal(ws.readyState,WebSocket.CLOSED);assert.equal(metrics.slowDisconnects,2);
});
