'use strict';
function average(rows,key){const v=(rows||[]).map(x=>x[key]).filter(Number.isFinite);return v.length?v.reduce((a,b)=>a+b,0)/v.length:null;}
function renderGroups(id,r){
 if(!r?.protocol?.workflow){$(id).innerHTML='';return;}
 const cpu=(r.cpuSamples||[]).filter(x=>x.phase==='initial');
 const block=(title,rows,samples,fps)=>'<div class="card"><h3>'+title+'</h3>'+(rows?'<p>已保存 '+rows.length+' / 10轮 · 单核 '+fmt(average(rows,'single'))+' / 多核 '+fmt(average(rows,'multi'))+'</p>':'')+'<p>CPU '+fmt(average(samples,'cpuTemp'))+'℃ / '+fmt(average(samples,'cpuPower'))+'W<br>GPU '+fmt(average(samples,'gpuTemp'))+'℃ / '+fmt(average(samples,'gpuPower'))+'W'+(fps?' · '+fmt(average(fps,'fps'))+' FPS':'')+'</p></div>';
 $(id).innerHTML=(r.protocol.workflow!=='gpu-only'?block('① CPU单独十轮',r.runs||[],cpu):'')+(r.protocol.workflow!=='cpu-only'?block('② GPU单独五分钟 · 实测'+seconds(r.gpuResult?.actualSeconds),null,r.samples,r.fps):'')+(r.protocol.workflow==='cpu-gpu-combined'?block('③ GPU同时CPU十轮',r.combinedRuns||[],r.combinedSamples,r.combinedFps):'');
}
$('startupPowerConfirm').onchange=()=>{$('startupContinue').disabled=!$('startupPowerConfirm').checked;$('startupCleanup').disabled=!$('startupPowerConfirm').checked;};
$('startupCleanup').disabled=true;$('startupCleanup').onclick=()=>safe(cleanupPreview);
$('startupContinue').onclick=()=>{startupConfirmed=true;$('startupPrepare').close();};
$('startupPrepare').addEventListener('cancel',e=>e.preventDefault());

$('latestDataBtn').onclick=()=>safe(async()=>{const current=await call('init');if(current.state?.id)await call('openRecordData',{id:current.state.id});});
