'use strict';
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const {spawn}=require('node:child_process');
const {atomicJson}=require('./persistence.cjs');
const prohibitedNames=/^(System|Registry|Idle|csrss|wininit|winlogon|services|lsass|svchost|dwm|explorer|sihost|taskhostw|fontdrvhost|conhost|audiodg|spoolsv|SearchIndexer|MsMpEng|NisSrv|SecurityHealthService|SecurityHealthSystray|smartscreen|Sense|Codex|LaptopCheck|LaptopAutoTest|ProcessSupervisor|HardwareSensors|LibreHardwareMonitor|OpenHardwareMonitor|HWiNFO.*|HWMonitor|CoreTemp|AIDA64|RTSS|MSIAfterburner|prime95|furmark|cpuz.*|CPU-Z|GPU-Z|nvcontainer|nvidia.*|amdrsserv|atiesrxx|atieclxx|igfx.*|Intel.*|ArmouryCrate.*|Corsair.*|iCUE|Razer.*|AVP|Avast.*|Avira.*|McAfee.*|ekrn|360.*|QQPCRTP.*|Huorong.*|Hips.*)(\.exe)?$/i;
const protectedDirectories=/\\(Windows Defender|Windows Security|CrowdStrike|SentinelOne|Sophos|ESET|Bitdefender|Kaspersky Lab|Malwarebytes|Symantec|Trend Micro|Huorong|360safe|Tencent\\QQPCMgr|Codex|LaptopCheck|LaptopAutoTest)\\/i;
const ordinaryNames=/^(QQ|WeChat|Weixin|chrome|msedge|firefox|brave|opera|vivaldi|steam|steamwebhelper|EpicGamesLauncher|Battle\.net|Thunder|aria2c|IDMan|qBittorrent|uTorrent|BitTorrent)(\.exe)?$/i;
const normalize=file=>String(file||'').replaceAll('/','\\').toLowerCase();
const identity=entry=>crypto.createHash('sha256').update(JSON.stringify([entry.pid,String(entry.startTime||''),normalize(entry.path),entry.sha256||'',entry.session,entry.ownerSid])).digest('hex');
function boundRule(entry,rules){return (Array.isArray(rules)?rules:[]).some(rule=>typeof rule?.path==='string'&&normalize(rule.path)===normalize(entry.path)&&typeof rule.sha256==='string'&&rule.sha256.toLowerCase()===String(entry.sha256).toLowerCase());}
function classifyProcess(entry,rules={},options={}){
 const blocked=reason=>({class:'prohibited',reason,selectable:false});
 const windowsDirectory=normalize(options.windowsDirectory||process.env.WINDIR|| process.env.SystemRoot);
 if(!entry.path||!entry.startTime||!entry.sha256||!entry.ownerSid)return blocked('Executable identity or owner is unavailable');
 if(entry.servicesKnown!==true)return blocked('Service inventory unavailable');
 if(entry.service)return blocked('Windows service process');
 if(entry.critical!==false)return blocked('Critical, inaccessible or protected process');
 if(entry.sameUser!==true||entry.sameSession!==true)return blocked('Outside the current user interactive session');
 if(prohibitedNames.test(entry.name)||protectedDirectories.test(normalize(entry.path))||normalize(entry.path).startsWith(windowsDirectory+'\\'))return blocked('Windows, security, hardware monitoring or test infrastructure');
 if((options.protectedPids||[]).includes(entry.pid)||(options.protectedPaths||[]).some(file=>normalize(file)===normalize(entry.path)))return blocked('Protected application or owned tool');
 if(boundRule(entry,rules.whitelist))return {class:'protected',reason:'User protected this exact executable',selectable:false};
 if(!entry.hasWindow)return {class:'needconfirm',reason:'No interactive window; graceful cleanup unavailable',selectable:false};
 if(boundRule(entry,rules.blacklist))return {class:'approved',reason:'Previously authorized exact executable and SHA256',selectable:true};
 if(ordinaryNames.test(entry.name))return {class:'candidate',reason:'Ordinary interactive app; first close requires explicit preview approval',selectable:true};
 return {class:'needconfirm',reason:'Editor, developer, cloud sync or unknown app; review work before authorizing',selectable:true};
}
function runPowerShell(payload){
 if(process.platform!=='win32')return Promise.reject(new Error('Background process management requires Windows'));
 const exe=path.join(process.env.WINDIR|| process.env.SystemRoot,'System32','WindowsPowerShell','v1.0','powershell.exe');
 const encoded=Buffer.from(JSON.stringify(payload),'utf8').toString('base64');
 return new Promise((resolve,reject)=>{
  const child=spawn(exe,['-NoLogo','-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',path.join(__dirname,'background.ps1').replace('app.asar','app.asar.unpacked'),'-PayloadBase64',encoded],{windowsHide:true,stdio:['ignore','pipe','pipe']});
  let stdout='',stderr='';child.stdout.on('data',bytes=>stdout+=bytes.toString('utf8'));child.stderr.on('data',bytes=>stderr+=bytes.toString('utf8'));
  child.once('error',reject);child.once('close',code=>{if(code!==0)return reject(new Error(stderr.trim()||`Process inventory failed (${code})`));try{resolve(JSON.parse(stdout.replace(/^\uFEFF/,'')))}catch(error){reject(new Error(`Invalid process inventory: ${error.message}`))}});
 });
}
async function scanProcesses(options={}){return runPowerShell({action:'scan',options});}
async function closeProcesses(selection,options={}){
 if(!Array.isArray(selection)||selection.some(entry=>!entry.id||!Number.isInteger(entry.pid)||!entry.path||!entry.startTime||!entry.sha256))throw new TypeError('Only complete approved process identities may be submitted');
 return runPowerShell({action:'close',selection,options,timeoutMs:options.timeoutMs??4000});
}
class BackgroundManager{
 constructor(options={}){
  if(typeof options==='string')options={dataRoot:options};
  if(!options.dataRoot)throw new TypeError('dataRoot is required');
  this.dataRoot=path.join(options.dataRoot,'background');this.rulesFile=path.join(this.dataRoot,'rules.json');this.previews=new Map();
  this.options={protectedPids:[process.pid,...(options.protectedPids||[])],protectedPaths:[process.execPath,...(options.protectedPaths||[])],windowsDirectory:options.windowsDirectory};
  this.scanProvider=options.scanProvider||scanProcesses;this.closeProvider=options.closeProvider||closeProcesses;
  this.rules={whitelist:[],blacklist:[]};if(fs.existsSync(this.rulesFile)){try{const rules=JSON.parse(fs.readFileSync(this.rulesFile,'utf8'));this.rules={whitelist:Array.isArray(rules.whitelist)?rules.whitelist:[],blacklist:Array.isArray(rules.blacklist)?rules.blacklist:[]}}catch{throw new Error('Background rules are unreadable; cleanup disabled')}}
 }
 async scan(options={}){
  const protection={...this.options,protectedPids:[...this.options.protectedPids,...(options.protectedPids||[])],protectedPaths:[...this.options.protectedPaths,...(options.protectedPaths||[])]};
  const raw=await this.scanProvider(protection);const processes=raw.processes.map(entry=>({...entry,...classifyProcess(entry,this.rules,protection),id:identity(entry),identityDigest:identity(entry)}));
  const preview={...raw,processes,previewToken:crypto.randomUUID(),createdAt:new Date().toISOString(),approvedIds:[],protection};
  this.previews.set(preview.previewToken,preview);for(const [token,prior] of this.previews)if(Date.now()-Date.parse(prior.createdAt)>10*60*1000)this.previews.delete(token);
  atomicJson(path.join(this.dataRoot,'previews',`${preview.previewToken}.json`),preview);return preview;
 }
 selection(token,ids){
  const preview=this.previews.get(token);if(!preview||Date.now()-Date.parse(preview.createdAt)>10*60*1000)throw new Error('Preview missing or expired; scan again');
  if(!Array.isArray(ids)||!ids.length||new Set(ids).size!==ids.length)throw new TypeError('Select unique preview identity ids');
  const entries=ids.map(id=>preview.processes.find(entry=>entry.id===id));if(entries.some(entry=>!entry||!entry.selectable))throw new Error('Selection includes an unknown or immutable protected process');
  return {preview,entries};
 }
 approve(token,ids,saveRules=false){
  const {preview,entries}=this.selection(token,ids);preview.approvedIds=[...new Set([...preview.approvedIds,...ids])];
  if(saveRules){for(const entry of entries){if(!boundRule(entry,this.rules.blacklist))this.rules.blacklist.push({path:entry.path,sha256:entry.sha256,name:entry.name,authorizedAt:new Date().toISOString()})}atomicJson(this.rulesFile,this.rules)}
  atomicJson(path.join(this.dataRoot,'previews',`${preview.previewToken}.json`),preview);return {previewToken:token,approvedIds:preview.approvedIds,saved:Boolean(saveRules)};
 }
 saveRules(rules){
  for(const list of [rules.whitelist||[],rules.blacklist||[]])if(!Array.isArray(list)||list.some(rule=>!rule.path||!path.win32.isAbsolute(rule.path)||!/^[a-f0-9]{64}$/i.test(rule.sha256||'')))throw new TypeError('Rules require exact executable full path and SHA256');
  // New close rules must go through an explicit preview approval.
  if((rules.blacklist||[]).some(rule=>!this.rules.blacklist.some(prior=>normalize(prior.path)===normalize(rule.path)&&prior.sha256===rule.sha256)))throw new Error('New close rules require preview approval');
  this.rules={whitelist:rules.whitelist||[],blacklist:rules.blacklist||[]};atomicJson(this.rulesFile,this.rules);return this.rules;
 }
 async clean(token,ids){
  const {preview,entries}=this.selection(token,ids);if(entries.some(entry=>!preview.approvedIds.includes(entry.id)&&!boundRule(entry,this.rules.blacklist)))throw new Error('Explicit approval is required for each selected executable');
  this.previews.delete(token); // One preview authorizes at most one cleanup action, including concurrent IPC calls.
  const startedAt=new Date().toISOString(),start=process.hrtime.bigint();const fresh=await this.scanProvider(preview.protection);const failed=[],valid=[];
  for(const entry of entries){const current=fresh.processes.find(item=>item.pid===entry.pid);if(!current||identity(current)!==entry.id||!classifyProcess(current,this.rules,preview.protection).selectable){failed.push({id:entry.id,pid:entry.pid,status:'failed',reason:'Process identity or protection changed; no close sent'})}else valid.push({...current,id:entry.id})}
  let results=[];if(valid.length){try{results=(await this.closeProvider(valid,preview.protection)).results}catch(error){results=valid.map(entry=>({id:entry.id,pid:entry.pid,status:'failed',reason:error.message}))}}
  const after=await this.scanProvider(preview.protection).catch(error=>({processes:[],load:null,warnings:[`After-cleanup inventory unavailable: ${error.message}`]}));const stillRunningHighLoad=after.processes.filter(entry=>entries.some(prior=>prior.id===identity(entry))&&((entry.cpuPercent??0)>=5||(entry.memoryMB??0)>=512||(entry.gpuPercent??0)>=5)).map(entry=>({...entry,id:identity(entry)}));
  const audit={id:crypto.randomUUID(),previewToken:token,startedAt,endedAt:new Date().toISOString(),timezone:Intl.DateTimeFormat().resolvedOptions().timeZone,durationSeconds:Number(process.hrtime.bigint()-start)/1e9,before:fresh.load,after:after.load,afterWarnings:after.warnings||[],closed:results.filter(item=>['closed','alreadyExited'].includes(item.status)),pending:results.filter(item=>item.status==='pending'),failed:[...failed,...results.filter(item=>item.status==='failed')],results:[...failed,...results],stillRunningHighLoad};
  atomicJson(path.join(this.dataRoot,'audits',`${audit.id}.json`),audit);this.previews.delete(token);return audit;
 }
}
module.exports={BackgroundManager,scanProcesses,classifyProcess,closeProcesses,identity};
