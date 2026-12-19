const fs=require('node:fs'),path=require('node:path');const {_electron}=require('playwright');
const {ProgressLog}=require('./core/progress.cjs');const {atomicJson}=require('./core/persistence.cjs');let ownedApp;
(async()=>{
 const root='./LaptopCheck',dataRoot=path.join(root,'Development','integration-'+Date.now()),log=new ProgressLog(root),statusFile=path.join(root,'Development','integration-latest.json');
 const status={startedAt:new Date().toISOString(),dataRoot,diagnostic:true,status:'launching',records:[]};const save=()=>atomicJson(statusFile,status);save();
 const env={...process.env,LAPTOPCHECK_PORTABLE_ROOT:root,LAPTOPCHECK_TEST_DATA:dataRoot};delete env.ELECTRON_RUN_AS_NODE;if(process.env.LAPTOPCHECK_QA_STORAGE_AUTO==='1')delete env.LAPTOPCHECK_PORTABLE_ROOT;if(process.env.LAPTOPCHECK_QA_EXE)env.PATH=[process.env.WINDIR+'/System32',process.env.WINDIR+'/System32/WindowsPowerShell/v1.0',process.env.WINDIR].join(';');
 const app=await _electron.launch({executablePath:process.env.LAPTOPCHECK_QA_EXE||path.join(process.env.NODE_PATH,'electron','dist','electron.exe'),args:process.env.LAPTOPCHECK_QA_EXE?[]:[__dirname],env,timeout:60000});
 ownedApp=app;const page=await app.firstWindow();const errors=[];page.on('pageerror',e=>{errors.push(e.message);status.rendererErrors=errors;save();});
 await page.waitForFunction(()=>document.getElementById('hardware').textContent.includes('Ryzen'),null,{timeout:180000});await page.evaluate(()=>document.fonts.ready);
 await page.screenshot({path:path.join(root,'Development','ui-preview.png')});
 const initial=await page.evaluate(()=>window.laptop.call('init'));status.storage=initial.storage;status.actualDataRoot=initial.dataRoot;status.bundledTools=initial.bundledTools;status.hardware=initial.hardware.cpu.model;status.tools=Object.keys(initial.tools||{});status.shortcutRegistered=initial.shortcutRegistered;save();
 await page.getByRole('button',{name:'设置',exact:true}).click();await page.locator('#settings').waitFor({state:'visible'});await page.locator('#settingsClose').click();
 const invoke=(a,d)=>page.evaluate(({a,d})=>window.laptop.call(a,d),{a,d});await invoke('settings',{conditions:{...initial.settings.conditions,idleMaxWaitSeconds:30,coolMaxWaitSeconds:60,cpuEmergencyC:100}});status.diagnosticConditions={idleMaxWaitSeconds:30,coolMaxWaitSeconds:60,cpuEmergencyC:100};save();
 for(const kind of ['before','after']){
  status.status='running';status.kind=kind;save();log.write('INTEGRATION','running',kind==='before'?'真实完整流程验证：300秒双烤和11次CPU-Z':'真实复测流程验证；未实际维护，仅验证关联和报告',{dataRoot,diagnostic:true});
  await invoke('start',{kind,baselineId:status.records[0]?.id,diagnostic:true,confirmations:{modeConfirmed:false,allowIdleOverride:true,allowCoolOverride:true}});
  const deadline=Date.now()+3600000;let lastPhase;
  while(Date.now()<deadline){
   const i=await invoke('init');const s=i.state;status.phase=s.phaseKey;status.elapsedSeconds=s.elapsedSeconds;status.stageElapsedSeconds=s.stageElapsedSeconds;status.temperature=s.temperature;status.fps=s.fps;status.recordId=s.id;save();
   if(s.phaseKey!==lastPhase){lastPhase=s.phaseKey;log.write('INTEGRATION.'+lastPhase,s.status,s.step,{kind,recordId:s.id});}
   if(s.status==='attention'){await invoke('cancel');throw Error('需要额外人工确认，未通过无人值守验证：'+s.message);}
   if(['complete','failed','cancelled'].includes(s.status)){const r=await invoke('record',{id:s.id});status.records.push({id:r.id,status:r.status,error:r.error,validity:r.validity,directory:r.directory,rounds:r.runs.length,dualSeconds:r.dualResult?.actualSeconds,reportError:r.reportError});save();await page.screenshot({path:path.join(root,'Development','ui-'+kind+'-completed.png')});if(r.status!=='complete')throw Error(r.error||'Integration failed');break;}
   await new Promise(r=>setTimeout(r,1500));
  }
  if(status.records.length!==(kind==='before'?1:2))throw Error('整体流程超时');
 }
 status.status='done';status.endedAt=new Date().toISOString();save();log.write('INTEGRATION','done','两次真实诊断流程结束；没有实际清灰，不是维护效果结论',{dataRoot,records:status.records});
 await app.close();
})().catch(async e=>{const file='./LaptopCheck/Development/integration-latest.json';let s={};try{s=JSON.parse(fs.readFileSync(file,'utf8'));}catch{}s.status='failed';s.error=e.stack;atomicJson(file,s);new ProgressLog('./LaptopCheck').write('INTEGRATION','failed',e.message);try{await ownedApp?.close();}catch{}process.exitCode=1;});
