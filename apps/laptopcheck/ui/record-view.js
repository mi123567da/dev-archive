'use strict';
(function(root){
 const eligible=r=>r&&['before','cpuz-only'].includes(r.kind);
 const hasData=r=>Number.isFinite(r?.standard?.single)||Number.isFinite(r?.standard?.multi)||(r?.runs||[]).some(x=>Number.isFinite(x.single)||Number.isFinite(x.multi))||(r?.fps||[]).some(x=>Number.isFinite(x.fps))||(r?.samples||[]).length>0;
 function choose(records,selectedId,currentId){
  const list=(records||[]).filter(eligible).slice().sort((a,b)=>Date.parse(b.startedAt)-Date.parse(a.startedAt));
  return list.find(r=>r.id===selectedId)||list.find(r=>r.id===currentId)||list.find(r=>r.status==='complete'&&hasData(r))||list.find(hasData)||list[0]||null;
 }
 const kind=r=>r?.kind==='cpuz-only'?'CPU-Z 单次测试':'清灰前测试';
 const status=r=>({complete:'已完成',running:'正在测试',failed:'失败',cancelled:'已取消',incomplete:'未完成'})[r?.status]||'未完成';
 function note(r){
  if(!r)return '暂无已保存的数据，请先运行测试。';
  const prefix=kind(r)+' · '+status(r)+' · 记录 '+r.id.slice(0,8)+'。';
  if(r.kind==='cpuz-only')return prefix+(hasData(r)?'本条记录只执行了一次 CPU-Z；十轮测试和 GPU 烤机未执行，不能作为完整清灰前后对比。':'本条记录未采集到跑分结果。')+(r.error?' 原因：'+r.error:'');
  return prefix+(r.error?' 原因：'+r.error:!hasData(r)?'尚未采集到测试结果。':'显示本条记录已保存的数据；缺少的项目不补填其他记录。');
 }
 const api={choose,hasData,kind,status,note};
 if(typeof module==='object'&&module.exports)module.exports=api;else root.RecordView=api;
})(globalThis);
