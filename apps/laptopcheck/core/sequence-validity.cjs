'use strict';
const {requirements}=require('./sequence.cjs');
function assessSequence(r,baseline,coverage){
 const incomplete=[],invalid=[],differences=[],needs=requirements(r.protocol),result={};
 if(['failed','cancelled'].includes(r.status))invalid.push('测试失败或人工停止');if(r.status==='incomplete')incomplete.push('上次运行意外中断');
 const complete=key=>r.stages?.filter(s=>s.key===key&&s.status==='complete'&&s.valid===true).at(-1);
 const rounds=rows=>rows?.length===r.protocol.benchmarkRounds&&new Set(rows.map(x=>x.round)).size===r.protocol.benchmarkRounds&&rows.every(x=>x.single>0&&x.multi>0&&x.completionEvidence?.freshProcess===true);
 if(needs.cpu&&(!complete('ten')||!rounds(r.runs)))incomplete.push('CPU-Z '+r.protocol.benchmarkRounds+' 轮不完整或无新鲜实测证据');
 if(needs.gpu){
  if(!complete('gpu')||!(r.gpuResult?.actualSeconds>=r.protocol.durationSeconds-1)||r.gpuResult.cleanupVerified!==true)incomplete.push('GPU 未跑满目标 '+r.protocol.durationSeconds+' 秒或退出未核验');
  for(const [key,rows,field]of [['fps',r.fps,'fps'],['cpu',r.samples,'cpuTemp'],['gpu',r.samples,'gpuTemp']])result[key]=coverage(rows||[],r.protocol.durationSeconds,field);
  if(!result.fps.continuous)incomplete.push('第2组FPS日志不完整');if(!result.cpu.continuous||!result.gpu.continuous)incomplete.push('第2组温度记录不完整');
 }
 if(needs.combined){
  if(!complete('combined')||!rounds(r.combinedRuns))incomplete.push('旧档案第三组 CPU-Z 未完整执行');
  if(!r.combinedResult?.normalStopAfterRounds||!r.combinedResult?.loadReady||!(r.combinedResult.actualSeconds>0))incomplete.push('第3组GPU同时运行及最终退出证据不足');
  const duration=r.combinedResult?.actualSeconds||0;
  for(const [key,rows,field]of [['combinedFps',r.combinedFps,'fps'],['combinedCpu',r.combinedSamples,'cpuTemp'],['combinedGpu',r.combinedSamples,'gpuTemp']])result[key]=coverage(rows||[],duration,field);
  if(!result.combinedFps.continuous||!result.combinedCpu.continuous||!result.combinedGpu.continuous)incomplete.push('第3组FPS或温度记录不完整');
 }
 if(r.environment?.acConnected!==true)invalid.push('供电未确认连接电源');if(r.environment?.modeConfirmed!==true)differences.push('最高性能模式未确认');if(r.environment?.idle?.satisfied!==true)differences.push('后台空闲条件未达标或人工覆盖');if(r.clockWarnings?.length)differences.push('检测到系统时钟变化');
 if(needs.combined&&r.gpuToCombinedTransition?.restartDelaySeconds>30)differences.push('第三组启动延迟超过30秒');
 if(baseline){if(JSON.stringify(r.protocol)!==JSON.stringify(baseline.protocol))invalid.push('测试流程、工具版本、分辨率或参数不同');if(needs.gpu&&(!r.renderGpu||r.renderGpu!==baseline.renderGpu))invalid.push('实际渲染GPU不同或未知');if(r.hardware?.powerMode!==baseline.hardware?.powerMode)differences.push('Windows电源方案不同');}
 return {status:invalid.length?'无效':incomplete.length?'不完整':differences.length?'有效但存在差异':'有效',invalid,incomplete,differences,coverage:result,scope:r.protocol.workflow};
}
module.exports={assessSequence};
