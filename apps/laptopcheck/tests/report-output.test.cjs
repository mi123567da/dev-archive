'use strict';
const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {Engine}=require('../core/engine.cjs');
test('报告每次生成独立图片，保留旧图，档案指向实际新文件且不改实测数据',async t=>{
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'lc-report-output-'));
 const writes=[];
 const engine=new Engine(root,{image:async(html,png)=>{assert.notEqual(path.basename(png),'customer-report.png');assert.equal(fs.existsSync(png),false);fs.writeFileSync(png,'rendered image');writes.push(png);return png;}});
 t.after(()=>{engine.archive.close();fs.rmSync(root,{recursive:true,force:true});});
 const directory=path.join(engine.dataRoot,'Devices','fixture','Records','fixture-record');
 fs.mkdirSync(directory,{recursive:true});fs.writeFileSync(path.join(directory,'customer-report.png'),'previous image');
 const r={id:'fixture-record',deviceId:'fixture',sessionId:'fixture',directory,kind:'before',startedAt:'2026-10-14T12:00:00+08:00',status:'complete',protocol:{schema:2,workflow:'cpu-gpu'},hardware:{system:{model:'fixture'},cpu:{model:'fixture'}},runs:[],samples:[],cpuSamples:[],fps:[],stages:[],environment:{},validity:{status:'不完整'}};
 engine.archive.save(r);const original=JSON.stringify(r.runs);
 for(let i=0;i<2;i++){const result=await engine.generateReport(r.id),saved=engine.archive.get(r.id);assert.equal(path.join(directory,saved.customerReport.file),result.customerImage);assert.equal(fs.readFileSync(result.customerImage,'utf8'),'rendered image');assert.equal(JSON.stringify(saved.runs),original);}
 assert.equal(new Set(writes).size,2);assert.equal(fs.readFileSync(path.join(directory,'customer-report.png'),'utf8'),'previous image');
});
