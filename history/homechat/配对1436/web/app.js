'use strict';
const $=s=>document.getElementById(s);
const paths={panel:'M5 4h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V6q0-2 2-2M9 4v16',edit:'M12 4H6a3 3 0 0 0-3 3v11a3 3 0 0 0 3 3h11a3 3 0 0 0 3-3v-6M17 3a2.5 2.5 0 0 1 4 4l-9 9-5 1 1-5z',search:'M17 10a7 7 0 1 1-14 0 7 7 0 0 1 14 0m-2 5 6 6',people:'M13 8a4 4 0 1 1-8 0 4 4 0 0 1 8 0M2 21v-2a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v2m0-17a4 4 0 0 1 0 8m2 3q4 0 4 6',more:'M5 12h.3M12 12h.3M19 12h.3',down:'m6 9 6 6 6-6',plus:'M5 12h14M12 5v14',up:'M12 20V4m-7 7 7-7 7 7',stop:'M6 6h12v12H6z',pen:'M4 20l1-5L17 3q4-1 4 4L9 19zM14 6l4 4M4 20h16',map:'M3 5l6-2 6 3 6-2v15l-6 2-6-3-6 2zM9 3v15M15 6v15',bulb:'M9 18h6M10 22h4M9 15c0-2-4-3-4-7a7 7 0 0 1 14 0c0 4-4 5-4 7z',book:'M12 6Q7 3 2 5v14q5-2 10 1 5-3 10-1V5q-5-2-10 1v14',close:'M6 6l12 12M6 18 18 6',bin:'M4 6h16m-12 0V3h8v3M6 6l1 15h10l1-15M10 10v7m4-7v7',copy:'M9 9h12v12H9zM15 6V3H3v12h3'};
function icon(id){return '<svg viewBox="0 0 24 24" aria-hidden="true" stroke="currentColor" stroke-width="'+(id==='more'?3:1.8)+'" fill="'+(id==='stop'?'currentColor':'none')+'" stroke-linecap="round" stroke-linejoin="round"><path d="'+paths[id]+'"/></svg>'}
document.querySelectorAll('[data-icon]').forEach(el=>el.insertAdjacentHTML('afterbegin',icon(el.dataset.icon)));
function node(tag,text,cls){let el=document.createElement(tag);if(text!=null)el.textContent=text;if(cls)el.className=cls;return el}
function button(text,fn,cls){const b=node('button',text,cls);b.onclick=fn;return b}
let me=null,joining=false,records=[],current='',ctl=null,timer,interval,readseq=0;
function toast(msg){if($('modal').open){$('notice').textContent=msg;return}
 $('toast').textContent=msg;$('toast').hidden=false;clearTimeout(timer);timer=setTimeout(()=>$('toast').hidden=true,3500)}
function modal(title,...els){$('heading').textContent=title;let notice=node('p');notice.id='notice';notice.role='alert';$('content').replaceChildren(...els,notice);$('modal').showModal()}
$('close').onclick=()=>$('modal').close();
async function request(action,data={},signal){
 const res=await fetch('/api/'+action,{method:'POST',headers:{'Content-Type':'application/json','X-Home':'1'},body:JSON.stringify(data),signal});
 if(!res.ok){let e=await res.json().catch(()=>({}));if(res.status===401&&action!=='login')showGate();throw Error(e.detail||'连接失败，请稍后再试')}
 return action==='chat'?res:res.json()
}
function showGate(){
 clearInterval(interval);me=null;current='';records=[];readseq++;$('modal').close();$('messages').replaceChildren();$('history').replaceChildren();$('input').value='';$('shell').hidden=true;$('gate').hidden=false;$('auth').hidden=false;$('pending').hidden=true;$('pass').value='';$('code').textContent='';$('error').textContent='';
}
function mode(join){joining=join;$('join').classList.toggle('sel',join);$('login').classList.toggle('sel',!join);$('enter').textContent=join?'提交申请':'登录';$('hint').hidden=!join;$('pass').autocomplete=join?'new-password':'current-password';$('error').textContent=''}
$('join').onclick=()=>mode(true);$('login').onclick=()=>mode(false);
$('auth').onsubmit=async e=>{
 e.preventDefault();$('enter').disabled=true;$('error').textContent='';
 try{await enter(await request(joining?'join':'login',{name:$('name').value,password:$('pass').value}))}
 catch(err){$('error').textContent=err.message}finally{$('enter').disabled=false}
}
async function logout(){try{await request('logout');location.replace('/')}catch(e){toast(e.message)}}
$('leave').onclick=logout;
async function refresh(){
 try{let u=await request('me');if(!me||u.state!==me.state)await enter(u);else paint(u)}
 catch(e){if(!me)$('error').textContent=e.message}
}
$('refresh').onclick=refresh;
function paint(u){
 me=u;$('balance').textContent='今日剩余 '+Math.max(0,u.cap-u.used)+' 次';$('avatar').textContent=u.name[0];$('who').textContent=u.name;$('usage').textContent='今日已用 '+u.used+' / '+u.cap+' 次';$('manage').hidden=!u.owner;$('badge').textContent=u.requests||'';
}
async function enter(u){
 clearInterval(interval);paint(u);$('pass').value='';$('error').textContent='';
 if(u.state==='pending'){
  $('gate').hidden=false;$('auth').hidden=true;$('pending').hidden=false;$('code').textContent=u.code;interval=setInterval(refresh,6000);return
 }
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
 const els=[box,node('p','发起请求即计次。对话保存在家庭主机，主机管理者可读取，请勿发送敏感信息。')];
 if(publicSite){const link=node('a','← 返回站点首页','homeLink');link.href='https://home.example.invalid/';els.push(link)}
 els.push(button('退出登录',logout,'solid'));modal('个人会员',...els)
};
$('model').onclick=()=>modal('Qwen4 · 本地对话',node('p','由家庭主机运行 Qwen4 35B。只支持文字，不会操作你的电脑。每条最多 2500 字，每个对话最多 50 轮。'),node('p','主机空闲后模型会休眠，第一条回复可能稍慢。'));
async function members(list){
 try{
 const rows=list||await request('members');
 const els=rows.map(m=>{
  const box=node('section',null,'member'),group=node('div',null,'row'),buttons=node('div',null,'row');
  const cap=node('input'),code=node('input');cap.type='number';cap.min=1;cap.max=200;cap.value=m.cap;
  const a=node('label','每日上限');a.append(cap);group.append(a);
  if(m.verify){let b=node('label','六位申请码');code.inputMode='numeric';code.maxLength=6;b.append(code);group.append(b)}
  async function change(state){try{let out=await request('change',{id:m.id,state,cap:Number(cap.value),code:code.value.trim()});await members(out);refresh()}catch(e){toast(e.message)}}
  buttons.append(button(m.state==='pending'?'核对并批准':m.state==='blocked'?'重新启用':'保存限额',()=>change('active'),'solid'));
  if(m.state!=='blocked')buttons.append(button(m.state==='pending'?'拒绝':'停用',()=>change('blocked'),'warn'));
  box.append(node('b',m.name+' · '+({active:'已批准',pending:'待审核',blocked:'已停用'})[m.state]),node('p','今天已用 '+m.used+' 次'),group,buttons);return box
 });
 modal('成员管理',node('p',rows.length?'请与家人私下核对申请码。每人每天最多 200 次。':'还没有成员。家人申请后，会出现在这里。'),button('刷新列表',()=>members()),...els)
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
 if(ctl)return toast('请先停止当前回复');readseq++;closeSide();current='';$('messages').replaceChildren();$('shell').classList.remove('talking');$('thread').hidden=true;$('input').value='';sync();renderList();if(innerWidth>800)$('input').focus()
}
$('fresh').onclick=$('new').onclick=fresh;
function talk(){$('shell').classList.add('talking');$('thread').hidden=false}
function bottom(){$('thread').scrollTop=$('thread').scrollHeight}
function message(role,text){
 const box=node('div',null,'msg '+role),body=node('div',text);
 if(role==='assistant'){const img=node('img');img.src='/logo.svg';img.alt='小栖';box.append(img)}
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
 try{let rows=await request('read',{id});if(seq!==readseq)return;closeSide();current=id;talk();$('messages').replaceChildren();
 for(let row of rows){let el=message(row.role,row.content);if(row.role==='assistant')finish(el,row.content)}
 renderList();bottom()
 }catch(e){toast(e.message)}
}
function sync(){
 let inp=$('input');inp.style.height='auto';inp.style.height=inp.scrollHeight+'px';$('send').disabled=!ctl&&!inp.value.trim();$('send').innerHTML=icon(ctl?'stop':'up');$('send').ariaLabel=ctl?'停止生成':'发送消息';$('count').textContent=inp.value.length>1800?inp.value.length+' / 2500':''
}
$('input').oninput=sync;
$('input').onkeydown=e=>{if(!e.isComposing&&e.key==='Enter'&&!e.shiftKey&&innerWidth>800){e.preventDefault();if(!ctl)$('composer').requestSubmit()}};
$('ideas').querySelectorAll('button').forEach(b=>b.onclick=()=>{$('input').value=b.dataset.prompt;sync();$('input').focus()});
$('attach').onclick=()=>$('file').click();
$('file').onchange=async()=>{const f=$('file').files[0];if(!f)return;$('file').value='';if(!/\.(txt|md|csv)$/i.test(f.name)||f.size>12000)return toast('仅支持 2500 字以内的 TXT、MD 或 CSV');let s=await f.text();if(s.length+$('input').value.length>2500)return toast('加入后超出 2500 字');$('input').value+=s;sync();$('input').focus()};
$('composer').onsubmit=async e=>{
 e.preventDefault();if(ctl){ctl.abort();return}
 const text=$('input').value.trim();if(!text)return;
 readseq++;ctl=new AbortController();talk();$('input').value='';sync();
 const mine=message('user',text),reply=message('assistant','正在思考…');reply.className='wait';bottom();
 let out='',done=false;
 try{
 const stream=await request('chat',{id:current,text},ctl.signal);
 const reader=stream.body.getReader(),decoder=new TextDecoder();let buf='';
 for(;;){
  let part=await reader.read();if(part.done)break;
  buf+=decoder.decode(part.value,{stream:true});let lines=buf.split('\n');buf=lines.pop();
  for(let l of lines){if(!l)continue;let v=JSON.parse(l);if(v.error)throw Error(v.error);
   if(v.text){let t=$('thread'),near=t.scrollHeight-t.scrollTop-t.clientHeight<100;out+=v.text;reply.className='';reply.textContent=out;if(near)bottom()}
   if(v.done){current=v.done;done=true}
  }
 }
 if(!done)throw Error('连接已断开，请重试');finish(reply,out);await reload()
 }catch(err){
  if(!done){reply.parentNode?.remove();mine.parentNode?.remove();if(!$('input').value)$('input').value=text;if(!current){$('shell').classList.remove('talking');$('thread').hidden=true}}
  toast(err.name==='AbortError'?'已停止，本次未保存':err.message)
 }finally{ctl=null;sync();if(me)refresh()}
};
(async()=>{
 let ticket=location.hash.slice(1);history.replaceState(null,'','/');
 try{await enter(ticket?await request('owner',{ticket}):await request('me'))}
 catch(e){showGate();if(ticket||!e.message.includes('重新登录'))$('error').textContent=e.message}
})();
