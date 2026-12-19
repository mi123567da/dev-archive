'use strict';
const $=s=>document.getElementById(s);
const glyphCheck=new Image();
glyphCheck.onerror=()=>document.documentElement.classList.add('fallback');

const glyphs=['panel','edit','search','people','more','down','plus','up','stop','close','bin','copy','pen','map','bulb','book'];
function icon(id){
 const k=glyphs.indexOf(id),symbol=['◧','✎','⌕','♧','•••','⌄','＋','↑','■','×','♲','⧉','✎','◇','✧','▤'][k];
 return '<i aria-hidden="true" class="glyph g'+k+'"><span>'+symbol+'</span></i>'
}
document.querySelectorAll('[data-icon]').forEach(el=>el.insertAdjacentHTML('afterbegin',icon(el.dataset.icon)));
glyphCheck.src=getComputedStyle(document.querySelector('.glyph')).backgroundImage.slice(5,-2);
function node(tag,text,cls){let el=document.createElement(tag);if(text!=null)el.textContent=text;if(cls)el.className=cls;return el}
function button(text,fn,cls){const b=node('button',text,cls);b.onclick=fn;return b}
let me=null,records=[],current='',ctl=null,timer,interval,readseq=0;
function toast(msg){if($('modal').open){$('notice').textContent=msg;return}
 $('toast').textContent=msg;$('toast').hidden=false;clearTimeout(timer);timer=setTimeout(()=>$('toast').hidden=true,3500)}
function modal(title,...els){$('heading').textContent=title;let notice=node('p');notice.id='notice';notice.role='alert';$('content').replaceChildren(...els,notice);$('modal').showModal()}
$('close').onclick=()=>$('modal').close();
$('modal').onclose=()=>{if(!$('modal').open)$('content').replaceChildren()};
async function request(action,data={},signal){
 const res=await fetch('/api/'+action,{method:'POST',headers:{'Content-Type':'application/json','X-Home':'1','X-Home-Model':'magpie'},body:JSON.stringify(data),signal});
 if(!res.ok){let e=await res.json().catch(()=>({}));if(res.status===401)showGate(e.detail);throw Error(e.detail||'连接失败，请稍后再试')}
 return action==='chat'?res:res.json()
}
let tick,polling=false,model='deepseek',temporary=false,expiry;
const adminOrigin=location.hostname==='127.0.0.1'&&Number(location.port)%2===0;
function showGate(reason=''){
 clearInterval(interval);clearInterval(tick);clearTimeout(expiry);resetFiles();model='deepseek';temporary=false;me=null;current='';records=[];readseq++;$('modal').close();
 $('content').replaceChildren();$('messages').replaceChildren();$('history').replaceChildren();$('input').value='';$('find').value='';
 $('shell').hidden=true;$('gate').hidden=false;$('pending').hidden=true;$('code').textContent='';
 $('error').textContent=adminOrigin?'请在主机上双击「站长入口」进入后台。':reason;
 $('retry').hidden=adminOrigin||!reason
}
async function logout(){
 if(!me.owner&&!confirm('解除本机授权后需要站长重新配对。历史对话仍会保留。'))return;
 try{await request('logout');showGate('本机已解除授权')}catch(e){toast(e.message)}
}
async function refresh(){
 if(polling||!me)return;
 polling=true;
 try{const u=await request(me.state==='pending'?'status':'me');if(!me)return;
 if(u.state!==me.state)await enter(u);else if(u.state==='active')paint(u)}
 catch(e){if(!me)showGate(e.message)}
 finally{polling=false}
}
$('nicknameForm').onsubmit=async e=>{
 e.preventDefault();
 try{const u=await request('rename',{name:$('nickname').value});$('nickHint').textContent='昵称已保存';$('nickname').value=u.name;if(u.state==='active')await enter(u)}
 catch(err){$('nickHint').textContent=err.message}
};
$('copyPin').onclick=async()=>{try{await navigator.clipboard.writeText(me.code);toast('配对码已复制')}catch{$('nickHint').textContent='请长按配对码手动复制'}};
function pairing(u){
 showGate();me=u;$('pending').hidden=false;$('nickname').value=u.name;$('code').textContent=u.code.slice(0,4)+' '+u.code.slice(4);
 const end=Date.now()+u.left*1000;
 function update(){let left=Math.max(0,Math.ceil((end-Date.now())/1000));$('clock').textContent=Math.floor(left/60)+':'+String(left%60).padStart(2,'0')+' 后过期';
 if(!left){clearInterval(tick);refresh();$('retry').hidden=false;$('clock').textContent='配对码已过期'}}
 update();tick=setInterval(update,1000);interval=setInterval(()=>{if(!document.hidden)refresh()},4000)
}
document.addEventListener('visibilitychange',()=>{if(!document.hidden&&me)refresh()});
function remaining(){const q=me.astra;return '个人 '+q.person+'/5 · 全站 '+q.site+'/15 · 北京时间零点重置'}
function emptyAstra(){return !me.astra.person||!me.astra.site}
function controls(){
 if(!me?.astra)return;
 $('astraBar').hidden=model!=='astra';$('astraText').textContent=remaining();
 $('astraSwitch').hidden=!emptyAstra();$('astraBar').classList.toggle('exhausted',emptyAstra());
 $('guardBanner').hidden=!me.guard?.paused;$('guardReason').textContent=me.guard?.reason||'';
}
$('astraSwitch').onclick=()=>$('model').click();
$('resumeBtn').onclick=async()=>{if(confirm('恢复聊天？已退出会员需重新配对。'))try{paint(await request('resume',{confirm:true}))}catch(e){toast(e.message)}};
function paint(u){
 me=u;$('balance').textContent='今日剩余 '+Math.max(0,u.cap-u.used)+' 次';$('avatar').textContent=u.name[0];$('who').textContent=u.name;$('usage').textContent='今日已用 '+u.used+' / '+u.cap+' 次';$('manage').hidden=!u.owner;$('badge').textContent=u.requests||'';controls();
}
async function enter(u){
 clearInterval(interval);clearInterval(tick);
 if(u.state==='pending')return pairing(u);
 paint(u);$('error').textContent='';$('code').textContent='';$('pending').hidden=true;
 $('gate').hidden=true;$('shell').hidden=false;
 let h=new Date().getHours();
 $('greeting').textContent=(h<6?'夜深了':h<11?'早上好':h<14?'中午好':h<18?'下午好':'晚上好')+'，今天想聊点什么？';
 fresh();await reload();interval=setInterval(()=>{if(!document.hidden)refresh()},20000)
}
const publicSite=location.hostname==='chat.example.invalid';
document.querySelector('.backHome').hidden=!publicSite;
$('account').onclick=$('profile').onclick=()=>{
 const box=node('div',null,'memberCard'),row=node('div',null,'row');
 const bar=node('progress');bar.max=me.cap;bar.value=Math.max(0,me.cap-me.used);
 bar.setAttribute('aria-label','今天剩余的对话次数');
 row.append(node('b',me.name),node('small',me.owner?'本机站长':'已核准会员'));
 box.append(row,node('strong',$('balance').textContent),bar,node('small','每日上限 '+me.cap+' 次 · 北京时间零点重置'));
 const els=[box,node('p','发起请求即计次。普通对话保存在家庭主机，站长可读取。临时对话不写入小栖历史。两种模式都会经 Magpie 发送至云端，服务商可能留存。')];
 if(publicSite){const link=node('a','← 返回站点首页','homeLink');link.href='https://home.example.invalid/';els.push(link)}
 if(!me.owner){
  const form=node('form',null,'nickLine'),input=node('input');
  input.value=me.name;input.required=true;input.maxLength=20;input.ariaLabel='修改昵称';
  form.append(input,node('button','保存昵称'));
  form.onsubmit=async e=>{e.preventDefault();try{paint(await request('rename',{name:input.value}));$('modal').close();toast('昵称已更新')}catch(e){toast(e.message)}};
  els.unshift(form);els.unshift(node('small','我的昵称'))
 }
 els.push(button(me.owner?'退出站长账号':'解除本机授权',logout,'solid'));modal('个人会员',...els)
};
function paintModel(){
 controls();const choice=me.models.find(m=>m.id===model);
 $('modelName').textContent=choice.name.split(' ')[0];
 $('model').title=choice.name;
 $('mode').textContent=temporary?'临时':'云端';
 document.querySelector('main footer').textContent=temporary?'临时对话 · 闲置 15 分钟后清除，云端可能留存。':'通过 Magpie 发送至云端模型，请勿输入敏感信息。'
}
function leaveThread(){
 clearTimeout(expiry);
 if(temporary&&current)request('forget',{id:current}).catch(()=>{});
 current=''
}
function armExpiry(){
 clearTimeout(expiry);
 if(temporary&&current)expiry=setTimeout(()=>{
  if(ctl){armExpiry();return}
  fresh();toast('临时对话已结束')
 },900000)
}
$('model').onclick=()=>{
 if(ctl)return toast('请先停止当前回复');
 const group=node('div',null,'choices'),label=node('label','临时对话','tempChoice'),check=node('input');
 check.type='checkbox';check.checked=temporary;check.id='temporary';label.append(check);
 for(const m of [...me.models].sort((a,b)=>Number(b.id==='astra')-Number(a.id==='astra'))){
  const b=button('',()=>{
   const temp=m.temporaryOnly||check.checked;
   $('modal').close();
   if(model===m.id&&temporary===temp)return;
   if(files.length||preparing)return toast('请先发送或移除附件，再切换模型');
   const draft=$('input').value;
   fresh();model=m.id;temporary=temp;paintModel();$('input').value=draft;sync()
  },'choice');
  b.disabled=m.id==='astra'&&emptyAstra();b.dataset.model=m.id;b.setAttribute('aria-pressed',String(m.id===model));
  const meta=node('span');meta.append(node('b',m.name),node('small',m.id==='astra'?'Codex · 临时 · '+remaining():m.temporaryOnly?'Codex · 仅临时':'WorkBuddy'));
  b.append(meta,node('strong',model===m.id?'✓':''));group.append(b)
 }
 modal('选择模型',node('p',emptyAstra()?'GPT-6.3 今日额度已用完，请选择其他模型。':'GPT-6.3 每人每天 5 次，全站合计 15 次。','roleHelp'),label,node('small','先设置临时模式，再点选模型。切换模型或模式会新建对话。'),group,
  node('small','临时对话不写入小栖历史，切换对话或闲置 15 分钟后清除。消息和近期上下文经 Magpie 发往云端，服务商可能留存。'))
};
function memberLabel(m){return m.note.trim()||'会员 #'+m.id}
async function members(list,feedback=''){
 try{
 const rows=list||await request('members');
 const top=node('section',null,'activate');
 const code=node('input');code.id='pairCode';code.inputMode='numeric';code.maxLength=10;code.placeholder='输入对方的 8 位配对码';code.autocomplete='off';code.ariaLabel='配对码';
 const target=node('select');target.id='linkMember';target.ariaLabel='选择关联会员';target.add(new Option('新建会员','0'));
 for(const m of rows.filter(m=>m.state==='active'))target.add(new Option('关联已有 · '+memberLabel(m)+(m.note?' · #'+m.id:''),m.id));
 function field(title,val,type='text'){
  const el=node('input'),label=node('label',title);el.type=type;el.value=val;
  if(type==='number'){el.min=1;el.max=200}else el.maxLength=120;
  label.append(el);return {el,label}
 }
 const note=field('站长备注 · 仅自己可见',''),cap=field('每日次数',30,'number');
 note.el.id='newNote';const warn=node('p','新设备可以查看该会员的全部对话，并共用次数。请先核实身份。');warn.hidden=true;
 target.onchange=()=>{note.label.hidden=cap.label.hidden=target.value!=='0';warn.hidden=target.value==='0'};
 const approve=button('确认配对',async()=>{
  const link=target.value!=='0';
  if(link&&!confirm('确认将这台设备关联到所选会员？它将能查看该会员已有的历史。'))return;
  approve.disabled=true;
  try{let out=await request('approve',{id:Number(target.value),link,code:code.value.trim(),cap:Number(cap.el.value),note:note.el.value});
    await refresh();await members(out,'已配对，对方会自动进入。')
  }catch(e){err.textContent=e.message}finally{approve.disabled=false}
 },'solid');
 code.onkeydown=e=>{if(e.key==='Enter')approve.click()};
 const err=node('p',null,'pairError');err.role='alert';
 top.append(node('h3','配对新设备'),code,target,note.label,cap.label,warn,approve,err);
 const els=rows.map(m=>{
  const box=node('details',null,'member'),buttons=node('div',null,'row');
  const cap=field('每日次数',m.cap,'number'),note=field('站长备注 · 仅自己可见',m.note);
  const result=node('p');result.role='status';
  async function change(state){
   if(state==='blocked'&&!confirm('停用后，所有已配对设备都会断开。确认停用？'))return;
   try{let out=await request('change',{id:m.id,state,cap:Number(cap.el.value),note:note.el.value});
    await members(out,state==='blocked'?'会员已停用':'会员设置已保存');refresh()}catch(e){result.textContent=e.message}}
  buttons.append(button(m.state==='blocked'?'重新启用':'保存修改',()=>change('active'),'solid'));
  if(m.state==='active')buttons.append(button('停用',()=>change('blocked'),'warn'));
  const summary=node('summary'),head=node('span'),nick=node('p',null,'detailNick'),more=node('span','详情','detailLink');
  head.append(node('b',memberLabel(m)),node('small',(m.note?'#'+m.id+' · ':'')+(m.state==='blocked'?'已停用':'今日已用 '+m.used+' / '+m.cap+' 次')));
  summary.append(head,more);
  let version=0;
  box.ontoggle=async()=>{
   const seq=++version;more.textContent=box.open?'收起':'详情';nick.textContent='';
   if(!box.open)return;
   nick.textContent='正在读取昵称…';
   try{const detail=await request('member-detail',{id:m.id});
    if(seq===version&&box.open)nick.textContent='会员昵称 · '+detail.name
   }catch(e){if(seq===version&&box.open)nick.textContent=e.message}
  };
  box.append(summary,nick,note.label,cap.label,buttons,result);return box
 });
 const add=node('details',null,'pairFold'),trigger=node('summary','配对新设备');
 top.querySelector('h3').remove();add.append(trigger,top);add.open=!rows.length||!!me.requests;
 const guard=button(me.guard.strict?'严格保护已开 · 点击切换为仅拒绝第 3 个任务':'第 3 个任务仅拒绝 · 点击开启严格保护',async()=>{
 if(!confirm(me.guard.strict?'切换为仅拒绝第 3 个任务？':'开启后，第 3 个并发任务会中断全部任务，退出全部会员并暂停服务。确认？'))return;
 try{paint(await request('guard-mode',{strict:!me.guard.strict}));await members(rows)}catch(e){toast(e.message)}
 },'roleHelp');
 modal('成员管理',node('p',feedback,'saved'),guard,add,node('h3','已有会员 · '+rows.length),...els);
 $('modal').scrollTop=0
 }catch(e){toast(e.message)}
}
$('manage').onclick=()=>members();
function closeSide(){$('shell').classList.remove('opened')}
$('veil').onclick=closeSide;
$('fold').onclick=()=>{closeSide();$('shell').classList.add('collapsed')};
$('expand').onclick=()=>{$('shell').classList.remove('collapsed');$('shell').classList.add('opened')};
function renderList(){
 const nav=$('history');nav.replaceChildren();
 for(let row of records.filter(r=>r.title.toLowerCase().includes($('find').value.toLowerCase()))){
  const item=node('div',null,current===row.id?'selected':'');
  let open=button(row.title,()=>read(row.id));open.title=row.title;
  let del=button('',()=>modal('删除这段对话？',node('p',row.title),button('确认删除',async()=>{
   try{await request('delete',{id:row.id});$('modal').close();if(row.id===current)fresh();await reload()}catch(e){toast(e.message)}
  },'solid')));
  del.innerHTML=icon('bin');del.ariaLabel='删除对话';item.append(open,del);nav.append(item)
 }
 if(!nav.childElementCount)nav.append(node('p',records.length?'没有找到匹配的对话':'对话会保存在这里'))
}
$('find').oninput=renderList;
async function reload(){records=await request('list');renderList()}
function fresh(){
 if(ctl)return toast('请先停止当前回复');readseq++;closeSide();leaveThread();resetFiles();paintModel();$('messages').replaceChildren();$('shell').classList.remove('talking');$('thread').hidden=true;$('input').value='';sync();renderList();if(innerWidth>800)$('input').focus()
}
$('fresh').onclick=$('new').onclick=fresh;
function talk(){$('shell').classList.add('talking');$('thread').hidden=false}
function bottom(){$('thread').scrollTop=$('thread').scrollHeight}
function message(role,text){
 const box=node('div',null,'msg '+role),body=node('div',text);
 if(role==='assistant'){const img=node('img');img.src=document.querySelector('.brand img').src;img.alt='小栖';box.append(img)}
 box.append(body);$('messages').append(box);return body
}
function finish(el,text){
 el.className='';el.replaceChildren();
 text.split('\x60\x60\x60').forEach((segment,i)=>{
  if(i%2){el.append(node('pre',segment.replace(/^[\w+-]*\n/,'')));return}
  segment.split('**').forEach((part,k)=>el.append(k%2?node('b',part):document.createTextNode(part)))
 });
 const copy=button('',async()=>{try{await navigator.clipboard.writeText(text);toast('已复制')}catch{toast('请长按文本手动复制')}});
 copy.ariaLabel='复制回复';copy.innerHTML=icon('copy');el.append(copy)
}
async function read(id){
 if(ctl)return toast('请先停止当前回复');let seq=++readseq;
 try{let rows=await request('read',{id});if(seq!==readseq)return;closeSide();leaveThread();resetFiles();model=records.find(c=>c.id===id).model;temporary=false;paintModel();current=id;talk();$('messages').replaceChildren();
 for(let row of rows){let el=message(row.role,row.content);if(row.role==='assistant')finish(el,row.content)}
 renderList();bottom()
 }catch(e){toast(e.message)}
}
function sync(){
 let inp=$('input');inp.style.height='auto';inp.style.height=inp.scrollHeight+'px';$('send').disabled=!ctl&&(preparing||(!files.length&&!inp.value.trim()));$('send').innerHTML=icon(ctl?'stop':'up');$('send').ariaLabel=ctl?'停止生成':'发送消息';$('count').textContent=inp.value.length>1800?inp.value.length+' / 2500':''
}
$('input').oninput=sync;
$('input').onkeydown=e=>{if(!e.isComposing&&e.key==='Enter'&&!e.shiftKey&&innerWidth>800){e.preventDefault();if(!ctl)$('composer').requestSubmit()}};
$('ideas').querySelectorAll('button').forEach(b=>b.onclick=()=>{$('input').value=b.dataset.prompt;sync();$('input').focus()});
$('composer').onsubmit=async e=>{
 e.preventDefault();if(ctl){ctl.abort();return}
 if(me.guard?.paused)return toast('聊天已暂停');if(model==='astra'&&emptyAstra())return toast('GPT-6.3 额度已用完');const text=$('input').value.trim();if(preparing||(!files.length&&!text))return;
 readseq++;ctl=new AbortController();talk();$('input').value='';sync();
 drawFiles();
 const label=files.map(f=>'▧ '+f.name).join('\n');
 const mine=message('user',[label,text].filter(Boolean).join('\n')),reply=message('assistant','正在思考…');reply.className='wait';bottom();
 let out='',done=false;
 try{
 const stream=await request('chat',{id:current,text,model,temporary,files:files.map(({kind,data})=>({kind,data}))},ctl.signal);
 const reader=stream.body.getReader(),decoder=new TextDecoder();let buf='';
 for(;;){
  let part=await reader.read();if(part.done)break;
  buf+=decoder.decode(part.value,{stream:true});let lines=buf.split('\n');buf=lines.pop();
  for(let l of lines){if(!l)continue;let v=JSON.parse(l);if(v.revoked)showGate(v.error);if(v.error)throw Error(v.error);
   if(v.text){let t=$('thread'),near=t.scrollHeight-t.scrollTop-t.clientHeight<100;out+=v.text;reply.className='';reply.textContent=out;if(near)bottom()}
   if(v.done){current=v.done;temporary=v.temporary;armExpiry();done=true}
  }
 }
 if(!done)throw Error('连接已断开，请重试');resetFiles();finish(reply,out);if(!temporary)await reload()
 }catch(err){
  if(!me)return;
  if(!done){reply.parentNode?.remove();mine.parentNode?.remove();if(!$('input').value)$('input').value=text;if(!current){$('shell').classList.remove('talking');$('thread').hidden=true}}
  toast(err.name==='AbortError'?'已停止，本次未保存':err.message)
 }finally{ctl=null;drawFiles();if(me)refresh()}
};
async function boot(){
 const ticket=location.hash.slice(1);history.replaceState(null,'','/');
 $('retry').disabled=true;
 try{await enter(await request(adminOrigin?(ticket?'owner':'me'):'device',ticket&&adminOrigin?{ticket}:{}))}
 catch(e){showGate(e.message)}finally{$('retry').disabled=false}
}
$('retry').onclick=boot;
;
'use strict';
const MB=1024*1024,docLimit=60000;
let files=[],preparing=false,fileBatch=0;
const formatBytes=n=>n<MB?Math.max(1,Math.round(n/1024))+' KB':(n/MB).toFixed(1)+' MB';
function resetFiles(){files=[];fileBatch++;preparing=false;drawFiles()}
function drawFiles(){
 const tray=$('tray');tray.replaceChildren();
 for(const f of files){
  const card=node('div',null,'upload');
  const preview=button('',()=>previewFile(f),'inspect');
  if(f.kind==='image'){
   const img=node('img');img.src='data:image/jpeg;base64,'+f.data;img.alt='';preview.append(img)
  }else preview.append(node('b',f.ext.toUpperCase(),'fileType'));
  const desc=node('span');desc.append(node('b',f.name),node('small',f.info));preview.append(desc);
  const remove=button('×',()=>{files=files.filter(x=>x!==f);drawFiles()},'removeFile');
  preview.type=remove.type='button';remove.ariaLabel='移除 '+f.name;remove.disabled=!!ctl||preparing;
  card.append(preview,remove);tray.append(card)
 }
 if(preparing)tray.append(node('small','正在本机处理附件…'));
 $('fileHint').hidden=!files.length;
 $('attach').disabled=preparing||!!ctl;
 sync()
}
function previewFile(f){
 const preview=node(f.kind==='image'?'img':'pre',null,'preview');
 if(f.kind==='image'){preview.src='data:image/jpeg;base64,'+f.data;preview.alt='预览'}else preview.textContent=f.data;
 modal('发送前预览',node('b',f.name,'fileTitle'),node('p',f.info),preview)
}
async function shrink(f){
 let bmp;
 try{bmp=await createImageBitmap(f,{imageOrientation:'from-image'})}
 catch{throw Error('这张图片无法解码，请换成 JPG、PNG 或 WebP')}
 try{
  if(bmp.width*bmp.height>80000000)throw Error('图片像素过高，请先裁剪至 8000 万像素以内');
  const c=document.createElement('canvas'),ctx=c.getContext('2d',{alpha:false});
  let ratio=Math.min(1,2048/Math.max(bmp.width,bmp.height));
  for(let q of [.90,.80,.70,.69,.68,.65]){
   c.width=Math.max(1,Math.round(bmp.width*ratio));c.height=Math.max(1,Math.round(bmp.height*ratio));
   ctx.fillStyle='white';ctx.fillRect(0,0,c.width,c.height);ctx.imageSmoothingQuality='high';
   ctx.drawImage(bmp,0,0,c.width,c.height);
   const blob=await new Promise(r=>c.toBlob(r,'image/jpeg',q));
   if(blob?.size<=1.5*MB){
    const url=await new Promise((ok,no)=>{let r=new FileReader();r.onload=()=>ok(r.result);r.onerror=no;r.readAsDataURL(blob)});
    return {kind:'image',data:url.split(',')[1],info:formatBytes(f.size)+' → '+formatBytes(blob.size)+' · '+c.width+'×'+c.height}
   }
   if(q<=.70)ratio*=.78
  }
  throw Error('无法压缩到 1.5 MB，请裁剪图片')
 }finally{bmp.close()}
}
async function pdfText(buffer){
 const lib=await import('/vendor/pdf.min.mjs');
 lib.GlobalWorkerOptions.workerSrc='/vendor/pdf.worker.min.mjs';
 const job=lib.getDocument({data:buffer,isEvalSupported:false,useWasm:false,disableFontFace:true,cMapUrl:location.origin+'/vendor/cmaps/',cMapPacked:true,stopAtErrors:true});
 job.onPassword=()=>job.destroy();
 let text='';
 try{
  const pdf=await job.promise;
  for(let p=1;p<=pdf.numPages;p++){
   if(p>300)throw Error('PDF 超过 300 页，请拆分后再上传');
   const page=await pdf.getPage(p),content=await page.getTextContent();
   text+=content.items.map(v=>(v.str||'')+(v.hasEOL?'\n':' ')).join('')+'\n';page.cleanup();
   if(text.length>docLimit)break
  }
  return text
 }finally{await job.destroy()}
}
function officeText(buffer,ext){
 const wanted={docx:/^word\/document\.xml$/,pptx:/^ppt\/slides\/slide\d+\.xml$/,xlsx:/^xl\/(sharedStrings|worksheets\/sheet\d+)\.xml$/}[ext];
 let size=0;
 const entries=fflate.unzipSync(new Uint8Array(buffer),{filter(entry){
  if(!wanted.test(entry.name))return false;
  size+=entry.originalSize;
  if(size>24*MB)throw Error('文档展开超过 24 MB，请拆分');
  return true
 }});
 const decoder=new TextDecoder(),parser=new DOMParser();
 function parse(data){
  const src=decoder.decode(data);
  if(/<!DOCTYPE|<!ENTITY/i.test(src))throw Error('文档包含不支持的 XML 声明');
  const xml=parser.parseFromString(src,'application/xml');
  if(xml.querySelector('parsererror'))throw Error('文档结构异常');
  return xml
 }
 const tags=(el,name)=>Array.from(el.getElementsByTagNameNS('*',name));
 const runs=el=>tags(el,'t').map(t=>t.textContent).join('');
 let s='',strings=[];
 for(const key of Object.keys(entries).sort((a,b)=>a.localeCompare(b,'en',{numeric:true}))){
  const xml=parse(entries[key]);
  if(key==='xl/sharedStrings.xml'){strings=tags(xml,'si').map(runs);continue}
  if(ext==='xlsx'){
   for(const row of tags(xml,'row')){
    for(const c of tags(row,'c')){
     const v=tags(c,'v')[0]?.textContent||'';
     s+=(c.getAttribute('t')==='s'?(strings[Number(v)]||''):v||runs(c))+'\t';
     if(s.length>docLimit)return s
    }
    s+='\n'
   }
  }else s+=tags(xml,'p').map(runs).join('\n')+'\n';
  if(s.length>docLimit)break
 }
 return s
}
async function documentFile(f,ext){
 const buffer=await f.arrayBuffer();
 let text='';
 if(ext==='pdf')text=await pdfText(buffer);
 else if(['docx','xlsx','pptx'].includes(ext)){
  if(!window.fflate)await new Promise((ok,no)=>{
   const script=document.createElement('script');script.src='/vendor/index.js';
   script.onload=ok;script.onerror=()=>no(Error('文档组件加载失败，请检查网络再试'));document.head.append(script)
  });
  text=officeText(buffer,ext)
 }
 else{
  const bytes=new Uint8Array(buffer);
  try{text=new TextDecoder(bytes[0]===255&&bytes[1]===254?'utf-16le':'utf-8',{fatal:true}).decode(buffer)}
  catch{text=new TextDecoder('gb18030',{fatal:true}).decode(buffer)}
  if(text.includes('\0'))throw Error('请使用纯文本文件')
 }
 text=text.trim();
 if(!text)throw Error('没有提取到文字，扫描件请作为图片发送');
 const left=docLimit-files.reduce((n,f)=>n+(f.kind==='text'?f.data.length:0),0);
 if(!left)throw Error('本次附件已达到 6 万字，请分开发送');
 let partial=text.length>left;
 if(partial&&!confirm('附件文字超出本次容量。仅发送前 '+left+' 字？取消可先拆分文件。'))return null;
 text=text.slice(0,left);
 if(/[\uD800-\uDBFF]$/.test(text))text=text.slice(0,-1);
 return {kind:'text',data:text,info:formatBytes(f.size)+' · '+(partial?'仅前 ':'')+text.length+' 字'}
}
async function addFiles(input){
 if(!input.length||preparing||ctl||!me||me.state!=='active')return;
 if(input.length+files.length>4)return toast('一次最多选 4 个附件');
 if(input.concat(files).reduce((n,f)=>n+f.size,0)>60*MB)return toast('附件合计不能超过 60 MB');
 const seq=++fileBatch;preparing=true;drawFiles();
 const ready=[];
 try{
  for(const f of input){
   if(!f.size)throw Error('无法添加空文件');
   let ext=f.name.split('.').pop().toLowerCase();
   let img=/^(jpg|jpeg|png|webp|avif|bmp|heic|heif)$/.test(ext);
   if(!img&&!/^(txt|csv|md|json|log|pdf|docx|xlsx|pptx|tsv)$/.test(ext))throw Error('仅支持静态图片、PDF、Office 新格式和文本');
   if(f.size>(img?30:20)*MB)throw Error(img?'原图最大 30 MB':'单个文档最大 20 MB');
   const item=img?await shrink(f):await documentFile(f,ext);
   if(fileBatch!==seq)return;
   if(item){Object.assign(item,{name:f.name,size:f.size,ext});files.push(item);ready.push(item)}
  }
 }catch(e){toast(e.message&&/[\u4e00-\u9fff]/.test(e.message)?e.message:'无法读取文件，请检查文件格式或移除文档密码')}
 finally{
  if(seq===fileBatch){
   preparing=false;
   if(ready.length&&!temporary){
    if(current&&!confirm('添加附件将新建临时对话，不会携带当前历史。继续吗？'))files=[];
    if(files.length){
     const draft=$('input').value,items=files;fresh();files=items;temporary=true;paintModel();$('input').value=draft
    }
   }
   drawFiles()
  }
 }
}
$('attach').onclick=()=>{
 modal('添加附件',node('p','图片每张最多 30 MB，自动转成 1.5 MB 以内的 JPEG。文档每个最多 20 MB。'),
 node('p','支持 JPG、PNG、WebP、PDF、DOCX、XLSX、PPTX 和纯文本。文档只提取文字，合计最多 6 万字。'),
 node('small','最多 4 个，共 60 MB。只在发送时上传处理后的内容。附件使用临时对话，新一批会替换上一批。'),
 button('选择图片或文件',()=>{$('modal').close();$('file').click()},'solid'))
};
$('file').onchange=()=>{const picked=Array.from($('file').files);$('file').value='';addFiles(picked)};
document.addEventListener('paste',e=>{if(e.clipboardData.files.length&&!$('modal').open){e.preventDefault();addFiles(Array.from(e.clipboardData.files))}});
for(const type of ['dragover','drop'])document.addEventListener(type,e=>{
 if(!e.dataTransfer.types.includes('Files'))return;
 e.preventDefault();if(type==='drop'&&!$('modal').open)addFiles(Array.from(e.dataTransfer.files))
});

boot();
