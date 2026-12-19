'use strict';
const {stats,improvement}=require('./metrics.cjs');
const {sequential}=require('./sequence.cjs');
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const number=x=>Number.isFinite(x)?x.toFixed(2):'—';
const valid=x=>['有效','有效但存在差异'].includes(x?.validity?.status)&&x?.status==='complete';

function measurements(r){
 const modern=sequential(r?.protocol),cpu=modern?(r.cpuSamples||[]).filter(x=>x.phase==='initial'):(r.samples||[]).filter(x=>x.phase==='dual');
 const gpu=(r?.samples||[]).filter(x=>x.phase===(modern?'gpu':'dual'));
 // Match the saved protocol: legacy standard score, or the whole initial ten-round mean.
 const scores=modern?{single:stats((r.runs||[]).map(x=>x.single)).mean,multi:stats((r.runs||[]).map(x=>x.multi)).mean}:{single:r.standard?.single??null,multi:r.standard?.multi??null};
 return {...scores,fps:stats((r?.fps||[]).map(x=>x.fps)).mean,cpuTemp:stats(cpu.map(x=>x.cpuTemp)).mean,gpuTemp:stats(gpu.map(x=>x.gpuTemp)).mean,scoreBasis:modern?'CPU 单独十轮平均':'独立标准跑分'};
}

function coverData(after,before){
 const a=measurements(after),b=before?measurements(before):{},metrics=[
  ['single','CPU 单核','分',false],['multi','CPU 多核','分',false],['fps','GPU 帧率','FPS',false],['cpuTemp','CPU 平均温度','℃',true],['gpuTemp','GPU 平均温度','℃',true]
 ].map(([key,label,unit,thermal])=>{const prev=b[key],next=a[key],available=Number.isFinite(prev)&&prev>0&&Number.isFinite(next)&&next>0,percent=available?improvement(prev,next)*(thermal?-1:1):null;return {key,label,unit,thermal,before:prev??null,after:next??null,available,percent,drop:thermal&&available?prev-next:null};});
 const complete=after.status==='complete'&&before?.status==='complete',sameProtocol=Boolean(before)&&JSON.stringify(after.protocol)===JSON.stringify(before.protocol),qualified=complete&&sameProtocol&&valid(after)&&valid(before)&&!after.diagnostic&&!before.diagnostic;
 const candidates=metrics.filter(x=>x.available&&x.percent>0).sort((x,y)=>y.percent-x.percent);
 // An interrupted run or a changed protocol must not advertise a partial score as an uplift.
 const best=complete&&sameProtocol?candidates[0]||null:null;
 return {metrics,best,qualified,complete,sameProtocol,scoreBasis:a.scoreBasis,status:after.validity?.status||'尚未评估',comparison:Boolean(before)};
}

const styles=`
.report-cover{--rc-ink:#173b33;--rc-accent:#18735a;--rc-paper:#f4f4ed;--rc-line:#ced8cd;--rc-muted:#5a6b62;--rc-warning:#83562b;--rc-warning-bg:#f6e8d5;box-sizing:border-box;min-height:250mm;padding:11mm 9mm 8mm!important;margin:0!important;border:0!important;border-radius:0!important;background:var(--rc-paper);color:var(--rc-ink);font-family:'Microsoft YaHei','Segoe UI',sans-serif;line-height:1.55;display:flex;flex-direction:column;break-inside:avoid;break-after:page;page-break-after:always;print-color-adjust:exact;-webkit-print-color-adjust:exact}
.report-cover *{box-sizing:border-box}.rc-brand{display:flex;justify-content:space-between;align-items:center;border-bottom:2px solid var(--rc-ink);padding-bottom:14px;font-size:12px;letter-spacing:1px}.rc-brand strong{font-size:23px;letter-spacing:-.5px}.rc-kicker{font-size:11px;letter-spacing:2px;color:var(--rc-muted);margin:27px 0 12px}.rc-title{font-size:29px;letter-spacing:.4px;line-height:1.4;font-weight:600;max-width:100%;margin:0 0 8px}.rc-number{font-family:Georgia,'Times New Roman',serif;font-size:100px;line-height:1.08;letter-spacing:-5px;font-weight:400;margin:0 0 10px;color:var(--rc-accent)}.rc-number small{font-size:36px;letter-spacing:-1px;margin-left:7px}.rc-basis{font-size:11px;color:var(--rc-muted);margin:0 0 18px}.rc-status{display:flex;gap:10px;align-items:flex-start;padding:12px 14px;background:var(--rc-warning-bg);color:var(--rc-warning);font-size:11px;border-left:3px solid var(--rc-warning)}.rc-status b{white-space:nowrap}.rc-status.good{background:#e2ede1;color:var(--rc-ink);border-color:var(--rc-accent)}.rc-status span{overflow-wrap:anywhere}.rc-grid{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:10px;margin:20px 0}.rc-card{grid-column:span 2;border-top:1px solid var(--rc-line);padding:12px 4px 8px;min-width:0}.rc-card.thermal{grid-column:span 3}.rc-card h3{font-size:12px;color:var(--rc-muted);font-weight:400;margin:0 0 5px}.rc-card strong{font-size:24px;line-height:1.2;font-weight:600}.rc-card .rc-down{color:var(--rc-warning)}.rc-card p{font-size:10px;color:var(--rc-muted);margin:6px 0 0}.rc-device{border-top:1px solid var(--rc-line);padding-top:13px;font-size:11px;line-height:1.8;overflow-wrap:anywhere}.rc-device strong{font-size:16px}.rc-footer{margin-top:auto;padding-top:18px;display:flex;justify-content:space-between;gap:18px;font-size:9px;color:var(--rc-muted)}.rc-footer div{max-width:65%;overflow-wrap:anywhere}.rc-empty{font-size:55px;letter-spacing:-2px;line-height:1.3;margin:12px 0 25px;color:var(--rc-ink)}
@media screen{.report-cover{margin:20px 0 36px!important;box-shadow:0 12px 45px #173b3317}}@media print{.report-cover{width:100%;min-height:250mm;box-shadow:none}body{max-width:none!important}}
`;

function renderCover(after,before){
 const data=coverData(after,before),best=data.best;
 let title,hero;
 if(!before){title=after.kind==='cpuz-only'?'CPU-Z 单项实测档案':'清灰前性能档案';hero='<div class="rc-empty">已记录本次实测</div>';}
 else if(!data.complete){title='本次测试尚未完整完成';hero='<div class="rc-empty">保留已采集数据</div>';}
 else if(!data.sameProtocol){title='前后测试参数不一致';hero='<div class="rc-empty">需要重新核对</div>';}
 else if(best){title=data.qualified?'本次清灰前后 '+best.label+(best.thermal?'下降了':'提升了'):best.label+(best.thermal?'下降幅度':'实测变化');hero='<div class="rc-number">'+(best.thermal?number(best.drop):'+'+number(best.percent))+'<small>'+(best.thermal?'℃':'%')+'</small></div>';}
 else{title='本次未观察到性能或降温改善';hero='<div class="rc-empty">完整保留实际变化</div>';}
 const reasons=[...(after.validity?.invalid||[]),...(after.validity?.incomplete||[]),...(after.validity?.differences||[])];
 let note=data.qualified?'按相同保存参数比较；首页展示正向变化最大的实测指标。':!before?'当前为单次实测，复测后才能计算前后变化。':!data.complete?'测试中断或未完成，不计算维护提升结论。':!data.sameProtocol?'工具、分辨率或测试条件不同，不计算提升标题。':'实测变化，待复核；不能据此认定清灰产生改善。';
 if(data.qualified&&reasons.length)note+=' 条件差异详见后续正文。';
 if(!data.qualified&&before&&reasons.length)note+=' '+reasons.slice(0,2).join('；')+'。';
 const cards=data.metrics.map(m=>{let value='未采集',changeClass='';if(m.available){if(m.thermal){value=m.drop>=0?'下降 '+number(m.drop)+'℃':'升高 '+number(-m.drop)+'℃';changeClass=m.drop<0?'rc-down':'';}else{value=(m.percent>=0?'+':'')+number(m.percent)+'%';changeClass=m.percent<0?'rc-down':'';}}else if(!before&&Number.isFinite(m.after)){value=number(m.after)+' '+m.unit;}
  return '<div class="rc-card'+(m.thermal?' thermal':'')+'"><h3>'+m.label+'</h3><strong class="'+changeClass+'">'+value+'</strong><p>'+(before?number(m.before)+' → '+number(m.after)+' '+m.unit:'本次实测')+'</p></div>';}).join('');
 const basis=best?.thermal?'温度降幅 '+number(best.percent)+'%（按摄氏读数变化计算，仅用于首页排序）。':'CPU 采用'+data.scoreBasis+'；帧率采用 GPU 单烤平均值。';
 return '<section class="report-cover" aria-label="维护报告首页"><div class="rc-brand"><strong>LaptopCheck</strong><span>维护成效报告</span></div><p class="rc-kicker">'+(data.qualified?'清灰前后 · 实测对比':before?'实测对比 · 待复核':'设备档案 · 实测记录')+'</p><h1 class="rc-title">'+esc(title)+'</h1>'+hero+'<p class="rc-basis">'+esc(basis)+' 所有变化均列于下方，最高项不代表综合提升。</p><div class="rc-status'+(data.qualified?' good':'')+'"><b>'+esc(before?data.status:'单次记录')+'</b><span>'+esc(note)+'</span></div><div class="rc-grid">'+cards+'</div><div class="rc-device"><strong>'+esc([after.hardware?.system?.manufacturer,after.hardware?.system?.model].filter(Boolean).join(' '))+'</strong><br>'+esc(after.hardware?.cpu?.model?.trim())+'<br>'+esc(after.protocol?.gpuName||after.renderGpu||'GPU 未记录')+'<br>测试时间 '+esc(after.startedAt)+'<br>生成时间 '+esc(after.reportGeneratedAt||'见记录时间戳')+'</div><div class="rc-footer"><div>档案 '+esc(after.id)+'<br>完整曲线、原始成绩、测试条件与有效性说明见后续页面。</div><span>01 / 结果概览</span></div></section>';
}

function withReportCover(html,after,before){return html.replace('</head>','<style>'+styles+'</style></head>').replace('<body>','<body>'+renderCover(after,before));}
module.exports={coverData,withReportCover};
