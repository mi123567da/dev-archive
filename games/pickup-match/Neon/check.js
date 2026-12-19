/* Parse messages locally. Only normalized code, courier and pickup point go into the list. */
const COURIERS=[
  {n:'顺丰',k:'c',re:/顺丰/,h:352},
  {n:'京东',k:'c',re:/京东|京邦达|JD物流/i,h:4},
  {n:'中通',k:'c',re:/中通/,h:214},
  {n:'圆通',k:'c',re:/圆通/,h:268},
  {n:'申通',k:'c',re:/申通/,h:196},
  {n:'韵达',k:'c',re:/韵达/,h:34},
  {n:'极兔',k:'c',re:/极兔|J&T/i,h:14},
  {n:'邮政',k:'c',re:/邮政|EMS|中国邮/i,h:150},
  {n:'德邦',k:'c',re:/德邦/,h:24},
  {n:'百世',k:'c',re:/百世/,h:32},
  {n:'菜鸟驿站',k:'s',re:/菜鸟/,h:26},
  {n:'丰巢',k:'s',re:/丰巢/,h:46},
  {n:'妈妈驿站',k:'s',re:/妈妈驿站/,h:326},
  {n:'兔喜生活',k:'s',re:/兔喜/,h:166}
];
const lookup=new Map(COURIERS.map(c=>[c.n,c]));
const names=['其他',...lookup.keys()];
function norm(s){return String(s??'').normalize('NFKC').replace(/[‐‑‒–—―﹣−－]/g,'-').replace(/[\u200b-\u200d\ufeff]/g,'')}
function cleanCode(s){return norm(s).replace(/\s+/g,'').toUpperCase()}
function validCode(c){return /^(?=.{3,20}$)(?=.*\d)[A-Z0-9]+(?:-[A-Z0-9]+)*$/.test(c)}
const dash=String.raw`(?:[A-Z]{1,2}\d{0,5}|\d{1,5})(?:-[A-Z]?\d{1,6}){1,3}`;
const codePat=String.raw`(?:${dash}|[A-Z]{0,2}\d{4,8}|\d{2,5}[A-Z]\d{1,4})`;
const label=String.raw`(?:取(?:件|货|包裹?|快递)(?:编号|密码|码|号)|提(?:货|取)码|开(?:箱|柜)码|出库码|自提码|领取码|凭(?:此码|码|借)?)`;
const keyPattern=new RegExp(label+String.raw`[\s:为是号「『【\[(“"'】\]]*((?:${codePat})(?:[\s、,;/和及与或]+(?:${codePat}))*)(?![A-Z0-9-])`,'ig');
const plainPattern=new RegExp(String.raw`^(?:${codePat})(?:[\s,;/、]+(?:${codePat}))*$`,'i');
const tokenPattern=new RegExp(codePat,'ig');
const dashedPattern=new RegExp(String.raw`(?:^|[^A-Z0-9-])(${dash})(?![A-Z0-9-])`,'ig');
const placeRe=/(?:已送达|到达|已到|到了|已入库至?|存入|送至|投至|放至|存放于|存放在|放在|放入|前往|请到|请至|已在|到|在|地址\s*:?|取件点\s*:?|位于|寄存于)\s*[【\[「“]?([^\s,.。;:!?！?？、()【】\[\]“”]{0,24}?(?:菜鸟驿站|妈妈驿站|快递驿站|驿站|快递站|代收点|取件点|自提点|服务站|服务点|快递柜|丰巢柜|智能柜|快递超市|超市|便利店|门店|站点|自提柜|收发室|门卫室|传达室|店))/;
function findCodes(msg){
  const found=new Set();
  const take=(v,explicit=false)=>{
    const c=cleanCode(v);
    if(!validCode(c)||/^(?:19|20)\d{2}-(?:0?[1-9]|1[0-2])(?:-(?:0?[1-9]|[12]\d|3[01]))?$/.test(c))return;
    if(/^(?:[48]00-\d{3}-\d{4}|0\d{2,3}-\d{7,8}|\d{3}-\d{4}-\d{4})$/.test(c))return;
    if(!explicit&&/^(?:0\d{2,3}|[48]00)-/.test(c)&&c.split('-').length<3)return;
    found.add(c);
  };
  const t=msg.trim().replace(/[\t ]*-[\t ]*/g,'-');
  for(const m of t.matchAll(keyPattern))for(const c of m[1].match(tokenPattern)||[])take(c,true);
  if(plainPattern.test(t))for(const c of t.match(tokenPattern)||[])take(c);
  for(const m of t.matchAll(dashedPattern)){
    const prev=t.slice(0,m.index+1);
    if(/(?:电话|致电|热线|客服|咨询|联系|手机|日期|订单号?|运单号?|单号|验证码|tel)[^\d]{0,7}$/i.test(prev))continue;
    if(m[1].split('-').length>=3||/\d{4,}/.test(m[1]))take(m[1]);
  }
  for(const m of t.matchAll(/(?:^|[^\w-])([A-Z]?\d{4,8})(?=\s*(?:即可|前去|自助)?取(?:件|货|包裹|快递))/gi)){
    if(!/(?:尾号|单号|手机|电话|订单|验证码)[^\d]{0,4}$/.test(t.slice(0,m.index+1)))take(m[1]);
  }
  return [...found];
}
function parseText(raw){
  const text=norm(raw).replace(/\r\n?/g,'\n').trim();
  const send=/[【\[](?!(?:取件|取货|取包|提货|提取|领取|自提|出库|开柜|取快递|快递柜)(?:密码|码|号|点|地址))[^\d【】\[\]\n]{2,18}[】\]]/g;
  const groups=[];
  for(const block of text.replace(send,'\n\n$&').split(/\n[ \t]*\n+/)){
    let part='';
    for(const l of block.split('\n').map(s=>s.trim()).filter(Boolean)){
      if(part&&findCodes(part).length&&(findCodes(l).length||new RegExp(label).test(l))){groups.push(part);part=''}
      part+=(part?' ':'')+l;
    }
    if(part)groups.push(part);
  }
  const unique=new Map();let missed=0,duplicates=0;
  for(const msg of groups){
    const codes=findCodes(msg);
    if(!codes.length){missed++;continue}
    function firstMatch(kind){
      return COURIERS.filter(c=>c.k===kind&&c.re.test(msg)).sort((a,b)=>msg.search(a.re)-msg.search(b.re))[0]?.n;
    }
    const st=firstMatch('s'),courier=firstMatch('c')||st||'其他';
    const place=msg.match(placeRe)?.[1]||(st!==courier&&st)||'';
    for(const code of codes){
      if(unique.has(code)){duplicates++;continue}
      unique.set(code,{code,courier,place});
    }
  }
  return {rows:[...unique.values()],missed,duplicates};
}
const collator=new Intl.Collator('zh-CN',{numeric:true,sensitivity:'base'});
function cmpCode(a,b){
  const A=a.split('-'),B=b.split('-');
  for(let j=0;j<Math.min(A.length,B.length);j++){
    const x=Number(A[j].match(/\d+/)?.[0]??Infinity),y=Number(B[j].match(/\d+/)?.[0]??Infinity);
    if(x!==y)return x-y;
  }
  return A.length-B.length||collator.compare(a,b);
}

var AC=null;
function ac(){
  try{
    if(!AC){var C=window.AudioContext||window.webkitAudioContext;if(C)AC=new C();}
    if(AC&&AC.state==='suspended')AC.resume().catch(()=>{});
  }catch(e){}
  return AC;
}
function tone(c,t,f,d,type,vol){
  var o=c.createOscillator(),g=c.createGain();
  o.type=type;o.frequency.setValueAtTime(f,t);
  g.gain.setValueAtTime(0.0001,t);
  g.gain.exponentialRampToValueAtTime(vol,t+0.015);
  g.gain.exponentialRampToValueAtTime(0.0001,t+d);
  o.connect(g);g.connect(c.destination);
  o.start(t);o.stop(t+d+0.03);
}
function chime(kind){
  if(!S.sound)return;
  var c=ac();if(!c)return;
  var t=c.currentTime+0.01;
  try{
    if(kind==='ok'){tone(c,t,880,.2,'sine',.22);tone(c,t+.09,1319,.34,'sine',.22);tone(c,t+.09,2637,.2,'triangle',.04);}
    else if(kind==='undo'){tone(c,t,520,.13,'triangle',.18);tone(c,t+.08,392,.2,'triangle',.18);}
    else{tone(c,t,660,.1,'sine',.15);tone(c,t+.07,990,.18,'sine',.15);}
  }catch(e){}
}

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

const sheet=$('sheet'),paste=$('paste'),rowsEl=$('rows'),submit=$('addGo');
let rows=[],editId=null,mode='add',confirmFn=null,delTimer,parseTimer,photoUrl='',worker=null,photoSeq=0;
const removed=new Set();
function showSheet(type,title){
  hideToast();
  submit.removeAttribute('style');mode=type;sheet.dataset.mode=type;$('sheetTitle').textContent=title;
  $('inputArea').hidden=type!=='add';$('rows').hidden=!['add','edit'].includes(type);
  $('another').hidden=true;$('settings').hidden=type!=='settings';$('ask').hidden=type!=='ask';
  $('sheetFoot').hidden=type==='settings';$('cancelBtn').hidden=type!=='ask';
  $('copyBtn').hidden=$('delBtn').hidden=type!=='edit';
  submit.disabled=false;$('delBtn').textContent='删除';
  $('copyBtn').innerHTML=icon('copy')+'复制';
  if(!sheet.open)sheet.showModal();
  $('sheetBody').scrollTop=0;
}
function resetSheet(){
  clearTimeout(delTimer);clearTimeout(parseTimer);parseTimer=null;
  removeImage();
  rows=[];rowsEl.replaceChildren();removed.clear();editId=null;
  paste.value='';$('parseNote').textContent='';confirmFn=null;
}
function closeSheet(){if(sheet.open)sheet.close();resetSheet()}
$('sheetClose').onclick=$('cancelBtn').onclick=closeSheet;
sheet.addEventListener('cancel',e=>{e.preventDefault();closeSheet()});
let backdropStart=false;
sheet.onpointerdown=e=>{backdropStart=e.target===sheet};
sheet.onclick=e=>{
  if(!backdropStart||e.target!==sheet)return;
  const r=sheet.getBoundingClientRect();
  if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)closeSheet();
};
function confirmAction(title,explain,ok,action){
  $('ask').textContent=explain;showSheet('ask',title);confirmFn=action;submit.textContent=ok;$('cancelBtn').focus();
}
function openAdd(keyboard=true){
  if(sheet.open)return;
  resetSheet();showSheet('add','添加取件码');reparse();
  if(keyboard)paste.focus({preventScroll:true});
}
function openEdit(id){
  const item=S.items.find(i=>i.id===id);
  if(!item||item.done||sheet.open)return;
  resetSheet();editId=id;
  rows=[{code:item.code,courier:item.courier,place:item.place}];
  showSheet('edit','编辑取件码');renderRows();
}
function createRow({code='',courier='其他',place=''}={},source='manual'){
  return {code,courier,place,source,origin:source==='paste'?code:''};
}
function check(){
  const used=new Set(S.items.filter(i=>!i.done&&!i.demo&&i.id!==editId).map(i=>i.code));
  let ok=0;
  for(const r of rows){
    const c=cleanCode(r.code);
    const msg=!c?'':!validCode(c)?'请输入 3–20 位含数字的取件码，可用字母和短横线。':used.has(c)?'取件码重复，已在清单或上方出现。':'';
    r.valid=!!c&&!msg;
    if(r.valid){ok++;used.add(c)}
    r.warn.hidden=!msg;r.warn.textContent=msg;
    r.input.setAttribute('aria-invalid',!!msg);
  }
  submit.disabled=!ok;
  const skip=rows.filter(r=>cleanCode(r.code)&&!r.valid).length;
  submit.textContent=mode==='edit'?'保存':ok?`添加 ${ok} 条${skip?'，跳过 '+skip+' 条':''}`:'添加';
  $('another').hidden=mode!=='add'||!rows.length;
}
function renderRows(){
  const fragment=document.createDocumentFragment();
  rows.forEach((r,index)=>{
    const li=document.createElement('li');
    li.className='erow';
    li.innerHTML=`<div class="erow-top"><input class="code-in" type="text" aria-label="取件码" aria-describedby="warn${index}" autocomplete="off" autocapitalize="characters" spellcheck="false" placeholder="取件码，如 3-2-0481">${mode==='edit'?'':'<button class="icon rm" aria-label="移除这一行">'+icon('x')+'</button>'}</div>
      <div class="erow-details"><select aria-label="快递公司">${names.map(n=>'<option>'+esc(n)+'</option>').join('')}</select><input aria-label="取件点" placeholder="取件点（选填）" maxlength="80" autocomplete="off"></div>
      <p class="warn" id="warn${index}" hidden></p>`;
    const input=r.input=li.querySelector('.code-in'),company=li.querySelector('select'),place=li.querySelector('.erow-details input');
    r.warn=li.querySelector('.warn');
    input.value=r.code;company.value=r.courier;place.value=r.place;
    function changed(){
      r.source='manual';clearTimeout(delTimer);$('delBtn').textContent='删除';
      $('copyBtn').innerHTML=icon('copy')+'复制';
    }
    input.oninput=()=>{r.code=input.value;changed();check()};
    input.onkeydown=e=>{if(!e.isComposing&&e.key==='Enter'){e.preventDefault();if(mode==='edit')submit.click();else manual()}};
    company.onchange=()=>{r.courier=company.value;changed()};
    place.oninput=()=>{r.place=place.value;changed()};
    const rm=li.querySelector('.rm');
    if(rm)rm.onclick=()=>{if(r.origin)removed.add(r.origin);rows=rows.filter(other=>other!==r);renderRows()};
    fragment.appendChild(li);
  });
  rowsEl.replaceChildren(fragment);
  check();
}
function manual(){
  if(parseTimer)reparse();
  const row=createRow();rows.push(row);renderRows();
  row.input.focus();row.input.closest('.erow').scrollIntoView({block:'nearest'});
}
function reparse(){
  clearTimeout(parseTimer);parseTimer=null;
  if(!sheet.open||mode!=='add')return;
  const raw=paste.value.trim();
  const result=parseText(raw),keep=rows.filter(r=>r.source!=='paste');
  const fixed=new Set(keep.flatMap(r=>[cleanCode(r.code),r.origin]));
  const parsed=result.rows.filter(r=>!fixed.has(r.code)&&!removed.has(r.code)).map(r=>createRow(r,'paste'));
  for(const code of removed)if(!result.rows.some(r=>r.code===code))removed.delete(code);
  rows=parsed.concat(keep);
  const note=$('parseNote');
  if(!raw)note.textContent='仅在本机识别。添加前可以修改取件码和取件点。';
  else if(!result.rows.length)note.textContent='没有识别出取件码，请检查文字或选择「手动填写」。';
  else note.textContent=`识别到 ${result.rows.length} 条${result.duplicates?'，已合并 '+result.duplicates+' 条重复记录':''}${result.missed?'，另有 '+result.missed+' 段未识别':''}。请核对后添加。`;
  renderRows();
}
paste.oninput=e=>{
  if(e.isComposing)return;
  clearTimeout(parseTimer);
  if(paste.value.length<=2000)reparse();
  else{submit.disabled=true;parseTimer=setTimeout(reparse,100)}
};
paste.addEventListener('compositionend',reparse);
$('openAdd').onclick=()=>openAdd();
$('addRow').onclick=$('another').onclick=manual;
submit.onclick=()=>{
  if(mode==='ask'){const fn=confirmFn;closeSheet();fn?.();return}
  if(mode==='settings'||!sheet.open)return;
  if(parseTimer)reparse();
  check();
  const good=rows.filter(r=>r.valid);
  if(!good.length)return;
  let added=[];
  if(mode==='edit'){
    const it=S.items.find(i=>i.id===editId),r=good[0];
    if(!it)return;
    if(it.code===cleanCode(r.code)&&it.courier===r.courier&&it.place===r.place.trim()){closeSheet();return}
    it.code=cleanCode(r.code);it.courier=r.courier;it.place=r.place.trim();it.demo=false;
    added=[it];
  }else{
    const now=Date.now();
    added=good.map(r=>makeItem(r,now));
    S.items.push(...added);
  }
  S.items=S.items.filter(i=>!i.demo);save();closeSheet();
  view='pending';resetSearch(false);render(added.map(i=>i.id));
  if(mode==='add'){chime('add');toast('已添加 '+added.length+' 条取件码')}
  else toast('取件码已更新');
};
$('copyBtn').onclick=async()=>{
  const r=rows[0],value=cleanCode(r.code);
  if(!value)return;
  const id=editId;
  try{
    await navigator.clipboard.writeText(value);
  }catch{
    if(id!==editId)return;
    r.input.focus();r.input.select();
    try{if(!document.execCommand('copy'))throw Error()}catch{$('copyBtn').textContent='请手动复制';return}
  }
  if(id===editId)$('copyBtn').textContent='已复制';
};
$('delBtn').onclick=()=>{
  const b=$('delBtn');
  if(b.textContent==='删除'){
    b.textContent='确认删除';delTimer=setTimeout(()=>b.textContent='删除',3700);return;
  }
  const it=S.items.find(i=>i.id===editId);
  S.items=S.items.filter(i=>i.id!==editId);
  save();closeSheet();render();
  if(it)toast('已删除 '+it.code,()=>{S.items.push(it);save();render([it.id])});
};
sheet.addEventListener('keydown',e=>{
  if(e.key==='Enter'&&(e.ctrlKey||e.metaKey)&&mode==='add'&&!e.isComposing){e.preventDefault();submit.click()}
});
$('settingsBtn').onclick=()=>{
  $('settingsNote').textContent='取件码保存在当前浏览器里。换设备、移动文件或清理浏览器数据前，请先导出备份。备份包含取件码，请妥善保管。';
  showSheet('settings','设置与备份');
};
$('exportBtn').onclick=()=>{
  const items=S.items.filter(i=>!i.demo);
  if(!items.length){$('settingsNote').textContent='还没有可导出的记录，示例不会写入备份。';return}
  const payload=JSON.stringify({app:'qjm-xxl',version:2,items},null,2);
  const url=URL.createObjectURL(new Blob([payload],{type:'application/json'}));
  const link=document.createElement('a');link.download='取件码清单-'+new Date().toISOString().split('T')[0]+'.json';
  link.href=url;link.click();setTimeout(()=>URL.revokeObjectURL(url),15000);
  $('settingsNote').textContent='已生成 '+items.length+' 条记录的备份，请妥善保管下载的文件。';
};
$('importBtn').onclick=()=>$('fJSON').click();
$('fJSON').onchange=async e=>{
  const file=e.target.files[0];e.target.value='';if(!file)return;
  try{
    if(file.size>3000000)throw Error();
    const obj=JSON.parse(await file.text());
    if(!sheet.open||mode!=='settings')return;
    if(!Array.isArray(obj.items)||obj.items.length>6000||!(obj.app==='qjm-xxl'||obj.seeded===true))throw Error();
    const clean=readItems(obj.items,true).filter(i=>!i.demo);
    const active=S.items.filter(i=>!i.demo);
    const seen=new Set(active.map(i=>i.id));
    const keys=new Set(active.map(i=>i.done?i.code+'@'+i.doneAt:i.code));
    const extra=clean.filter(i=>{
      const key=i.done?i.code+'@'+i.doneAt:i.code;
      if(seen.has(i.id)||keys.has(key))return false;
      seen.add(i.id);keys.add(key);return true;
    });
    if(!extra.length){$('settingsNote').textContent='备份里没有可新增的记录，示例和重复项会跳过。';return}
    const done=extra.filter(i=>i.done).length;
    confirmAction('合并清单',`将导入 ${extra.length-done} 条待取和 ${done} 条已取。原有记录会保留，重复项和示例会跳过。`,'确认导入',()=>{
      S.items=active.concat(extra);save();selectTab(S.items.some(i=>!i.done)?'pending':'done');
      toast(`已导入 ${extra.length} 条记录`);
    });
    submit.style.background='var(--btn)';submit.style.color='var(--btnText)';
  }catch{$('settingsNote').textContent='无法读取，请使用本工具导出的 JSON 备份文件。'}
};

/* Offline screenshot reader. Segment connected glyphs, classify locally and present candidates for review. */
function readPicture({pixels,w,h,model}){
  const [weights,bias,output,ob]=model.map(([scale,encoded])=>Float32Array.from(atob(encoded),x=>((x.charCodeAt(0)<<24)>>24)*scale));
  const gray=new Uint8Array(w*h);
  const bins=new Uint32Array(256);
  for(let j=0,k=0;j<gray.length;j++,k+=4){
    const v=(pixels[k]*77+pixels[k+1]*150+pixels[k+2]*29)>>8;
    gray[j]=v;bins[v]++;
  }
  const n=w*h;
  const candidates=new Map(),rejected=[];
  let sum=0,low=0,cum=0,max=0,threshold=127;
  for(let i=0;i<256;i++)sum+=i*bins[i];
  for(let i=0;i<255;i++){
    low+=bins[i];cum+=bins[i]*i;
    if(low===0||low===n)continue;
    const val=Math.pow(cum*n-sum*low,2)/(low*(n-low));
    if(val>max){max=val;threshold=i}
  }
  const features=new Float32Array(193),hidden=new Float32Array(bias.length);
  const abc='0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ?';
  function classify(b,mask){
    features.fill(0);
    for(let r=0;r<32;r++){
      const offset=(b.y+(((r+.5)*b.h/32)|0))*w+b.x;
      for(let s=0;s<24;s++)if(mask[offset+(((s+.5)*b.w/24)|0)])features[(r>>1)*12+(s>>1)]+=.25;
    }
    features[192]=Math.min(1.5,b.w/b.h)*3;
    for(let u=0,k=0;u<bias.length;u++){
      let t=bias[u];
      for(let j=0;j<193;j++)t+=features[j]*weights[k++];
      hidden[u]=Math.max(0,t);
    }
    let first=-Infinity,second=-Infinity,at=36;
    for(let u=0,k=0;u<ob.length;u++){
      let v=ob[u];
      for(let j=0;j<hidden.length;j++)v+=hidden[j]*output[k++];
      if(v>first){second=first;first=v;at=u}else if(v>second)second=v;
    }
    b.margin=first-second;
    b.char=abc[at];
  }
  const queue=new Int32Array(n);
  function getBoxes(mask){
    const arr=[];
    for(let k=0;k<n;k++){
      if(mask[k]!==1)continue;
      let x0=k%w,y0=k/w|0,x2=x0,y2=y0,count=1;
      queue[0]=k;mask[k]=2;
      for(let i=0;i<count;i++){
        const t=queue[i],x=t%w,y=t/w|0;
        if(x<x0)x0=x;if(x>x2)x2=x;if(y<y0)y0=y;if(y>y2)y2=y;
        for(let r=Math.max(0,y-1);r<=Math.min(h-1,y+1);r++){
          for(let u=r*w+Math.max(0,x-1),end=r*w+Math.min(w-1,x+1);u<=end;u++){
            if(mask[u]===1){queue[count++]=u;mask[u]=2}
          }
        }
      }
      const W=x2-x0+1,H=y2-y0+1,ratio=W/H;
      if(H>h*.92||W>w*.45||count<3||x0===0||y0===0||x2===w-1||y2===h-1)continue;
      const b={x:x0,y:y0,w:W,h:H,cy:(y0+y2)/2,right:x2,char:'?',margin:0};
      if(ratio>=1.45&&ratio<12&&count>W*H*.41){b.char='-';b.margin=6}
      else if(H<8||ratio<.12||ratio>1.18||count<W*H*.11||count>W*H*.96)continue;
      else classify(b,mask);
      if(b.char!=='?')arr.push(b);
      if(arr.length>4000)return [];
    }
    return arr;
  }
  function checkRun(row){
    while(row[0]?.char==='-')row.shift();
    while(row.at(-1)?.char==='-')row.pop();
    if(row.length<4||row.length>18)return;
    let text=row.map(b=>b.char).join('');
    const isCode=c=>/^(?:[A-Z]?\d{4,8}|(?:[A-Z]{1,2}\d{0,4}|\d{1,5})(?:-[A-Z]?\d{1,6}){1,3})$/.test(c);
    if(!isCode(text))text=text.replace(/[OQ]/g,'0').replace(/I/g,'1');
    const start=row[0],last=row[row.length-1];
    const block={x:start.x,right:last.right,cy:start.cy,h:start.h};
    // Reject a whole number region if another threshold reveals a timestamp or phone.
    const hasColon=row.slice(1).some((b,i)=>{
      const a=row[i],gap=b.x-a.right-1;
      if(gap<a.h*.26||a.char==='-'||b.char==='-')return false;
      let bands=0,ink=false;
      for(let y=a.y;y<a.y+a.h;y++){
        let hit=false;
        for(let x=a.right+1;x<b.x;x++)if(mask[y*w+x]){hit=true;break}
        if(hit&&!ink)bands++;
        ink=hit;
      }
      return bands===2;
    });
    if(hasColon||/^1[3-9]\d{9}$|^(?:19|20)\d{2}-(?:0?[1-9]|1[0-2])(?:-(?:\d{1,2}|\d{5,6}))?$|^0\d{2,3}-\d{6,}|^\d{3}-\d{4}-\d{4}$|^[48]00-\d{3}-\d{4}$/.test(text)){rejected.push(block);return}
    if(!isCode(text))return;
    if(!text.includes('-')&&/^(?:19|20)\d{2}(?:(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01]))?$/.test(text))return;
    if((text.match(/\d/g)||[]).length<3||row.filter(b=>b.margin<1).length>1)return;
    const score=row.reduce((a,b)=>a+Math.min(9,b.margin),0)/row.length;
    if(score<3.1)return;
    const c={text,score,...block,y:start.y};
    for(const [key,o] of candidates){
      if(Math.abs(o.cy-c.cy)<Math.min(o.h,c.h)*.6&&o.x<=c.right&&o.right>=c.x){
        if(o.score+o.text.length*2>=score+text.length*2)return;
        candidates.delete(key);
      }
    }
    candidates.set(c.x+'-'+c.y,c);
  }
  function process(mask){
    const boxes=getBoxes(mask).sort((a,b)=>a.x-b.x);
    const lines=[];
    for(const b of boxes){
      let best=null,bestGap=Infinity;
      for(const l of lines){
        const last=l.items[l.items.length-1],gap=b.x-last.right-1;
        if(gap>l.h*.68||gap<Math.min(-1,-l.h*.12))continue;
        if((b.char==='-'?(b.h>l.h*.32||b.w<l.h*.14||b.w>l.h*.95):(b.h<l.h*.72||b.h>l.h*1.33)))continue;
        const dist=Math.abs(b.cy-l.cy);
        if(dist>l.h*(b.char==='-'?.31:.24))continue;
        if(gap+dist<bestGap){best=l;bestGap=gap+dist}
      }
      if(best){
        best.items.push(b);
        if(b.char!=='-'){best.cy=b.cy;best.h=(best.h*2+b.h)/3}
      }else if(b.char!=='-')lines.push({h:b.h,cy:b.cy,items:[b]});
    }
    for(const l of lines)checkRun(l.items);
  }
  const mask=new Uint8Array(n);
  const darkText=sum/n>=123;
  for(const onDark of [!darkText,darkText]){
    for(let i=0;i<n;i++)mask[i]=onDark?+(gray[i]>threshold):+(gray[i]<=threshold);
    process(mask);
  }
  // A second pass uses the neighborhood around each pixel for unevenly lit paper or photos.
  const stride=w+1,integral=new Uint32Array((w+1)*(h+1));
  for(let y=0;y<h;y++){
    let row=0;
    for(let x=0,k=(y+1)*stride+1;x<w;x++,k++){
      row+=gray[y*w+x];integral[k]=integral[k-stride]+row;
    }
  }
  const rad=Math.max(10,Math.round(Math.min(w,h)*.036));
  for(let y=0;y<h;y++){
    const t=Math.max(0,y-rad),u=Math.min(h,y+rad);
    for(let x=0,k=y*w;x<w;x++,k++){
      const l=Math.max(0,x-rad),r=Math.min(w,x+rad);
      const avg=(integral[u*stride+r]+integral[t*stride+l]-integral[u*stride+l]-integral[t*stride+r])/((r-l)*(u-t));
      mask[k]=darkText?+(gray[k]<avg-27):+(gray[k]>avg+27);
    }
  }
  process(mask);
  return [...new Set([...candidates.values()].filter(c=>!rejected.some(r=>Math.abs(r.cy-c.cy)<Math.min(r.h,c.h)*.6&&r.x<=c.right&&r.right>=c.x)).sort((a,b)=>a.y-b.y||a.x-b.x).map(o=>o.text))].slice(0,30);
}
const glyphModel=[[0.01112039,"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"],[0.006318565,"IA7u+koDCGUnFzjyROgMJyH1BgoK1CAw8AfVMRPrAfFSIzo4/gv27/MBOOzkf+kk8OziRM1iLCHv8OUAJuQoYS3vJjw="],[0.014436577,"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"],[0.003604803,"PTosERYBAdgM3eD8Kf3d4wjYvcqBIdTMvdtLwfT52Drn8vEhNA=="]];
function removeImage(clearRows=false){
  photoSeq++;
  if(worker){worker.terminate();worker=null}
  if(photoUrl){URL.revokeObjectURL(photoUrl);photoUrl=''}
  $('photoImg').removeAttribute('src');$('photoFig').hidden=true;$('pstate').textContent='';
  if(clearRows){rows=rows.filter(r=>r.source!=='photo');renderRows()}
}
function scan(canvas,serial){
  const w=canvas.width,h=canvas.height;
  const pixels=canvas.getContext('2d').getImageData(0,0,w,h).data;
  const task={pixels,w,h,model:glyphModel};
  return new Promise((resolve,reject)=>{
    if(!window.Worker){resolve(readPicture(task));return}
    const script='self.onmessage=function(e){self.postMessage(('+readPicture.toString()+')(e.data))}';
    const url=URL.createObjectURL(new Blob([script],{type:'text/javascript'}));
    try{
      const wkr=worker=new Worker(url);
      const timer=setTimeout(()=>{if(serial===photoSeq){wkr.terminate();reject(Error())}},11000);
      wkr.onmessage=e=>{clearTimeout(timer);resolve(e.data)};
      wkr.onerror=e=>{e.preventDefault();clearTimeout(timer);reject(Error())};
      wkr.postMessage(task,[pixels.buffer]);
    }finally{URL.revokeObjectURL(url)}
  });
}
async function startPhoto(file){
  if(!sheet.open)openAdd(false);
  if(mode!=='add')return;
  if(parseTimer)reparse();
  removeImage(true);const serial=photoSeq;
  const fig=$('photoFig'),img=$('photoImg'),pstate=$('pstate');
  fig.hidden=false;pstate.textContent='正在本机识别图片…';
  let detected=[],msg='';
  try{
    if(file.size>32*1024*1024){msg='图片过大，请裁剪至取件码附近再试。';throw Error()}
    photoUrl=URL.createObjectURL(file);img.src=photoUrl;await img.decode();
    if(serial!==photoSeq)return;
    fig.scrollIntoView({block:'nearest'});
    const scale=Math.min(1,2200/Math.max(img.naturalWidth,img.naturalHeight),Math.sqrt(2400000/(img.naturalWidth*img.naturalHeight)));
    const canvas=document.createElement('canvas');
    canvas.width=Math.round(img.naturalWidth*scale);canvas.height=Math.round(img.naturalHeight*scale);
    const ctx=canvas.getContext('2d');
    ctx.fillStyle='white';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(img,0,0,canvas.width,canvas.height);
    detected=await scan(canvas,serial);
    msg=detected.length?`找到 ${detected.length} 个候选码。请对照图片核对，删除误识别的号码。`:'未识别到清晰的取件码。请裁剪到号码附近重试，或对照图片填写。';
  }catch{msg=msg||'无法识别这张图片，请换一张清晰截图或手动填写。'}
  if(serial!==photoSeq||!sheet.open||mode!=='add')return;
  worker?.terminate();worker=null;
  const existing=new Set(rows.map(r=>cleanCode(r.code)));
  for(const code of detected)if(validCode(code)&&!existing.has(code))rows.push(createRow({code},'photo'));
  if(!detected.length&&!rows.some(r=>!r.code.trim()))rows.push(createRow({},'photo'));
  pstate.textContent=msg;renderRows();
  fig.scrollIntoView({block:'nearest'});
}
$('removePhoto').onclick=()=>removeImage(true);
for(const name of ['fCam','fPick'])$(name).onchange=e=>{
  const f=e.target.files[0];e.target.value='';if(f)startPhoto(f);
};
$('openCam').onclick=()=>$('fPick').click();
$('btnCam').onclick=()=>$('fCam').click();
$('btnPick').onclick=()=>$('fPick').click();
document.addEventListener('paste',e=>{
  if(sheet.open&&mode!=='add')return;
  const f=Array.from(e.clipboardData?.files||[]).find(f=>f.type.startsWith('image/'));
  if(f){e.preventDefault();startPhoto(f);return}
  if(sheet.open||e.target.matches('input,textarea,select'))return;
  const text=e.clipboardData?.getData('text/plain');
  if(text){e.preventDefault();openAdd();paste.value=text.slice(0,paste.maxLength);reparse()}
});

function commit(row,keyboard=false){
  if(transitioning||!row?.isConnected)return;
  const it=S.items.find(i=>i.id===row.dataset.id);
  if(!it||it.done)return;
  it.done=true;it.doneAt=Date.now();S.hinted=true;save();tally();chime('ok');
  try{navigator.vibrate?.(12)}catch{}
  const index=[...$('pending').querySelectorAll('.row')].indexOf(row);
  toast(it.code+' 已取',()=>undo(it.id));
  function finish(){
    if(!row.isConnected)return;
    render();
    if(keyboard){
      const next=$('pending').querySelectorAll('.edit');
      (next[Math.min(index,next.length-1)]||$('doneTab')).focus({preventScroll:true});
    }
  }
  const card=row.querySelector('.card');
  if(reduced.matches||!card.animate){finish();return}
  transitioning=true;
  row.classList.add('leaving');row.style.setProperty('--p',1);
  const motion=card.animate([{transform:getComputedStyle(card).transform},{transform:'translateX(102%)'}],{duration:182,easing:'ease-in',fill:'forwards'});
  motion.onfinish=motion.oncancel=finish;
}
let suppress=null;
const pending=$('pending');
pending.addEventListener('pointerdown',e=>{
  suppress=null;
  const trigger=e.target.closest('.edit');
  if(!trigger||!e.isPrimary||e.button!==0||transitioning)return;
  const row=trigger.closest('.row'),card=row.querySelector('.card');
  drag={row,card,trigger,pid:e.pointerId,x:e.clientX,y:e.clientY,t:performance.now(),dx:0,active:false,w:row.offsetWidth};
});
window.addEventListener('pointermove',e=>{
  if(!drag||e.pointerId!==drag.pid)return;
  const dx=e.clientX-drag.x,dy=e.clientY-drag.y;
  if(!drag.active){
    if(Math.max(Math.abs(dx),Math.abs(dy))<8)return;
    suppress=drag.trigger;
    if(dx<0||Math.abs(dy)>dx*.95){drag=null;return}
    drag.active=true;
    try{drag.trigger.setPointerCapture(drag.pid)}catch{}
    drag.row.classList.add('sliding');
    if(S.sound)ac();
  }
  drag.dx=Math.max(0,Math.min(dx,drag.w));
  drag.card.style.transform='translateX('+drag.dx+'px)';
  drag.row.style.setProperty('--p',Math.min(1,drag.dx/(drag.w*.38)));
});
function stopDrag(e,cancel=false){
  if(!drag||(!cancel&&drag.pid!==e.pointerId))return;
  const d=drag;drag=null;
  if(!d.active)return;
  const speed=d.dx/Math.max(1,performance.now()-d.t);
  if(!cancel&&(d.dx>=d.w*.38||(d.dx>72&&speed>.72))){commit(d.row);return}
  if(!reduced.matches)d.card.animate?.([{transform:d.card.style.transform},{transform:'none'}],{duration:180,easing:'ease-out'});
  d.card.style.transform='';d.row.classList.remove('sliding');d.row.style.removeProperty('--p');
}
window.addEventListener('pointerup',e=>stopDrag(e));
window.addEventListener('pointercancel',e=>{if(drag?.pid===e.pointerId)stopDrag(e,true)});
window.addEventListener('blur',e=>stopDrag(e,true));
pending.addEventListener('click',e=>{
  const b=e.target.closest('button');
  if(!b||transitioning)return;
  if(suppress===b&&e.detail!==0){suppress=null;return}
  const row=b.closest('.row');
  if(b.matches('.grab'))commit(row,e.detail===0);
  else openEdit(row.dataset.id);
});
pending.addEventListener('keydown',e=>{
  if(e.key==='ArrowRight'&&!e.repeat){e.preventDefault();commit(e.target.closest('.row'),true)}
});
$('doneList').onclick=e=>{const b=e.target.closest('button');if(b)undo(b.closest('li').dataset.id)};
$('sndBtn').onclick=()=>{S.sound=!S.sound;appearance();save();if(S.sound)chime('add');toast(S.sound?'提示音已开启':'提示音已关闭',null,'',S.sound?'on':'off')};
$('theme').onchange=()=>{S.theme=$('theme').value;appearance();save()};
dark.addEventListener?.('change',appearance);
$('sort').onchange=()=>{S.sort=$('sort').value;save();render()};
$('pendingTab').onclick=()=>selectTab('pending');
$('doneTab').onclick=()=>selectTab('done');
$('findBtn').onclick=()=>{
  if(!$('searchBar').hidden){resetSearch();return}
  $('searchBar').hidden=false;$('findBtn').setAttribute('aria-expanded','true');
  $('search').focus();$('searchBar').scrollIntoView({block:'nearest'});
};
$('search').oninput=e=>{filter=e.target.value;render()};
$('stopSearch').onclick=()=>{resetSearch();$('findBtn').focus()};
$('search').onkeydown=e=>{if(e.key==='Escape')$('stopSearch').click()};
$('clearDemo').onclick=()=>{
  const old=S.items.filter(i=>i.demo);S.items=S.items.filter(i=>!i.demo);
  save();selectTab('pending');
  toast('示例已清除',()=>{if(!S.items.length){S.items=old;save();render()}});
};
$('clearDone').onclick=()=>{
  const old=S.items.filter(i=>i.done);
  confirmAction('清空已取记录',`将移除 ${old.length} 条已取记录，待取清单不受影响。`,'确认清空',()=>{
    S.items=S.items.filter(i=>!i.done);save();selectTab('pending');
    toast('已清空 '+old.length+' 条记录',()=>{S.items.push(...old);save();selectTab('done')});
  });
};
load();appearance();render();
