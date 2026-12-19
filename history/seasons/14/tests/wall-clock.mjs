// A real-time counterpart to seats.mjs, with no replacement of clocks or intervals.
import {createService} from '../source/app/server.js';
import {once} from 'node:events';
import {mkdtempSync,rmdirSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import {createRequire} from 'node:module';
import {setTimeout as delay} from 'node:timers/promises';
const {WebSocket}=createRequire(new URL('../source/app/package.json',import.meta.url))('ws');
const host='127.0.0.1',work=mkdtempSync(fileURLToPath(new URL('../.clock-',import.meta.url)));
const service=createService({buildMode:'demo',dataFile:join(work,'empty.json')});
const stats={realClock:true,localOnly:true},sockets=[];
function need(ok,code){if(!ok)throw new Error('check-'+code);}
try {
  const bound=await service.listen(0,host);
  need(bound.address===host,'loopback');
  async function connect(identity){
    const ws=new WebSocket('ws://'+host+':'+bound.port+'/ws',{perMessageDeflate:false});
    sockets.push(ws);
    const queue=[],results=[],seconds=[];
    ws.on('message',raw=>{
      const m=JSON.parse(raw);
      if(m.type==='result')results.push(m.result.settlement);
      if(m.type==='state'&&m.state.pauseReason==='disconnected')seconds.push(m.state.reconnectRemaining);
      if(m.type!=='state')queue.push(m);
    });
    await once(ws,'open');
    const send=(type,fields={})=>ws.send(JSON.stringify({type,...fields}));
    async function recv(test,ms=5000){
      const signal=AbortSignal.timeout(ms);
      for(;;){
        const i=queue.findIndex(test);
        if(i!==-1)return queue.splice(i,1)[0];
        await once(ws,'message',{signal});
      }
    }
    send('hello',{token:identity});
    const welcome=await recv(m=>m.type==='welcome');
    return {ws,send,recv,welcome,results,seconds};
  }
  const a=await connect(),b=await connect();
  a.send('create',{stage:0,difficulty:'normal',character:'shade',preset:'standard',aiCompanion:false});
  const {room}=await a.recv(m=>m.type==='room');
  b.send('join',{character:'bloom',code:room.code});
  await b.recv(m=>m.type==='room');
  for(const c of [a,b])c.send('ready',{ready:true});
  await a.recv(m=>m.room?.players.length===2&&m.room.players.every(p=>p.ready));
  a.send('start');
  await a.recv(m=>m.room?.status==='playing');
  const current=service.rooms.get(room.code);
  b.ws.close();
  await a.recv(m=>m.room?.players.some(p=>!p.connected));
  const lossAt=current.disconnectedAt;
  const first=await a.recv(m=>m.type==='result',105000);
  stats.durationMs=current.endedAt-lossAt;
  stats.settlement=first.result.settlement;
  stats.pauseSnapshots=a.seconds.length;
  stats.first=a.seconds[0];stats.last=a.seconds.at(-1);
  stats.nonIncreasing=a.seconds.every((n,i)=>n>0&&n<=90&&(!i||n<=a.seconds[i-1]));
  const c=await connect(b.welcome.token);
  await c.recv(m=>m.type==='result');
  stats.endedOnReturn=!c.welcome.activeRoomCode&&c.welcome.playerId===b.welcome.playerId;
  await delay(1100);
  stats.hostResults=a.results.length;stats.guestResults=c.results.length;
  need(stats.durationMs>=90000&&stats.durationMs<95000,'time');
  need(stats.first===90&&stats.nonIncreasing&&stats.last===1,'remaining');
  need(stats.settlement==='abandoned'&&stats.endedOnReturn&&stats.hostResults===1&&stats.guestResults===1,'result');
  stats.pass=true;
}catch(error){
  stats.pass=false;stats.issue=/^check-[a-z]+$/.test(error.message)?error.message:error.name;process.exitCode=1;
}finally{
  for(const ws of sockets)ws.terminate();
  await service.close();
  rmdirSync(work);
}
console.log(JSON.stringify(stats,null,2));
