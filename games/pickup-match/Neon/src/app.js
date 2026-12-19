const $=id=>document.getElementById(id);
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const shapes={
 check:'<path d="m5 12 4.7 4.7L19.5 7"/>',
 box:'<path d="m3 7 9-4.7L21 7v10l-9 4.7L3 17Zm0 0 9 4.7L21 7M12 11.7v10M7.5 4.6l9 4.8v4.2"/>',
 plus:'<path d="M12 4v16M4 12h16"/>',
 x:'<path d="M6 6l12 12M6 18 18 6"/>',
 cam:'<path d="M3 9a2 2 0 0 1 2-2h2l2-3h6l2 3h2a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z"/><circle cx="12" cy="13" r="3.7"/>',
 img:'<rect x="3" y="4" width="18" height="16" rx="3"/><path d="m4 17 5-5 3 3 4-4 5 5"/><circle cx="9" cy="8.5" r="1"/>',
 on:'<path d="M3 9v6h4l5 4V5L7 9Zm13-1a6 6 0 0 1 0 8m3-11a10 10 0 0 1 0 14"/>',
 off:'<path d="M3 9v6h4l5 4V5L7 9Zm13 1 5 5m-5 0 5-5"/>',
 gear:'<path d="m9.5 4 .5-2h4l.5 2 2.6 1.5 2-.6 2 3.5-1.5 1.7V14l1.5 1.6-2 3.5-2-.6-2.6 1.5-.5 2h-4l-.5-2-2.6-1.5-2 .6-2-3.5L4.4 14v-3.9L2.9 8.4l2-3.5 2 .6Z"/><circle cx="12" cy="12" r="3.5"/>',
 pin:'<path d="M20 10c0 5.3-8 12-8 12S4 15.3 4 10a8 8 0 0 1 16 0Z"/><circle cx="12" cy="10" r="2.6"/>',
 search:'<circle cx="10.5" cy="10.5" r="7.5"/><path d="m16 16 5 5"/>',
 sort:'<path d="M4 6h12M4 11h8M4 16h5M17 10v10m-3-3 3 3 3-3"/>',
 down:'<path d="m6 9 6 6 6-6"/>',
 right:'<path d="m9 6 6 6-6 6"/>',
 info:'<circle cx="12" cy="12" r="9"/><path d="M12 11v5m0-9v.3"/>',
 swipe:'<path d="M3 9h18l-4-4m4 4-4 4M5 14h6m-7 4h4"/>',
 trash:'<path d="M3 6h18M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7m4-7v7"/>',
 copy:'<rect x="8" y="8" width="12" height="13" rx="2.5"/><path d="M15 5V4a1 1 0 0 0-1-1H5a2 2 0 0 0-2 2v10a1 1 0 0 0 1 1h1"/>',
 moon:'<path d="M20.8 14A9 9 0 0 1 10 3.2a9 9 0 1 0 10.8 10.8Z"/>',
 save:'<path d="M12 3v12m-5-5 5 5 5-5M4 16v3q0 2 2 2h12q2 0 2-2v-3"/>',
 folder:'<path d="M3 18V6q0-2 2-2h5l2 3h7q2 0 2 2v9q0 2-2 2H5q-2 0-2-2ZM12 17v-6m-3 3 3-3 3 3"/>',
 lock:'<rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 1 1 8 0v3m-4 4v3"/>',
 undo:'<path d="M4 5v6h6M4 11a8 8 0 1 1 3 8"/>'
};
const icon=name=>`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${name==='check'?2.5:1.85}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${shapes[name]}</svg>`;
document.querySelectorAll('[data-icon]').forEach(n=>n.innerHTML=icon(n.dataset.icon));
const uid=()=>crypto.randomUUID?.()||Date.now().toString(36)+Math.random().toString(36).slice(2);
const KEY='qjm-xxl:v2';
const S={items:[],sound:true,theme:'auto',sort:'code',hinted:false};
const dark=matchMedia('(prefers-color-scheme:dark)'), reduced=matchMedia('(prefers-reduced-motion:reduce)');
let view='pending',filter='',storageBlocked=false, toastTimer, drag=null, transitioning=false;
const sampleData=[
 ['3-2-0481','菜鸟驿站','幸福里驿站'],['1-5-2207','顺丰','幸福里驿站'],['12-1-3396','京东','东门快递柜'],
 ['7-3-9014','中通','幸福里驿站'],['3-6-1128','圆通','幸福里驿站'],['5-4-0762','极兔','幸福里驿站'],
 ['482913','丰巢','南门丰巢柜'],['2-2-6650','韵达','幸福里驿站']
];
function makeItem(data,now=Date.now()){
  return {id:uid(),code:cleanCode(data.code),courier:lookup.has(data.courier)?data.courier:'其他',
    place:String(data.place||'').trim().slice(0,80),addedAt:now,done:false,doneAt:null,demo:false};
}
const isSample=()=>S.items.some(i=>i.demo);
function readItems(list,legacy){
  const result=[];
  for(const x of list){
    if(!x||typeof x.code!=='string'||!validCode(cleanCode(x.code)))continue;
    const dateOr=(v,defaultValue)=>Number.isSafeInteger(v)&&v>0&&v<8640000000000000?v:defaultValue;
    const it=makeItem(x,dateOr(x.addedAt,Date.now()));
    it.demo=!!(legacy&&x.demo);
    it.done=x.done===true;
    it.doneAt=it.done?dateOr(x.doneAt,it.addedAt):null;
    if(typeof x.id==='string'&&/^[a-z0-9-]{5,64}$/i.test(x.id))it.id=x.id;
    result.push(it);
  }
  const ids=new Set();
  for(const it of result){if(ids.has(it.id))it.id=uid();ids.add(it.id)}
  return result;
}
function storageWarning(message){
  $('storage').textContent=message+' 当前修改仅在本页有效，请在设置中导出备份。';
  $('storage').hidden=false;
}
function save(){
  if(storageBlocked)return;
  try{localStorage.setItem(KEY,JSON.stringify(S));$('storage').hidden=true}
  catch{storageWarning('浏览器未能保存清单。')}
}
function load(){
  try{
    const raw=localStorage.getItem(KEY)??localStorage.getItem('qjm-xxl:v1');
    if(raw!==null){
      const data=JSON.parse(raw);
      if(!Array.isArray(data?.items))throw Error();
      S.sound=data.sound!==false;
      S.hinted=data.hinted===true;
      if(['dark','light','auto'].includes(data.theme))S.theme=data.theme;
      if(['time','place','code'].includes(data.sort))S.sort=data.sort;
      S.items=readItems(data.items,true);
      if(S.items.length!==data.items.length){storageBlocked=true;storageWarning('有记录无法读取，已保留原存档。')}
      if(S.items.some(i=>!i.demo))S.items=S.items.filter(i=>!i.demo);
      return;
    }
  }catch{storageBlocked=true;storageWarning('暂时无法读取本机存档。');return}
  S.items=sampleData.map(([code,courier,place],j)=>({...makeItem({code,courier,place},Date.now()-j),demo:true}));
  save();
}
function appearance(){
  const theme=S.theme==='auto'?(dark.matches?'dark':'light'):S.theme;
  document.documentElement.dataset.theme=theme;
  document.querySelector('meta[name=theme-color]').content=theme==='dark'?'#0e121b':'#f4f1eb';
  $('theme').value=S.theme;
  $('sndBtn').innerHTML=icon(S.sound?'on':'off');
  $('sndBtn').setAttribute('aria-pressed',S.sound);
  $('sndBtn').title=S.sound?'关闭提示音':'开启提示音';
}
function hideToast(){clearTimeout(toastTimer);$('toast').hidden=true;$('toast').replaceChildren()}
function toast(text,action,label='撤销',kind='check'){
  hideToast();
  const el=$('toast');
  el.innerHTML=icon(kind)+`<span>${esc(text)}</span>`;
  if(action){
    const b=document.createElement('button');
    b.textContent=label;
    const apply=()=>{if(!b.isConnected)return;hideToast();action()};
    b.onclick=apply;
    // A touch immediately following a swipe can be delivered without a synthesized click.
    let start=null;
    b.addEventListener('touchstart',e=>{start=e.touches.length===1?e.touches[0]:null},{passive:true});
    b.addEventListener('touchcancel',()=>{start=null},{passive:true});
    b.addEventListener('touchend',e=>{
      const end=e.changedTouches[0];
      if(start&&end&&start.identifier===end.identifier&&!e.touches.length&&Math.hypot(start.clientX-end.clientX,start.clientY-end.clientY)<10){
        if(e.cancelable)e.preventDefault();
        apply();
      }
      start=null;
    },{passive:false});
    el.append(b);
  }
  el.hidden=false;
  toastTimer=setTimeout(hideToast,action?5600:2500);
}
function tally(){
  const total=S.items.length,done=S.items.filter(i=>i.done).length,left=total-done;
  const ratio=total?done/total:0;
  const pct=Math.round(ratio*100);
  $('doneN').textContent=$('doneCount').textContent=done;
  $('totN').textContent=total;
  $('pendingCount').textContent=left;
  $('statement').innerHTML=left||!total?`还剩<b id="leftN" class="${left>99?'smaller':''}">${left}</b>件待取`:`<span class="complete">${icon('check')}全部取完啦</span>`;
  $('percent').textContent=pct+'%';
  $('bar').setAttribute('aria-valuenow',pct);
  $('bar').setAttribute('aria-valuetext',`已取 ${done} 件，共 ${total} 件`);
  $('barFill').style.transform='scaleX('+ratio+')';
  return left;
}
function meta(it){
  const h=lookup.get(it.courier)?.h;
  const place=it.place?`<span class="place">${icon('pin')}${esc(it.place)}</span>`:'';
  const badge=`<span class="chip${h==null?' other':''}" style="--h:${h??0}">${esc(it.courier)}</span>`;
  return `<span class="meta">${badge}${place}</span>`;
}
function timeLabel(value){
  const d=new Date(value);
  const hhmm=d.toTimeString().slice(0,5);
  return d.toDateString()===new Date().toDateString()?'今天 '+hhmm:`${d.getFullYear()===new Date().getFullYear()?'':d.getFullYear()+'/'}${d.getMonth()+1}/${d.getDate()} ${hhmm}`;
}
function ticket(it){
  const c=esc(it.code),id=esc(it.id),first=it.code.split('-')[0],stub=first.length<=4&&it.code.includes('-');
  const size=c.length>14?' xlong':c.length>10?' long':'';
  if(it.done)return `<li class="drow" data-id="${id}"><div class="detail"><b class="code">${c}</b>${meta(it)}<time>${timeLabel(it.doneAt)} 取走</time></div><button class="btn second" aria-label="撤销 ${c}">${icon('undo')}撤销</button></li>`;
  return `<li class="row" data-id="${id}">
    <div class="reveal" aria-hidden="true">${icon('check')}已取</div>
    <div class="card">
      <button class="edit" aria-label="编辑 ${c}，${esc(it.courier)} ${esc(it.place)}" aria-keyshortcuts="ArrowRight" title="点击编辑，右滑标记已取">
        <span class="tag n${first.length}${stub?'':' is-box'}" aria-hidden="true">${stub?esc(first):icon('box')}</span>
        <span class="detail"><b class="code${size}">${c}</b>${meta(it)}</span>
      </button>
      <button class="grab" aria-label="标记 ${c} 已取" title="标记已取">${icon('check')}</button>
    </div></li>`;
}
function render(popIds=[]){
  transitioning=false;drag=null;
  const left=tally(),past=view==='done',matches=norm(filter).trim().toUpperCase(),demo=isSample();
  const list=past?$('doneList'):$('pending');
  $('pendingTab').setAttribute('aria-pressed',!past);
  $('doneTab').setAttribute('aria-pressed',past);
  $('pending').hidden=past;$('doneList').hidden=!past;
  $('sortBox').hidden=past;$('sort').value=S.sort;
  $('sortLabel').textContent=$('sort').selectedOptions[0].textContent;
  $('clearDone').hidden=!past||S.items.length===left||!!matches;
  $('demoBar').hidden=!demo;
  $('hint').hidden=demo||past||S.hinted||!left||!!matches;
  const data=S.items.filter(i=>i.done===past&&(!matches||norm(i.code+' '+i.courier+' '+i.place).toUpperCase().includes(matches)||i.code.replace(/-/g,'').includes(matches)));
  const byPlace=S.sort==='place'&&!past;
  data.sort((a,b)=>{
    if(past)return b.doneAt-a.doneAt;
    if(S.sort==='time')return b.addedAt-a.addedAt;
    if(byPlace&&a.place!==b.place)return !a.place?1:!b.place?-1:collator.compare(a.place,b.place);
    return cmpCode(a.code,b.code);
  });
  const counts=new Map();
  if(byPlace)for(const i of data)counts.set(i.place,(counts.get(i.place)||0)+1);
  $('pending').replaceChildren();$('doneList').replaceChildren();
  let prev=null;
  list.innerHTML=data.map(it=>{
    const head=byPlace&&prev!==it.place?`<li class="group">${icon('pin')}${esc(it.place||'未填取件点')} <em>· ${counts.get(it.place)} 件</em></li>`:'';
    prev=it.place;
    return head+ticket(it);
  }).join('');
  list.hidden=!data.length;
  const empty=$('emptyBox');
  empty.hidden=!!data.length;
  if(!data.length){
    const [title,help,action]=matches?['没找到匹配的取件码','试试搜索末尾几位数字，或输入取件点名称。','清除搜索']:
      past?['还没有已取记录','在待取清单里右滑，或点右侧对勾。','返回待取']:
      S.items.length?['包裹都到手了','取错了可以到已取清单里撤销。','查看已取']:
      ['还没有取件码','点击「添加取件码」，粘贴短信或输入取件码。',''];
    empty.innerHTML=(matches?icon('search'):document.querySelector('h1 svg').outerHTML)+`<h2>${title}</h2><p>${help}</p>`+(action?`<button class="quiet">${action}</button>`:'');
    if(action)empty.querySelector('button').onclick=()=>matches?resetSearch():selectTab(past?'pending':'done');
  }
  if(popIds.length){
    const set=new Set(popIds);
    for(const row of list.querySelectorAll('[data-id]'))if(set.has(row.dataset.id))row.classList.add('pop');
    const first=list.querySelector('.pop');
    if(first){const rect=first.getBoundingClientRect();
      if(rect.top<70||rect.bottom>innerHeight-110)first.scrollIntoView({block:'nearest',behavior:reduced.matches?'instant':'smooth'});
    }
  }
}
function resetSearch(update=true){
  $('search').value=filter='';$('searchBar').hidden=true;$('findBtn').setAttribute('aria-expanded','false');
  if(update)render();
}
function selectTab(tab){view=tab;resetSearch(false);render();$('app').scrollIntoView({block:'start'})}
function undo(id){
  const it=S.items.find(i=>i.id===id);
  if(!it||!it.done)return;
  if(S.items.some(i=>!i.done&&i.code===it.code)){
    toast('待取中已有这个码，已保留原记录',null,'','info');return;
  }
  it.done=false;it.doneAt=null;save();hideToast();chime('undo');
  view='pending';resetSearch(false);render([id]);
}
