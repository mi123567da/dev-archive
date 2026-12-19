'use strict';
const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const {BackgroundManager,classifyProcess,identity,scanProcesses}=require('../core/background.cjs');
const {spawn}=require('node:child_process');
function entry(overrides={}){return {pid:45678,startTime:'10000000',path:(process.env.SystemDrive + '\\Apps\\chat\\WeChat.exe'),name:'WeChat.exe',sha256:'a'.repeat(64),session:1,ownerSid:'S-1-5-test',sameUser:true,sameSession:true,service:false,servicesKnown:true,critical:false,hasWindow:true,cpuPercent:2,memoryMB:100,gpuPercent:null,...overrides}}
function manager(processes){let latest=processes;const calls=[];const root=fs.mkdtempSync(path.join(os.tmpdir(),'background-safety-test-'));return {calls,set(processes){latest=processes},manager:new BackgroundManager({dataRoot:root,scanProvider:async()=>({processes:latest,load:{cpuPercent:2,processWorkingSetMB:100},warnings:[]}),closeProvider:async selection=>{calls.push(selection);return {results:selection.map(e=>({id:e.id,pid:e.pid,status:'pending',reason:'Save dialog left untouched'}))}}})}}
test('immutable protections override blacklist and known candidate names',()=>{
 const base=entry();const rules={blacklist:[{path:base.path,sha256:base.sha256}]};
 for(const override of [{service:true},{critical:true},{critical:null},{servicesKnown:false},{sameSession:false},{sameUser:false},{path:null},{startTime:null},{sha256:null},{ownerSid:null},{path:(process.env.SystemDrive + '\\Windows\\QQ.exe')},{name:'Codex.exe'},{name:'HWiNFO64.exe'},{name:'MsMpEng.exe'},{name:'Prime95.exe'},{name:'HardwareSensors.exe'}])assert.equal(classifyProcess(entry(override),rules).class,'prohibited',JSON.stringify(override));
 assert.equal(classifyProcess(base,rules,{protectedPids:[base.pid]}).class,'prohibited');
 assert.equal(classifyProcess(base,rules,{protectedPaths:[base.path]}).class,'prohibited');
});
test('unknown apps require review; no window cannot close; wildcard and modified binary rules fail',()=>{
 assert.equal(classifyProcess(entry({name:'MyEditor.exe'})).class,'needconfirm');
 assert.equal(classifyProcess(entry({hasWindow:false})).selectable,false);
 assert.equal(classifyProcess(entry(),{blacklist:[{path:'*',sha256:'*'}]}).class,'candidate');
 assert.equal(classifyProcess(entry(),{blacklist:[{path:entry().path,sha256:'b'.repeat(64)}]}).class,'candidate');
 assert.equal(classifyProcess(entry(),{whitelist:[{path:entry().path,sha256:entry().sha256}],blacklist:[{path:entry().path,sha256:entry().sha256}]}).class,'protected');
});
test('clean requires exact preview token, ids, and first explicit approval',async()=>{
 const ctx=manager([entry()]);const preview=await ctx.manager.scan();const ids=[preview.processes[0].id];
 await assert.rejects(()=>ctx.manager.clean('wrong',ids),/Preview/);
 await assert.rejects(()=>ctx.manager.clean(preview.previewToken,ids),/approval/);
 assert.throws(()=>ctx.manager.approve(preview.previewToken,[45678]),/unknown/);
 ctx.manager.approve(preview.previewToken,ids);
 const audit=await ctx.manager.clean(preview.previewToken,ids);assert.equal(ctx.calls.length,1);assert.equal(audit.pending.length,1);assert.equal(audit.closed.length,0);assert.ok(audit.durationSeconds>=0);
 await assert.rejects(()=>ctx.manager.clean(preview.previewToken,ids),/Preview/);
});
test('PID reuse, changed binary, new service status and app whitelist never receive close',async()=>{
 for(const overrides of [{startTime:'different'},{sha256:'b'.repeat(64)},{path:(process.env.SystemDrive + '\\Another\\WeChat.exe')},{service:true},{critical:true}]){
  const ctx=manager([entry()]);const preview=await ctx.manager.scan();const ids=[preview.processes[0].id];ctx.manager.approve(preview.previewToken,ids);ctx.set([entry(overrides)]);
  const audit=await ctx.manager.clean(preview.previewToken,ids);assert.equal(ctx.calls.length,0);assert.equal(audit.failed.length,1);
 }
});
test('persistent app approval requires exact full path and hash; protected preview cannot approve',async()=>{
 const ctx=manager([entry(),entry({pid:45679,name:'MsMpEng.exe'})]);const preview=await ctx.manager.scan();
 assert.throws(()=>ctx.manager.approve(preview.previewToken,[preview.processes[1].id],true),/protected/);
 const ids=[preview.processes[0].id];ctx.manager.approve(preview.previewToken,ids,true);
 const next=await ctx.manager.scan();assert.equal(next.processes[0].class,'approved');await ctx.manager.clean(next.previewToken,[next.processes[0].id]);assert.equal(ctx.calls.length,1);
 assert.throws(()=>ctx.manager.saveRules({blacklist:[{path:(process.env.SystemDrive + '\\New\\app.exe'),sha256:'c'.repeat(64)}]}),/preview approval/);
});
test('identity includes owner, session, start time and executable hash',()=>{
 for(const changes of [{ownerSid:'another'},{session:2},{startTime:'new'},{sha256:'b'.repeat(64)}])assert.notEqual(identity(entry()),identity(entry(changes)));
});
test('real Windows preview reports measured CPU and protects application process', {skip:process.platform!=='win32'},async()=>{
 const raw=await scanProcesses();assert.ok(raw.processes.length>0);assert.ok(raw.sampleSeconds>=.5);const self=raw.processes.find(e=>e.pid===process.pid);assert.ok(self);assert.equal(self.sameUser,true);assert.equal(self.sameSession,true);assert.match(self.sha256,/^[a-f0-9]{64}$/);assert.ok(self.cpuPercent===null||Number.isFinite(self.cpuPercent));assert.ok(self.memoryMB>0);assert.ok(self.gpuPercent===null||Number.isFinite(self.gpuPercent));assert.equal(classifyProcess(self,{}, {protectedPids:[process.pid]}).class,'prohibited');
});
test('real disposable GUI closes gracefully only after exact preview approval',{skip:process.platform!=='win32'},async()=>{
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'disposable-background-gui-'));const source=path.join(root,'fixture.cs'),exe=path.join(root,'DisposableCleanupFixture.exe');
 fs.writeFileSync(source,'using System;using System.Windows.Forms;class Fixture{[STAThread]static void Main(){var f=new Form{Text="Disposable cleanup verification",ShowInTaskbar=true,WindowState=FormWindowState.Minimized};var t=new Timer{Interval=60000};t.Tick+=(s,e)=>f.Close();t.Start();Application.Run(f);}}');
 const compiler=path.join(process.env.WINDIR,'Microsoft.NET','Framework64','v4.0.30319','csc.exe');
 await new Promise((resolve,reject)=>{const c=spawn(compiler,['/nologo','/target:winexe',`/out:${exe}`,'/reference:System.Windows.Forms.dll',source],{windowsHide:true,stdio:'pipe'});let error='';c.stdout.on('data',d=>error+=d);c.stderr.on('data',d=>error+=d);c.once('error',reject);c.once('close',code=>code===0?resolve():reject(new Error(error)))});
 const fixture=spawn(exe,[],{windowsHide:true,stdio:'ignore'});const exited=new Promise((resolve,reject)=>{fixture.once('error',reject);fixture.once('close',resolve)});
 const manager=new BackgroundManager({dataRoot:root});const preview=await manager.scan();const app=preview.processes.find(p=>p.pid===fixture.pid);assert.ok(app);assert.equal(app.selectable,true,JSON.stringify(app));assert.equal(app.class,'needconfirm');
 manager.approve(preview.previewToken,[app.id]);const audit=await manager.clean(preview.previewToken,[app.id]);assert.equal(audit.closed.length,1,JSON.stringify(audit));assert.equal(audit.closed[0].pid,fixture.pid);assert.equal(audit.failed.length,0);assert.equal(await exited,0);
});
