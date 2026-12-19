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
