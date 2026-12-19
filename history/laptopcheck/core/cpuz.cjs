'use strict';
const path=require('node:path');const {executeJob}=require('./supervisor.cjs');const {readJson}=require('./persistence.cjs');
const script=name=>path.join(__dirname,name).replace('app.asar','app.asar.unpacked');const ps=()=>path.join(process.env.WINDIR|| process.env.SystemRoot,'System32','WindowsPowerShell','v1.0','powershell.exe');
async function benchmark(tool,directory,signal){
 const fs=require('node:fs'),os=require('node:os'),runtime=fs.mkdtempSync(path.join(os.tmpdir(),'LaptopCheck-cpuz-control-')),output=path.join(runtime,'result.json');let result;
 try{result=await executeJob([{name:'cpuz',exe:ps(),cwd:runtime,args:['-NoLogo','-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',script('cpuz-bench.ps1'),'-Exe',tool.path,'-Output',output,'-TimeoutSeconds','150']}],{directory:runtime,signal,maxSeconds:165,mode:'completion'});}finally{await require('./mirror.cjs').mirrorLogs(runtime,directory);}
 if(result.cancelled||signal?.aborted){const error=new Error(result.cleanupVerified?'测试已停止，已核验CPU-Z退出':'停止请求已发送，但CPU-Z退出未能核验');error.name='AbortError';error.cleanupVerified=result.cleanupVerified;throw error;}
 const data=fs.existsSync(output)?readJson(output):{};if(!result.success||!Number.isFinite(data.single)||!Number.isFinite(data.multi)||data.single<=0||data.multi<=0)throw Error(data.error||result.reason||'本次CPU-Z没有有效成绩');
 if(data.completionEvidence?.rawReport){data.completionEvidence.originalRawReport=data.completionEvidence.rawReport;data.completionEvidence.rawReport=path.join(directory,path.basename(data.completionEvidence.rawReport));}return {...data,cleanupVerified:result.cleanupVerified,runtimeDirectory:runtime};
}
async function hardwareReport(tool,directory,signal){const result=await executeJob([{name:'cpuz-hardware',exe:ps(),cwd:directory,args:['-NoLogo','-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',script('cpuz-hardware.ps1'),'-Exe',tool.path,'-Directory',directory]}],{directory,signal,maxSeconds:70,mode:'completion'});if(!result.success)throw Error(result.reason);return path.join(directory,'cpuz-hardware.json');}
module.exports={benchmark,hardwareReport};
