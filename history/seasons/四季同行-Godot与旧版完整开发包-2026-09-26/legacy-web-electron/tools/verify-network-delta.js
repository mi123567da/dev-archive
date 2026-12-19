import fs from 'node:fs';import os from 'node:os';import path from 'node:path';import assert from 'node:assert/strict';import {WebSocket} from 'ws';
import {createService} from '../server.js';import {spawnEnemy} from '../game.js';import {syncPets} from '../pets.js';import {StateDecoder} from '../public/state-codec.js';
const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-delta-')),service=createService({dataFile:path.join(tmp,'profiles.json')}),peers=[];
const wait=ms=>new Promise(r=>setTimeout(r,ms));
async function until(fn){for(let i=0;i<300;i++){if(fn())return;await wait(20);}throw Error('Timed out');}
async function peer(url,delta,token){const ws=new WebSocket(url),decoder=new StateDecoder(),p={ws,frames:0,failures:0,raw:0,full:0};peers.push(p);p.send=m=>ws.send(JSON.stringify(m));
 ws.on('message',raw=>{const m=JSON.parse(raw);if(m.type==='welcome')p.welcome=m;if(m.type==='room')p.room=m.room;
  if(m.type==='state'||m.type==='stateFrame'){p.frames++;p.raw+=raw.length;if(m.type==='stateFrame'){if(m.deliveryId)p.send({type:'stateAck',deliveryId:m.deliveryId});if(m.base===null)p.full++;p.state=decoder.decode(m);if(!p.state)p.failures++;}else p.state=m.state;}
 });await new Promise((resolve,reject)=>{ws.once('open',resolve);ws.once('error',reject);});p.send({type:'hello',name:'网络验证',stateProtocol:delta?'delta-v2':undefined,token});await until(()=>p.welcome);return p;}
try{
 const addr=await service.listen(0),url=`ws://127.0.0.1:${addr.port}/ws`,a=await peer(url,false),b=await peer(url,true);
 a.send({type:'create',stage:0,difficulty:'normal',character:'gale'});await until(()=>a.room);b.send({type:'join',code:a.room.code,character:'gale'});await until(()=>b.room);
 a.send({type:'ready',ready:true});b.send({type:'ready',ready:true});await until(()=>a.room.players.every(p=>p.ready));a.send({type:'start'});await until(()=>a.state&&b.state);
 const room=service.rooms.get(a.room.code),g=room.game;g.spawnBudget=-10000;
 g.players.forEach((p,i)=>{Object.assign(p,{x:1300+i*150,y:800,maxHp:1e8,hp:1e8,skills:[]});p.petLevels.spirit=1;p.spiritCount=60;syncPets(g,p);});
 for(let i=0;i<240;i++){const e=spawnEnemy(g,i%5?'ranged':'boss');Object.assign(e,{x:500+(i%20)*130,y:350+Math.floor(i/20)*90,hp:1e8,maxHp:1e8});}
 await wait(1000);const initial=peers.map(p=>({wire:p.ws._socket.bytesRead,raw:p.raw,frames:p.frames})),wall=performance.now(),sim=g.elapsed;
 let seq=0;const inputs=setInterval(()=>{seq++;a.send({type:'input',seq,x:Math.sin(seq/16),y:Math.cos(seq/16)});b.send({type:'input',seq,x:Math.cos(seq/16),y:-Math.sin(seq/16)});},50);
 await wait(5000);clearInterval(inputs);const seconds=(performance.now()-wall)/1000,simSeconds=g.elapsed-sim;
 const metrics=peers.map((p,i)=>({wire:p.ws._socket.bytesRead-initial[i].wire,raw:p.raw-initial[i].raw,frames:p.frames-initial[i].frames,decodeFailures:p.failures}));
 assert.equal(b.failures,0);assert.ok(metrics[1].wire<metrics[0].wire*.75,JSON.stringify(metrics));assert.ok(simSeconds>seconds*.9);assert.equal(service.networkMetrics.slowDisconnects,0);
 b.send({type:'stateResync'});const full=b.full;await until(()=>b.full>full);const token=b.welcome.token;await new Promise(resolve=>{b.ws.once('close',resolve);b.ws.close();});
 const resumed=await peer(url,true,token);await until(()=>resumed.state);assert.equal(resumed.full,1);assert.equal(resumed.failures,0);assert.equal(resumed.state.players.length,2);
 const report={enemies:g.enemies.length,pets:g.pets.length,projectiles:g.projectiles.length,seconds,simSeconds,legacy:metrics[0],delta:metrics[1],wireReductionPercent:+(100*(1-metrics[1].wire/metrics[0].wire)).toFixed(1),resyncAndReconnect:true};
 fs.writeFileSync('artifacts/network-delta-optimized.json',JSON.stringify(report,null,2));console.log(JSON.stringify(report,null,2));
}finally{for(const p of peers)p.ws.terminate();await service.close();fs.rmSync(tmp,{recursive:true,force:true});}
