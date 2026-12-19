// Two real WebSocket peers on a per-case loopback service. Time is local to this Node process.
import {once} from 'node:events';
import {mkdtempSync,readdirSync,rmdirSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import {createRequire} from 'node:module';
const baseline=process.argv.includes('--original');
const app=new URL((baseline?'../../../备份-修改前/':'../')+'source/app/',import.meta.url);
const {createService}=await import(new URL('server.js',app));
const {WebSocket}=createRequire(new URL('package.json',app))('ws');
const {StateDecoder}=await import(new URL('public/state-codec.js',app));
const address='127.0.0.1',samples=[];
const real={wall:Date.now,perf:globalThis.performance,interval:globalThis.setInterval};
function check(condition,label){if(!condition)throw new Error('check '+label);}
async function run(label,ms,action,protocol='plain'){
 const tmp=mkdtempSync(fileURLToPath(new URL('../.seat-',import.meta.url)));
 const report={label,ms,protocol};samples.push(report);
 let service,port,tick,mono=1000,epoch=1_999_000_000_000,now=epoch;
 const setTime=elapsed=>{now=epoch+elapsed;};
 const pulse=()=>{mono+=1100;tick();};
 const clients=[];
 async function peer(prior){
  const ws=new WebSocket('ws://'+address+':'+port+'/ws',{perMessageDeflate:false});
  const messages=[],decoder=new StateDecoder(),trace=[];
  let error=null;
  const send=(type,fields={})=>ws.send(JSON.stringify({type,...fields}));
  const closed=once(ws,'close').then(([code])=>code);
  clients.push(ws);
  ws.on('message',raw=>{
   let packet=JSON.parse(raw);
   if(packet.type==='room'&&packet.room.status==='lobby')decoder.reset();
   if(packet.type==='stateFrame'){
    trace.push({seq:packet.seq,base:packet.base});
    const state=decoder.decode(packet);
    if(packet.deliveryId)send('stateAck',{deliveryId:packet.deliveryId});
    if(!state)error='invalid-frame';
    packet={type:'state',state};
   }
   messages.push(packet);
  });
  let mark=0;
  async function wait(type,pred=()=>true){
   const signal=AbortSignal.timeout(2400);
   for(;;){
    if(error)throw Error('check '+error);
    const j=messages.findIndex((p,i)=>i>=mark&&p.type===type&&pred(p));
    if(j!==-1){mark=j+1;return messages[j];}
    try {await once(ws,'message',{signal});}catch{throw Error('check waiting-'+type);}
   }
  }
  const sync=async()=>{send('ping',{sent:1});await wait('pong');};
  await once(ws,'open');
  send('hello',{token:prior?.token,...(protocol==='plain'?{}:{stateProtocol:protocol})});
  const welcome=await wait('welcome');
  const packets=type=>messages.filter(m=>m.type===type);
  return {ws,send,wait,welcome,closed,packets,trace,sync,
   close:async()=>{ws.close();await closed;},last:()=>packets('state').at(-1)?.state};
 }
 try{
  // Intercept only the service's interval registration. Native socket I/O and timers stay live.
  Date.now=()=>now;globalThis.performance={now:()=>mono};
  globalThis.setInterval=(fn,ms)=>{if(ms===8)tick=fn;return undefined;};
  try{service=createService({buildMode:'demo',dataFile:join(tmp,'isolated.json')});}
  finally{globalThis.setInterval=real.interval;}
  const bound=await service.listen(0,address);port=bound.port;
  check(bound.address===address&&tick,'isolated-clock');
  const a=await peer(),b=await peer();
  a.send('create',{difficulty:'normal',stage:0,character:'shade',preset:'standard',aiCompanion:false});
  const code=(await a.wait('room')).room.code;
  b.send('join',{code,character:'bloom'});await b.wait('room');
  const r=service.rooms.get(code);
  async function start(host,guest){
   host.send('ready',{ready:true});guest.send('ready',{ready:true});
   await host.wait('room',m=>m.room.players.length===2&&m.room.players.every(p=>p.ready));
   host.send('start');await host.wait('state');await guest.wait('state');
   check(r.status==='playing','started');
  }
  await start(a,b);
  r.game.time=32;r.game.kills=40;
  for(const player of r.game.players)player.earnedGold=100;
  const history=role=>role.packets('state').map(m=>m.state?.reconnectRemaining).filter(n=>n!==undefined);
  const paid=()=>r.players.map(p=>service.profiles[p.id].experience);
  const returnSeat=async prior=>{
   const c=await peer(prior.welcome);await c.wait('state');await c.sync();
   check(c.welcome.playerId===prior.welcome.playerId&&c.last().players.find(p=>p.id===c.welcome.playerId)?.character==='bloom','same-seat');
   report.active=c.welcome.activeRoomCode===code;
   report.replayed=c.packets('result').length;
   return c;
  };
  if(action==='replace'){
   const c=await returnSeat(b);
   report.closeCode=await b.closed;
   await a.sync();
   check(report.closeCode===4000&&report.active&&r.players.length===2&&r.disconnectedAt===0&&history(a).length===0,'duplicate');
   await c.close();await a.wait('state',m=>m.state.pauseReason==='disconnected');
   check(r.disconnectedAt===epoch,'new-owner-close');
  }else if(action==='resync'){
   a.send('pause',{paused:true});await a.wait('state');
   a.send('stateResync');await a.wait('state');
   a.send('pause',{paused:false});await a.wait('state');
   report.frames=a.trace;
   check(a.trace.at(-2).base===null&&a.trace.at(-1).base===a.trace.at(-2).seq,'full-and-delta');
  }else{
   await b.close();
   await a.wait('state',m=>m.state.pauseReason==='disconnected');
   check(history(a)[0]===90,'initial-countdown');
   if(action==='both'){
    setTime(60000);await a.close();
    setTime(89000);const c=await returnSeat(b);
    report.before=c.last().reconnectRemaining;
    setTime(90000);pulse();await c.sync();
    report.status=r.status;report.results=c.packets('result').length;
    check(report.before===1&&r.status==='ended'&&report.results===1,'both-left');
   }else{
    if(action==='early'){
     setTime(42000);a.send('abandon');await a.wait('result');
    }
    setTime(ms);
    if(action==='tick'||action==='early'){pulse();await a.sync();}
    if(action==='request'){a.send('pause',{paused:true});await a.sync();}
    report.before=r.status;
    report.countdown=history(a);
    const c=await returnSeat(b);
    await a.sync();
    report.peerPauseAfter=a.last().pauseReason;
    report.status=r.status;
    report.results=a.packets('result').length;
    report.experience=paid();
    if(ms<90000){
     check(report.active&&r.status==='playing'&&!report.replayed&&!report.results&&r.disconnectedAt===0,'resume');
     if(action==='tick')check(report.countdown.at(-1)===Math.ceil((90000-ms)/1000),'countdown');
     check(report.peerPauseAfter!=='disconnected','immediate-peer-resume');
     setTime(95000);pulse();await a.sync();
     check(r.status==='playing'&&!a.packets('result').length,'old-timeout');
    }else{
     check(!report.active&&r.status==='ended'&&report.replayed===1&&report.results===1,'timeout');
     check(r.result.settlement==='abandoned'&&report.experience.every(n=>n===6),'paid-once');
     check(action==='hello'||report.before==='ended','expiry-before-event');
     setTime(ms+10000);pulse();a.send('abandon');await a.sync();
     check(a.packets('result').length===1&&paid().every(n=>n===6),'late-attempt');
     a.send('continue',{next:false});await a.wait('room',p=>p.room.status==='lobby');await c.wait('room',p=>p.room.status==='lobby');
     await start(a,c);report.restart=r.settled!==true&&r.status==='playing'&&r.players.length===2;
     check(report.restart,'restart');
    }
    check(report.countdown.every(t=>t>0&&t<=90),'countdown-range');
   }
  }
  report.pass=true;
 }catch(e){report.pass=false;report.issue=/^check [a-z0-9-]+$/.test(e.message)?e.message:e.name;}
 finally{
  Date.now=real.wall;globalThis.performance=real.perf;
  for(const ws of clients)ws.terminate();
  if(service)await service.close();
  check(!readdirSync(tmp).length,'no-writes');rmdirSync(tmp);
 }
}
for(const t of [89000,89999,90000,90001,91000])
 for(const event of ['tick','hello'])await run(event==='tick'?'先走计时器':'先收回房请求',t,event);
await run('边界先收暂停请求',90000,'request');
await run('队友提前结束后再等超时',91000,'early');
await run('重复连接接管',0,'replace');
await run('两人先后断线沿用首个时限',90000,'both');
for(const p of ['delta-v1','delta-v2'])await run('强制全帧后继续增量',0,'resync',p);
const summary={baseline,total:samples.length,passed:samples.filter(c=>c.pass).length,failed:samples.filter(c=>!c.pass).length};
console.log(JSON.stringify({summary,samples},null,2));if(summary.failed)process.exitCode=1;
