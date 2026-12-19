// Read-only probe for an extracted app directory. Its only IPC is stdin/stdout.
import {readFileSync,existsSync} from 'node:fs';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {Server} from 'node:net';
import {createInterface} from 'node:readline';
import assert from 'node:assert/strict';
const host='127.0.0.1';
const root=resolve(process.argv[2]);
const mode=process.argv[3];
const meta=JSON.parse(readFileSync(resolve(root,'package.json'),'utf8'));
assert.ok(mode===meta.seasonsBuild && ['demo','dev'].includes(mode));
const listen=Server.prototype.listen;
Server.prototype.listen=function(port,addr,...rest){
  assert.equal(port,0);assert.equal(addr,host);
  return listen.call(this,port,addr,...rest);
};
const {createService}=await import(pathToFileURL(resolve(root,'server.js')));
const dataFile=resolve('isolated/profiles.json');
const key=process.env.S30_KEY;
delete process.env.S30_KEY;
const service=createService({host,port:0,buildMode:mode,dataFile,runtimeFile:resolve('isolated/runtime.json'),directorToken:key});
const {address,port}=await service.listen(0,host);
assert.equal(address,host);
assert.equal(service.buildMode,mode);
const reply=obj=>process.stdout.write(JSON.stringify(obj)+'\n');
function totals(){
 const ps=Object.values(service.profiles);
 const sum=k=>ps.reduce((n,p)=>n+Number(p[k]||0),0);
 return {count:ps.length,coins:sum('coins'),experience:sum('experience'),runes:sum('runes'),onDisk:existsSync(dataFile)};
}
reply({address,port,mode,version:meta.version,profiles:totals()});
const lines=createInterface({input:process.stdin,terminal:false});
lines.on('line',line=>{
 if(line!=='probe')return;
 const r=[...service.rooms.values()].find(r=>r.status==='playing');
 const g=r?.game;
 reply({profiles:totals(),network:service.networkMetrics,rss:process.memoryUsage().rss,
  simulation:g?{preset:g.preset,time:+g.time.toFixed(3),limit:g.rules.duration,bosses:g.rules.bossCount,
    enemies:g.enemies.length,shots:g.projectiles.length,effects:g.effects.length,zones:g.zones.length,
    actors:g.players.map(p=>[p.character,Math.round(p.x),Math.round(p.y),p.isBot===true]),
    aliveBoss:g.enemies.filter(e=>e.isShowcaseBoss&&e.hp>0).length,teamCue:!!g.teamCue}:null});
});
lines.once('close',async()=>{await service.close();process.exit(0)});
