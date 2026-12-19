import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {WebSocket} from 'ws';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const {publicUrl}=JSON.parse(fs.readFileSync(path.join(root,'data','runtime.json'),'utf8'));
if(!publicUrl)throw new Error('先启动互联网联机');
const sockets=[];
async function client(base){
  const ws=new WebSocket(base.replace(/^http/,'ws')+'/ws',{origin:base}),queue=[],waiters=[];sockets.push(ws);
  ws.on('message',b=>{const m=JSON.parse(b);const index=waiters.findIndex(x=>x.match(m));if(index<0)queue.push(m);else{const w=waiters.splice(index,1)[0];clearTimeout(w.timer);w.resolve(m);}});
  await new Promise((resolve,reject)=>{ws.once('open',resolve);ws.once('error',reject);});
  const take=(type,predicate=()=>true)=>new Promise((resolve,reject)=>{const match=m=>m.type===type&&predicate(m),index=queue.findIndex(match);if(index>=0)return resolve(queue.splice(index,1)[0]);const w={match,resolve,timer:setTimeout(()=>reject(new Error(`超时: ${type}`)),20000)};waiters.push(w);});
  const send=m=>ws.send(JSON.stringify(m));send({type:'hello',name:'联网验证'});const hello=await take('welcome');return{take,send,id:hello.playerId};
}
try{
  const health=await (await fetch(publicUrl+'/api/health',{signal:AbortSignal.timeout(30000)})).json();
  if(!health.ok)throw new Error('公网HTTP未就绪');
  const a=await client('http://localhost:3210'),b=await client(publicUrl);
  a.send({type:'create',stage:0,difficulty:'normal',character:'shade'});
  const room=(await a.take('room')).room;
  b.send({type:'join',code:room.code,character:'bloom'});await b.take('room',m=>m.room.players.length===2);
  a.send({type:'ready',ready:true});b.send({type:'ready',ready:true});await a.take('room',m=>m.room.players.length===2&&m.room.players.every(p=>p.ready));
  a.send({type:'start'});const initial=(await b.take('state')).state.players.find(p=>p.id===a.id);
  a.send({type:'input',x:1,y:0,dash:false});
  const moved=(await b.take('state',m=>m.state.players.find(p=>p.id===a.id).x>initial.x+20)).state;
  b.send({type:'input',x:0,y:1,dash:false});
  await a.take('state',m=>m.state.players.find(p=>p.id===b.id).y>moved.players.find(p=>p.id===b.id).y+20);
  console.log(JSON.stringify({publicUrl,http:true,webSocket:true,twoWayMovement:true,players:moved.players.length},null,2));
  a.send({type:'leave'});await a.take('left');
}finally{for(const ws of sockets)ws.close();}
