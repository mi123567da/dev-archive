'use strict';
const path=require('node:path'),{performance}=require('node:perf_hooks'),{localTimestamp}=require('./time.cjs');
const MODES=['cpu-only','gpu-only','cpu-gpu','cpu-gpu-combined'];
function sequential(p){return MODES.includes(p?.workflow);}
function mode(value='cpu-gpu-combined'){if(!MODES.includes(value))throw Error('请选择CPU单测、GPU单烤、普通版或三组版');return value;}
function requirements(p){return {cpu:p.workflow!=='gpu-only',gpu:p.workflow!=='cpu-only',combined:p.workflow==='cpu-gpu-combined'};}
const labels={'cpu-only':'CPU-Z 单独跑分','gpu-only':'GPU 单烤','cpu-gpu':'CPU-Z 三轮 → FurMark 单烤','cpu-gpu-combined':'三组版（旧档案）'};
async function runSequence(engine,{onlyStage,resumed=false}={}){
 const r=engine.record,p=r.protocol,needs=requirements(p);r.combinedRuns??=[];r.combinedSamples??=[];r.combinedFps??=[];
 const invalidate=key=>{for(const s of r.stages.filter(x=>x.key===key))s.valid=false;};
 const keep=(field,reason)=>{if(r[field]?.length){r.previousGroups??=[];r.previousGroups.push({group:field,data:r[field],reason});}};
 const reset=(key,field)=>{keep(field,'重新测试，原始记录保留');r[field]=[];invalidate(key);};
 if(onlyStage==='ten')reset('ten','runs');
 if(onlyStage==='gpu'){keep('samples','独立GPU新尝试');keep('fps','独立GPU新尝试');invalidate('gpu');}
 const combinedComplete=r.stages.some(s=>s.key==='combined'&&s.status==='complete'&&s.valid===true);
 if(needs.combined&&(onlyStage==='combined'||onlyStage==='gpu'||(resumed&&!combinedComplete))){
  // Across sessions repeat the thermal baseline, never concatenate hot runs.
  invalidate('gpu');reset('combined','combinedRuns');keep('combinedSamples','热基线中断');keep('combinedFps','热基线中断');r.combinedSamples=[];r.combinedFps=[];
  r.hotRestartReason='热基线中断或补测：重新执行 GPU 单烤，再开始独立的 GPU 同时 CPU 跑分组';
 }
 async function rounds(group){
  const combined=group==='combined',field=combined?'combinedRuns':'runs';
  for(let i=1;i<=p.benchmarkRounds;i++){
   if(r[field].some(x=>x.round===i&&x.single>0&&x.multi>0&&x.completionEvidence?.freshProcess===true))continue;
   engine.update({step:(combined?'第3组：GPU + CPU':'CPU-Z 第 '+i+'/'+p.benchmarkRounds+' 轮'),round:i,roundGroup:group,progress:combined?70+(i-1)/p.benchmarkRounds*25:5+(i-1)/p.benchmarkRounds*(needs.gpu?30:90)});
   await engine.runBench(i,group);
  }
  return {runs:r[field].length};
 }
 const event=(phase,e)=>engine.progressLog.write(phase+'.process',e.type,e.data?.name||e.data?.reason||'进程事件',e);
 const sample=(s,f,extra={})=>engine.update({temperature:{cpu:s.cpuTemp,gpu:s.gpuTemp},power:{cpu:s.cpuPower,gpu:s.gpuPower},fps:f?.fps??null,...extra});
 if(needs.cpu&&(!onlyStage||onlyStage==='ten'))await engine.phase('ten','CPU-Z 单核 / 多核各 '+p.benchmarkRounds+' 轮','execution',()=>rounds('initial'));
 const gpuNeeded=needs.gpu&&(!onlyStage||onlyStage==='gpu'||(needs.combined&&onlyStage==='combined'));
 if(gpuNeeded)await engine.phase('gpu','FurMark 单烤 GPU '+p.durationSeconds+' 秒','execution',async()=>{
  const out=await engine.deps.runStress({tools:engine.tools,protocol:p,gpuOnly:true,samplePhase:'gpu',directory:path.join(engine.attemptDir,'gpu'),signal:engine.controller.signal,sensor:()=>engine.sample(),onSample:(s,f)=>sample(s,f,{remainingSeconds:Math.max(0,p.durationSeconds-(s.elapsedSeconds||0)),progress:(needs.cpu?35:5)+Math.min(needs.combined?35:60,(s.elapsedSeconds||0)/p.durationSeconds*(needs.combined?35:60))}),onEvent:e=>event('gpu',e)});
  r.renderGpu=out.renderGpu;r.samples=out.samples;r.fps=out.fps;r.gpuResult={...out,samples:undefined,fps:undefined,allFps:undefined};
  if(!out.success||out.failure||out.cleanupVerified!==true)throw Error(out.failure||out.reason||'GPU退出未通过核验');
  r.gpuToCombinedTransition={gpuStoppedAt:localTimestamp(),coolingWaitSeconds:0};engine.gpuStoppedMonotonicMs=performance.now();return out;
 },{targetSeconds:p.durationSeconds});
 if(!needs.combined||!gpuNeeded)return;
 await engine.phase('combined','旧档案第三组：GPU 同时 CPU-Z','execution',async()=>{
  const control=new AbortController(),parentAbort=()=>control.abort();engine.controller.signal.addEventListener('abort',parentAbort,{once:true});if(engine.controller.signal.aborted)control.abort();
  let resolveReady,rejectReady,finishing=false,gpuFailure;
  const ready=new Promise((resolve,reject)=>{resolveReady=resolve;rejectReady=reject;});
  // The upper duration is a watchdog; real duration follows CPU completion.
  const combinedProtocol={...p,durationSeconds:p.benchmarkRounds*165+60};
  const gpuTask=engine.deps.runStress({tools:engine.tools,protocol:combinedProtocol,gpuOnly:true,samplePhase:'combined',directory:path.join(engine.attemptDir,'combined-gpu'),signal:control.signal,sensor:()=>engine.sample(),onReady:evidence=>{
   r.gpuToCombinedTransition={...r.gpuToCombinedTransition,gpuRestartedAt:evidence.at,restartDelaySeconds:engine.gpuStoppedMonotonicMs===undefined?null:(performance.now()-engine.gpuStoppedMonotonicMs)/1000,readiness:evidence};resolveReady(evidence);
  },onSample:(s,f)=>sample(s,f,{remainingSeconds:null}),onEvent:e=>event('combined',e)}).then(out=>{
   if(!finishing){if(engine.controller.signal.aborted)rejectReady(Error('测试已取消或保护停止'));else{gpuFailure=out.failure||out.reason||'第三组GPU意外退出';rejectReady(Error(gpuFailure));engine.controller.abort();}}return out;
  },error=>{gpuFailure=error.message;rejectReady(error);engine.controller.abort();return {success:false,failure:error.message,cleanupVerified:false};});
  let cpuError,result;
  try{await ready;await rounds('combined');finishing=true;}catch(error){cpuError=error;}
  finally{
   control.abort();result=await gpuTask;engine.controller.signal.removeEventListener('abort',parentAbort);
   r.combinedSamples=result.samples||[];r.combinedFps=result.fps||[];
   r.combinedResult={...result,samples:undefined,fps:undefined,allFps:undefined,endedAfterCpuRounds:finishing,normalStopAfterRounds:finishing&&result.cancelled===true&&result.cleanupVerified===true&&!result.failure};
   if(r.gpuToCombinedTransition)r.gpuToCombinedTransition.completedAt=localTimestamp();engine.archive.save(r);
  }
  if(gpuFailure)throw Error(gpuFailure);if(cpuError)throw cpuError;
  if(!r.combinedResult.normalStopAfterRounds)throw Error(result.failure||'第三组GPU最终退出核验失败');return result;
 });
}
module.exports={MODES,mode,sequential,requirements,labels,runSequence};
