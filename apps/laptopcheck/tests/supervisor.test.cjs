'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');
const { executeJob } = require('../core/supervisor.cjs');
const windows = process.platform === 'win32';
function dir() { return fs.mkdtempSync(path.join(os.tmpdir(), 'laptop-supervisor-test-')); }
function command(name = 'Prime95', script = 'setInterval(()=>{},1000)') { return { name, exe: process.execPath, args: ['-e', script], cwd: process.cwd() }; }
function alive(pid) { try { process.kill(pid, 0); return true; } catch { return false; } }
async function until(predicate, milliseconds = 10000) { const end = Date.now()+milliseconds; while(Date.now()<end) { if(predicate()) return; await new Promise(r=>setTimeout(r,40)); } throw new Error('Timed out waiting for verified state'); }

test('completion captures durable stdout/stderr and actual exit', { skip: !windows }, async () => {
 const result = await executeJob([command('report', 'console.log("durable output"); console.error("durable error")')], { directory: dir(), maxSeconds: 10 });
 assert.equal(result.success,true); assert.equal(result.cleanupVerified,true);
 assert.match(fs.readFileSync(result.commands[0].stdoutFile,'utf8'), /durable output/);
 assert.match(fs.readFileSync(result.commands[0].stderrFile,'utf8'), /durable error/);
 assert.equal(result.events.find(x=>x.type==='exited').data.code,0);
});
test('duration terminates owned child and descendant only', { skip: !windows }, async () => {
 const directory=dir(); const pidFile=path.join(directory,'descendant.txt');
 const script=`const fs=require('fs'); const c=require('child_process').spawn(process.execPath,['-e','setInterval(()=>{},1000)'],{stdio:'ignore'}); fs.writeFileSync(${JSON.stringify(pidFile)},String(c.pid)); setInterval(()=>{},1000);`;
 const unrelated=spawn(process.execPath,['-e','setInterval(()=>{},1000)'],{stdio:'ignore',windowsHide:true});
 try {
  const result=await executeJob([command('Prime95',script)],{directory,maxSeconds:1,mode:'duration'});
  assert.equal(result.success,true); assert.equal(result.cleanupVerified,true);
  assert.ok(result.elapsedSeconds>=1);
  assert.ok(result.actualSeconds>=1,'reported pressure time must include the final timer tick');
  assert.equal(alive(result.events.find(x=>x.type==='started').data.pid),false);
  assert.equal(alive(Number(fs.readFileSync(pidFile,'utf8'))),false);
  assert.equal(alive(unrelated.pid),true);
 } finally { unrelated.kill(); }
});
test('abort stops owned job with cancelled terminal event', { skip: !windows }, async () => {
 const controller=new AbortController();
 const result=await executeJob([command()],{directory:dir(),maxSeconds:30,mode:'duration',signal:controller.signal,onEvent(event){if(event.type==='started') controller.abort();}});
 assert.equal(result.cancelled,true); assert.equal(result.success,false); assert.equal(result.cleanupVerified,true);
 assert.equal(alive(result.events.find(x=>x.type==='started').data.pid),false);
});
test('premature duration exit fails and cleans surviving peer', { skip: !windows }, async () => {
 const result=await executeJob([command(),command('FurMark','process.exit(0)')],{directory:dir(),maxSeconds:8,mode:'duration'});
 assert.equal(result.success,false); assert.equal(result.code,1); assert.match(result.reason,/Premature exit/); assert.equal(result.cleanupVerified,true);
 for(const event of result.events.filter(x=>x.type==='started')) assert.equal(alive(event.data.pid),false);
});
test('FurMark exit before the target fails even in the final three seconds', { skip: !windows }, async () => {
 const result=await executeJob([command(),command('FurMark','setTimeout(()=>process.exit(0),1300)')],{directory:dir(),maxSeconds:4,mode:'duration'});
 assert.equal(result.success,false); assert.match(result.reason,/Premature exit/); assert.equal(result.cleanupVerified,true);
});
test('completion timeout returns failure after verified cleanup', { skip: !windows }, async () => {
 const result=await executeJob([command('sensor')],{directory:dir(),maxSeconds:.4});
 assert.equal(result.success,false); assert.match(result.reason,/timeout/); assert.equal(result.cleanupVerified,true);
});
test('owner death cleans job descendants without owner cooperation', { skip: !windows }, async () => {
 const directory=dir(); const pidFile=path.join(directory,'pids.json');
 const script=`const fs=require('fs'); const c=require('child_process').spawn(process.execPath,['-e','setInterval(()=>{},1000)'],{stdio:'ignore'}); fs.writeFileSync(${JSON.stringify(pidFile)},JSON.stringify([process.pid,c.pid])); setInterval(()=>{},1000);`;
 const wrapper=path.resolve(__dirname,'../core/supervisor.cjs');
 const ownerScript=`require(${JSON.stringify(wrapper)}).executeJob([${JSON.stringify(command('Prime95',script))}],{directory:${JSON.stringify(directory)},maxSeconds:60,mode:'duration'}); setInterval(()=>{},1000);`;
 const owner=spawn(process.execPath,['-e',ownerScript],{stdio:'ignore',windowsHide:true});
 try {
  await until(()=>fs.existsSync(pidFile)); const pids=JSON.parse(fs.readFileSync(pidFile,'utf8'));
  owner.kill();
  await until(()=>pids.every(pid=>!alive(pid)));
  const eventFile=fs.readdirSync(directory).find(file=>file.endsWith('.events.jsonl'));
  await until(()=>fs.readFileSync(path.join(directory,eventFile),'utf8').includes('cancelled'));
  const terminal=JSON.parse(fs.readFileSync(path.join(directory,eventFile),'utf8').trim().split('\n').at(-1));
  assert.equal(terminal.type,'cancelled'); assert.equal(terminal.data.cleanupVerified,true);
 } finally { if(alive(owner.pid)) owner.kill(); }
});

test('emergency stop verifies both owned jobs and descendants while preserving an unrelated process', { skip: !windows }, async () => {
 const {stopOwnedJobs,ownedLoadCount}=require('../core/supervisor.cjs'),directory=dir(),pidFile=path.join(directory,'child.txt'),peerFile=path.join(directory,'peer.txt');
 const unrelated=spawn(process.execPath,['-e','setInterval(()=>{},1000)'],{stdio:'ignore',windowsHide:true});
 const script=`const fs=require('fs');const c=require('child_process').spawn(process.execPath,['-e','setInterval(()=>{},1000)'],{stdio:'ignore'});fs.writeFileSync(${JSON.stringify(pidFile)},String(c.pid));setInterval(()=>{},1000);`;
 const first=executeJob([command('prime95',script)],{directory,maxSeconds:60,mode:'duration'}),second=executeJob([command('furmark',`require('fs').writeFileSync(${JSON.stringify(peerFile)},String(process.pid));setInterval(()=>{},1000);`)],{directory,maxSeconds:60,mode:'duration'});
 try{await until(()=>fs.existsSync(pidFile)&&fs.existsSync(peerFile));assert.equal(ownedLoadCount(),2);const stopped=await stopOwnedJobs();const results=await Promise.all([first,second]);assert.equal(stopped.verified,true);assert.equal(stopped.jobs.length,2);assert.ok(stopped.durationSeconds<2,'native exits must be verified promptly');assert.equal(ownedLoadCount(),0);assert.ok(results.every(r=>r.cancelled&&r.cleanupVerified));assert.equal(alive(Number(fs.readFileSync(pidFile,'utf8'))),false);assert.equal(alive(Number(fs.readFileSync(peerFile,'utf8'))),false);assert.equal(alive(unrelated.pid),true);}finally{await stopOwnedJobs();await Promise.all([first,second]);unrelated.kill();}
});
