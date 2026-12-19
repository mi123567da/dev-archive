from takes import *
import urllib.parse
ART=OUT/'版式';ART.mkdir(exist_ok=True)
STYLE=r'''
@font-face{font-family:Book;src:url('@@版式/Text.woff') format('woff');font-display:swap}
@font-face{font-family:Print;src:url('@@版式/Title.woff') format('woff');font-display:swap}
:root{--paper:#f9f5ea;--light:#fffdf5;--ink:#122426;--night:#0c1b20;--violet:#172b33;--oil:#20383e;--label:#50615c;--dim:#b6c8c6;--rule:#d7d1bf;--drule:#496068;--gold:#f3cd88;--red:#a43921;--red2:#7c2817;--cyan:#92ccd4;--shade:#02101ad9;--grad:#08182000;--stamp:#a13b26;--title:Print,'STKaiti',KaiTi,serif;--body:Book,'PingFang SC','微软雅黑',sans-serif;--max:1312px}
*{box-sizing:border-box}
body{margin:0;background:var(--paper);color:var(--ink);font-family:var(--body);font-size:15px;line-height:1.7;font-variant-numeric:tabular-nums}
a{color:inherit;text-decoration:none}a:hover{text-decoration:underline;text-underline-offset:4px}button,input,select,textarea{color:inherit;font:inherit;border-radius:0}button,select{cursor:pointer}
button{border:0;background:transparent;padding:0;text-align:inherit}button:disabled{opacity:.52;cursor:default}
:focus-visible{outline:3px solid var(--cyan);outline-offset:4px}
button,a{touch-action:manipulation}
p,figure,h1,h2,h3{margin:0}h1,h2,h3{font-family:var(--title);font-weight:normal;line-height:1.22;text-wrap:balance}
h1{font-size:clamp(36px,4vw,60px)}h2{font-size:clamp(27px,3vw,39px)}h3{font-size:25px}
img,video{display:block;width:100%;height:auto}img{color:var(--label)}
.page{max-width:var(--max);margin:auto;padding:0 clamp(18px,5vw,66px)}
.top{color:var(--light);background:var(--night)}
nav{display:flex;align-items:center;gap:clamp(14px,2.6vw,40px);min-height:66px;padding:10px 0;font-size:14px}
.brand{display:inline-flex;align-items:center;gap:14px;margin-right:auto;color:var(--gold);letter-spacing:.15em}
.brand img{width:60px;height:38px;object-fit:contain}.brand span{border-left:1px solid var(--drule);padding-left:14px}
nav a:hover,.footer a:hover{color:var(--gold)}
.kicker{font-size:12px;letter-spacing:.16em;color:var(--red);font-weight:600}
.dark .kicker{color:var(--gold)}
.btn{display:inline-flex;align-items:center;justify-content:center;gap:8px;min-height:43px;border:1px solid var(--rule);font-size:14px;padding:9px 17px;color:var(--ink);line-height:1.42;transition:color 140ms,background 140ms;text-align:center}
.btn:hover{background:var(--light);border-color:var(--ink);text-decoration:none}
.btn.main,.btn[aria-pressed=true]{background:var(--red);border-color:var(--red);color:var(--light)}
.btn.main:hover,.btn[aria-pressed=true]:hover{background:var(--red2)}
.dark .btn{color:var(--light);border-color:var(--drule)}
.dark .btn:hover{color:var(--ink);background:var(--light)}
.dark .btn.main{background:var(--gold);border-color:var(--gold);color:var(--ink)}
.dark .btn.main:hover{background:var(--light)}
.dark{background:var(--night);color:var(--light)}
.row{display:flex;align-items:center;flex-wrap:wrap;gap:10px}
.sub{font-size:13px;line-height:1.7;color:var(--label)}.dark .sub{color:var(--dim)}
.small{font-size:12px;letter-spacing:.08em}
.spacer{flex-grow:1}
.footer{color:var(--dim);background:var(--night);margin-top:64px;font-size:13px}
.footer .page{display:flex;flex-wrap:wrap;align-items:center;gap:24px;padding-block:30px}
.footer b{color:var(--gold);margin-right:auto}.footer a{font-size:13px}
.underline{color:var(--red);text-decoration:underline;text-underline-offset:3px}
.dark .underline{color:var(--gold)}
dialog{padding:0;border:0;max-width:min(92vw,850px);width:100%;max-height:90dvh;color:var(--ink);background:var(--paper)}
dialog::backdrop{background:var(--shade)}
dialog[open]{display:flex;flex-direction:column}
dialog header{display:flex;align-items:center;gap:16px;justify-content:space-between;background:var(--night);padding:12px 20px;color:var(--light)}
dialog header button{font-size:21px;line-height:1;min-height:38px;min-width:44px;text-align:center;border:1px solid var(--drule);color:var(--light)}
dialog video{max-height:72dvh;background:var(--night);aspect-ratio:16/9}
dialog .content{padding:24px;overflow:auto}dialog p{font-size:14px}
dialog textarea{width:100%;display:block;margin-top:18px;height:40dvh;padding:14px;background:var(--light);border:1px solid var(--rule)}
#toast{position:fixed;left:50%;bottom:24px;transform:translateX(-50%);width:max-content;max-width:90vw;background:var(--ink);color:var(--light);padding:10px 23px;box-shadow:0 8px 35px var(--shade);z-index:40}
#toast:empty{display:none}
pre{font-family:var(--body);font-size:14px;line-height:1.9;white-space:pre-wrap;overflow-wrap:anywhere}
summary{cursor:pointer}
[hidden]{display:none!important}::selection{background:var(--gold);color:var(--night)}
@media(max-width:760px){nav{font-size:13px;min-height:56px;gap:15px}.brand{gap:10px}.brand img{width:48px}.brand span{padding-left:10px}body{font-size:14px}.footer .page{gap:17px;row-gap:12px}.footer b{width:100%}.footer{margin-top:40px}}
@media(max-width:540px){.wide{display:none}.btn{padding:9px 12px}.brand span{display:none}dialog .content{padding:16px}.footer a{font-size:12px}dialog header{padding:9px 12px}}
@media(prefers-reduced-motion:reduce){*,*:before,*:after{animation:none!important;transition:none!important;scroll-behavior:auto!important}}
'''
JS=r'''
const $=id=>document.getElementById(id),all=sel=>Array.from(document.querySelectorAll(sel));
function esc(s){return String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))}
const tm=s=>String(Math.floor(s/60)).padStart(2,'0')+':'+String(s%60).padStart(2,'0');
let timeout;
function tell(s){clearTimeout(timeout);$('toast').textContent=s;timeout=setTimeout(()=>$('toast').textContent='',2750)}
function showManual(v){$('copytext').value=v;$('manual').showModal();$('copytext').focus();$('copytext').select()}
async function copyWords(v,id='提示词'){
 try{await navigator.clipboard.writeText(v)}catch(e){
  let t=document.createElement('textarea');t.value=v;t.style.position='fixed';t.style.top='0';t.style.left='-300vw';
  document.body.append(t);t.focus();t.select();let ok=false;
  try{ok=document.execCommand('copy')}catch(e){}t.remove();
  if(!ok){showManual(v);return}
 }
 tell(id+'已复制')
}
function saveText(name,v){
 const blob=new Blob(['\uFEFF',v],{type:'text/plain;charset=utf-8'}),href=URL.createObjectURL(blob),l=document.createElement('a');
 l.href=href;l.download=name;document.body.append(l);l.click();l.remove();setTimeout(()=>URL.revokeObjectURL(href),18000)
}
for(const el of all('dialog')){
 el.querySelector('.x').onclick=()=>el.close();
 el.addEventListener('click',e=>{if(e.target===el&&e.clientX>=0){const r=el.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)el.close()}})
}
const mv=$('player'),stage=$('cinema');
function play(src,title,at=0){
 document.querySelectorAll('video,audio').forEach(v=>v.pause());
 $('cinemaTitle').textContent=title;$('external').href=src;mv.src=src;
 if(at)mv.currentTime=at;
 if(!stage.open)stage.showModal();
 mv.play().catch(()=>{})
}
stage.addEventListener('close',()=>{mv.pause();mv.removeAttribute('src');mv.load()});
document.addEventListener('click',e=>{
 let src=e.target.closest('[data-film]');
 if(src)play(src.dataset.film,src.dataset.caption||src.textContent.trim(),Number(src.dataset.seek||0))
})
'''
def template(path,title,desc,body,css,js='',data=None,prefix='',nav=None):
 place=ART/'片名.png'
 shutil.copyfile(WD/'edit/title.png',place)
 navs=nav or [('打开礼物.html','放映厅'),('导演手册.html','导演手册'),('结构图.pdf','结构图')]
 def ln(n):return ''.join(f'<a href="{prefix+u}">{v}</a>'for u,v in n)
 mark=f'<a class="brand" href="{prefix}打开礼物.html" aria-label="劈山 放映厅"><img src="{prefix}版式/片名.png" alt="劈山"><span>{title}</span></a>'
 head='<div class="top"><div class="page"><nav>'+mark+ln(navs)+'</nav></div></div>'
 foot='<footer class="footer"><div class="page"><b>劈山　/　十九章　·　十五分二十四秒</b>'+ln([('打开礼物.html','回放映厅'),('导演手册.html','导演手册'),('开拍清单.html','开拍清单'),('两道门/Flow试拍笔记.html','试拍笔记'),('声音/声音署名.txt','声音署名')])+'</div></footer>'
 dial='''<div role="status" id="toast" aria-live="polite"></div>
 <dialog id="cinema" aria-labelledby="cinemaTitle"><header><span id="cinemaTitle"></span><a class="spacer" id="external" target="_blank" rel="noopener" style="text-align:right;font-size:12px">单独打开 ↗</a><button class="x" aria-label="关闭放映">×</button></header><video playsinline controls preload="none" id="player"></video></dialog>
 <dialog id="manual" aria-label="手动复制"><header>复制全文<button class="x" aria-label="关闭文字弹窗">×</button></header><div class="content"><p>浏览器限制了自动复制。下方已选中全文，按 Ctrl+C，或在手机上长按复制。</p><textarea aria-label="已选中全文" readonly id="copytext"></textarea></div></dialog>'''
 d=json.dumps(data,ensure_ascii=False,separators=(',',':')).replace('<',r'\u003c')
 page=f'''<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>劈山 · {title}</title><meta name="description" content="{clean(desc)}">
<style>{STYLE.replace('@@',prefix)}{css}</style></head><body>{head}{body}{foot}{dial}
<script type="application/json" id="payload">{d}</script>
<script>'use strict';const D=JSON.parse(document.getElementById('payload').textContent);
{JS}
{js}</script></body></html>'''
 path.write_text(page,encoding='utf8')
 print(path.name,path.stat().st_size)
def listpage(sheets):
 css=r'''
select,input[type=search]{border:1px solid var(--rule);color:var(--ink);background:var(--light);min-height:43px;padding:8px 13px;max-width:100%}
.mast{display:grid;grid-template-columns:minmax(0,1.25fr) minmax(300px,1fr);align-items:center;gap:4%;padding-block:24px 30px;overflow:hidden;border-top:1px solid var(--drule)}
.mast h1{font-size:clamp(34px,3.45vw,48px);margin:12px 0 16px;color:var(--light)}
.mast .sub{max-width:480px;font-size:14px}
.mastlinks{margin-top:20px;gap:23px}
.mast figcaption{color:var(--dim);font-size:11px;padding-top:6px;letter-spacing:.07em}
.mast figure{align-self:center;position:relative}
.mast figure img{max-height:234px;object-fit:cover;object-position:50% 45%}
.figbtn{width:100%;display:block} .figbtn:hover img{outline:1px solid var(--gold);outline-offset:-1px}
.presets{padding-block:25px 17px;display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:13px}
.group{display:flex;align-items:center;flex-wrap:wrap;gap:0}
.group button:not(:first-child){border-left-width:0}
.group button[aria-pressed=true]{border-color:var(--ink);background:var(--ink)}
.group .btn{font-size:14px;padding-inline:18px}
.count{display:flex;justify-content:space-between;align-items:start;border-top:1px solid var(--rule);gap:28px;padding:18px 0 19px}
.counter{display:grid;grid-template-columns:repeat(3,minmax(0,auto));gap:clamp(28px,5vw,86px)}
.counter b{font-family:var(--title);font-weight:400;font-size:34px;color:var(--red);display:block;line-height:1.28}
.counter p{color:var(--label);font-size:13px;white-space:nowrap}
.meter{min-width:280px;width:34%}
.tape{display:flex;height:8px;margin:9px 0;background:var(--rule)}
.tape span{height:100%;background:var(--ink);transition:width .2s}.tape span:first-child{width:6.666667%;background:var(--red)}
.calc{font-size:13px;padding:11px 0 14px;border-top:1px solid var(--rule);border-bottom:1px solid var(--rule);color:var(--label)}
.calc p{max-width:970px;margin-top:12px}
.calc .row{margin-top:16px;gap:18px}
.calc input{width:86px;padding:3px 8px;background:var(--light);border:1px solid var(--rule)}
#credit{font-size:15px;color:var(--red)}
.layout{display:grid;grid-template-columns:minmax(330px,39%) minmax(0,1fr);gap:4%;padding-top:30px;align-items:start}
.listpane{position:sticky;top:10px}
.filters{display:grid;grid-template-columns:minmax(0,1fr) 120px;gap:8px}
#items{max-height:clamp(480px,75vh,880px);overflow:auto;padding-right:9px;scrollbar-color:var(--label) var(--paper);overscroll-behavior-y:contain}
.it{display:flex;gap:8px;align-items:center;padding:5px 4px;border-bottom:1px solid var(--rule)}
.it input{width:19px;height:19px;accent-color:var(--red);cursor:pointer}
.it button{display:flex;align-items:center;gap:13px;flex:1;min-width:0;padding:7px 6px}
.it img{width:78px;aspect-ratio:16/9;object-fit:cover;flex:none}
.it b,.it .sub{display:block}.it b{font-weight:400;font-size:15px}.it .sub{font-size:11.5px}
.it:hover{background:var(--light)}
.it.active{background:var(--oil);color:var(--light)}.it.active .sub{color:var(--dim)}
.it .grade{margin-left:auto;min-width:18px;font-size:12px;color:var(--red)}.it.active .grade{color:var(--gold)}
.listtop{display:flex;justify-content:space-between;gap:12px;padding:10px 1px 8px;align-items:center}
.listtop button{font-size:12px;color:var(--red)}
.panel h2{font-size:30px;margin:4px 0 10px}
.topline{display:flex;justify-content:space-between;gap:14px;align-items:center}
.refstrip{display:grid;grid-template-columns:repeat(var(--refs),minmax(0,1fr));gap:10px;margin-block:18px 10px}
.refstrip img{aspect-ratio:16/9;object-fit:contain;background:var(--night)}
.refstrip a:hover img{outline:2px solid var(--red);outline-offset:1px}
.refstrip figcaption{font-size:12px;overflow-wrap:anywhere;margin-top:4px}
.reason{padding:14px 0;color:var(--label);border-bottom:1px solid var(--rule)}
.notes{font-size:14px;margin-bottom:17px}
.clips{display:flex;flex-direction:column;gap:17px}
.clip{background:var(--light);border-left:3px solid var(--red);padding:18px 20px}
.clip pre{margin-bottom:0}.clip summary{color:var(--red);font-size:14px}
.clip details{margin-top:13px}.clip .row{margin-bottom:9px}
.links{margin-top:16px;display:flex;flex-wrap:wrap;gap:8px 24px;color:var(--red);font-size:13px}
#backlist{display:none}
@media(max-width:960px){.mast .sub{font-size:13px}.count{gap:20px}.counter{gap:22px}.meter{width:44%}.counter b{font-size:31px}.layout{gap:25px;grid-template-columns:minmax(276px,36%) minmax(0,1fr)}.filters{grid-template-columns:1fr}.it img{width:62px}.it button{gap:8px}.refstrip{gap:6px}.panel h2{font-size:27px}.topline{flex-wrap:wrap}.group .btn{font-size:13px;padding-inline:12px}}
@media(max-width:740px){.mast{grid-template-columns:1fr;padding-block:22px}.mast figure{display:none}.mastlinks{gap:14px}.layout{grid-template-columns:1fr;gap:24px;padding-top:20px}.listpane{position:static}.counter{width:100%;gap:8px}.count{display:block}.meter{width:100%;margin-top:16px;min-width:0}.counter p{font-size:12px}.counter b{font-size:26px}.counter div:nth-child(2){text-align:center}.counter div:last-child{text-align:right}.presets{padding:18px 0 13px}.it img{width:79px}#items{max-height:320px;overscroll-behavior-y:auto}.filters{grid-template-columns:minmax(0,1fr) 110px}.group{display:grid;width:100%;grid-template-columns:repeat(4,minmax(0,1fr))}.group .btn{padding:6px 1px}#backlist{display:block;color:var(--red);margin-bottom:9px;font-size:13px}.panel{padding-top:8px}.clip{padding:14px}.refstrip figcaption{font-size:11px}.refstrip{gap:6px}.topline .btn{font-size:13px}.mast h1{font-size:34px}}
@media(max-width:382px){.mast h1{font-size:30px}.it img{width:61px}.counter p{font-size:11px}.counter b{font-size:24px}.group .btn{font-size:12px}.filters{grid-template-columns:minmax(0,1fr) 95px}}
'''

 body=r'''
<section class="dark"><div class="page"><div class="mast">
<div><div class="kicker">制作手记　 /　投片顺序</div>
<h1>两道门拍好了。<br>下一镜，看他的手。</h1>
<p class="sub">接父亲抵住门框的右掌，再对照两次落斧。选好镜头，打开原图，复制提示词。这里不连接生成平台，也不会扣费。</p>
<div class="row mastlinks"><button class="btn main" data-film="两道门.mp4">▷　看已拍的 16 秒</button><a class="underline" href="两道门/Flow试拍笔记.html">五次试拍记录</a></div></div>
<figure><button class="figbtn" data-film="劈山.mp4" data-caption="1904　手还在抖" data-seek="838"><img src="预览/HAND.jpg" alt="从正片的右掌特写开始播放"></button><figcaption>1904　/　13:58　　手还在抖，脚不再退。</figcaption></figure>
</div></div></section>
<main class="page">
<section class="presets"><div class="group" aria-label="镜头预选">
<button class="btn" data-set="four">先拍四镜</button><button class="btn" data-set="a">余下 A 档</button><button class="btn" data-set="ab">余下 A+B</button><button class="btn" data-set="none">清空</button></div>
<div class="row"><button id="get" class="btn main">导出所选提示词</button><button id="getcsv" class="btn">导出表格</button></div></section>
<section class="count" aria-label="所选合计">
<div class="counter" aria-live="polite"><div><b id="use">0 镜</b><p>所选镜头</p></div><div><b id="sum">00:00</b><p id="seconds">成片净用</p></div><div><b id="tries">0 条</b><p id="rawSeconds">每条 8 秒</p></div></div>
<div class="meter"><div class="row sub"><span>含已投的 5 条</span><span class="spacer"></span><b id="budget"></b></div><div class="tape" aria-hidden="true"><span></span><span id="fill"></span></div><div class="sub" id="extra"></div></div></section>
<details class="calc"><summary>细看生成时长与积分估算　·　已扣除 0205 和 1903</summary>
<p>入选的两段已剪成 16 秒。五次试拍共生成 40 秒，使用 50 点。余下 A 档 23 镜用 171 秒，A+B 共 63 镜用 460 秒。全选这两档，加上入选门戏，能剪出 7 分 56 秒。其余 61 镜优先沿用现有分镜，去 <a class="underline" href="导演手册.html">导演手册</a> 看 C 档。</p>
<p>这里按每次生成 8 秒估算。1502 需要两次，1914 留 2 秒做后期淡黑，所以余下 63 镜共投 64 条，生成 512 秒。若连已试拍的 40 秒都计入，仍可重试 5 条 8 秒，总计 592 秒。每次失败也计入更稳妥。不同模型与时长的实际消耗以平台提交页为准。</p>
<div class="row"><label>每次积分　<input id="cost" type="number" min="0" step="any" max="100000" value="10"></label><output id="credit"></output></div>
<p>预填值取自本次 Veo 3.1 Lite 试拍。这里只估所选新任务，每条一次，不含重试。切换预选会重置勾选，点击导出即可在本地保留本轮选择。</p></details>
<div class="layout">
<section class="listpane" id="finder" aria-label="待生成镜头">
<div class="filters"><input id="search" type="search" placeholder="搜镜号、人物或场景" aria-label="搜索待生成镜头">
<select id="filter" aria-label="筛选档位"><option value="all">全部待拍</option><option value="pick">只看勾选</option><option value="A">只看 A 档</option><option value="B">只看 B 档</option></select></div>
<div class="listtop"><span class="sub" id="result"></span><button id="reset">清除筛选</button></div>
<div id="items"></div></section>
<article id="detail" class="panel" aria-label="本镜用图与提示词" tabindex="-1"></article>
</div>
</main>'''
 js=r'''
const shots=D.shots,byId=new Map(shots.map(x=>[x.id,x]));
const bySet={four:D.four,a:shots.filter(x=>x.tier==='A').map(x=>x.id),ab:shots.map(x=>x.id),none:[]};
let selected=new Set(D.four),current=shots[0],shown=shots;
function sums(){
 let list=shots.filter(x=>selected.has(x.id));let secs=list.reduce((v,s)=>v+s.dur,0), n=list.reduce((v,s)=>v+s.clips.length,0);
 let total=40+8*n;const spare=Math.floor((599-total)/8);
 $('use').textContent=list.length+' 镜';$('sum').textContent=tm(secs);
 $('seconds').textContent='成片用 '+secs+' 秒';$('tries').textContent=n+' 条';
 $('rawSeconds').textContent='生成 '+n*8+' 秒';
 $('budget').textContent=tm(total)+' / 10:00';$('fill').style.width=(8*n/6)+'%';
 $('extra').textContent='严格少于 10 分钟，还可试 '+spare+' 条 8 秒。';
 const rate=Number($('cost').value);
 $('credit').textContent=$('cost').value!=='' && rate>=0 && rate<=100000?'估计新用 '+Number((n*rate).toFixed(2))+' 点':'请填每次积分';
 all('[data-set]').forEach(b=>{const g=bySet[b.dataset.set];b.setAttribute('aria-pressed',String(g.length===selected.size&&g.every(v=>selected.has(v))))});
 for(const id of ['get','getcsv'])$(id).disabled=!n;
}
function setPicked(i,yes){if(yes)selected.add(i);else selected.delete(i);sums();syncCheck();if($('filter').value==='pick')renderList()}
function syncCheck(){
 for(const n of all('[data-pick]'))n.checked=selected.has(n.dataset.pick);
 if($('addThis')){$('addThis').textContent=selected.has(current.id)?'移出清单':'加入清单';$('addThis').setAttribute('aria-pressed',String(selected.has(current.id)))}
}
function renderList(){
 const q=$('search').value.trim().normalize('NFKC').toLowerCase(),f=$('filter').value;
 shown=shots.filter(s=>(f==='all'||(f==='pick'?selected.has(s.id):s.tier===f))&&(!q||[s.id,s.name,s.prompt,s.chapter,s.why,s.refs.join(' ')].join(' ').toLowerCase().includes(q)));
 $('result').textContent='待拍 '+shown.length+' 镜　/　勾选加入清单';
 $('items').innerHTML=shown.map(s=>'<div class="it'+(s.id===current.id?' active':'')+'" id="it'+s.id+'"><input type="checkbox" data-pick="'+s.id+'" aria-label="勾选 '+s.id+' '+esc(s.name)+'"><button data-show="'+s.id+'"><img loading="lazy" src="预览/'+s.refs[0]+'.jpg" alt=""><span><span class="sub">'+s.id+'　'+s.dur+' 秒　'+tm(s.start)+'</span><b>'+esc(s.name)+'</b></span><span class="grade">'+s.tier+'</span></button></div>').join('')||'<p class="reason">当前没有匹配的待拍镜头。试拍过的 0205、1903 已收入 <a class="underline" href="两道门/Flow试拍笔记.html">试拍笔记</a>。</p>';
 syncCheck()
}
function openCard(s,focus=false){
 current=s;
 for(const n of all('.it'))n.classList.toggle('active',n.id==='it'+s.id);
 $('detail').innerHTML='<button id="backlist">↑　回到选镜</button><div class="topline"><div><div class="kicker">'+s.id+'　 /　'+esc(s.chapter)+'　 /　'+s.tier+' 档</div><h2>'+esc(s.name)+'</h2></div><button id="addThis" class="btn"></button></div>'+
 '<p class="sub">'+esc(s.lens)+'</p><p class="reason">'+esc(s.why)+'</p>'+
 '<div class="refstrip" style="--refs:'+s.refs.length+'">'+s.refs.map(r=>'<a href="参考图/'+r+'.png" target="_blank" rel="noopener" title="打开 '+esc(D.names[r])+' 原图"><figure><img src="预览/'+r+'.jpg" alt="'+esc(D.names[r])+'"><figcaption>'+r+'　↗</figcaption></figure></a>').join('')+'</div>'+
 '<p class="notes">'+esc(s.refnote)+'</p><div class="clips">'+s.clips.map((a,i)=>'<div class="clip"><div class="row"><strong>'+a.id+'　固定 8 秒</strong><div class="spacer"></div><button class="btn main" data-copyn="'+i+'">复制 8 秒提示词</button></div><p class="sub">'+esc(a.cut)+'</p><details'+(i===0?' open':'')+'><summary>查看提示词</summary><pre>'+esc(a.take)+'</pre></details></div>').join('')+'</div>'+
 '<div class="links"><button id="copyBase">复制成片原词 · '+s.dur+' 秒</button><a href="导演手册.html#'+s.id+'">回分镜台看此镜 ↗</a><button data-film="劈山.mp4" data-caption="'+esc(s.id+'　'+s.name)+'" data-seek="'+s.start+'">▷ 从 '+tm(s.start)+' 看预演</button></div>';
 $('copyBase').onclick=()=>copyWords(s.prompt,s.id+' 原词');
 $('backlist').onclick=()=>$('finder').scrollIntoView({block:'start'});
 $('addThis').onclick=()=>setPicked(s.id,!selected.has(s.id));
 all('[data-copyn]').forEach(b=>b.onclick=()=>{const c=s.clips[+b.dataset.copyn];copyWords(c.take,c.id+' 八秒词')});
 syncCheck();
 if(focus){$('detail').focus({preventScroll:true});$('detail').scrollIntoView({block:'start'})}
}
function resetSearch(){$('filter').value='all';$('search').value='';renderList()}
for(const el of all('[data-set]'))el.onclick=()=>{
 selected=new Set(bySet[el.dataset.set]);resetSearch();sums();$('items').scrollTop=0;
 let s=shots.find(x=>selected.has(x.id));if(s)openCard(s)
};
$('reset').onclick=resetSearch;$('filter').onchange=$('search').oninput=renderList;$('cost').oninput=sums;
$('items').onchange=e=>{if(e.target.dataset.pick)setPicked(e.target.dataset.pick,e.target.checked)};
$('items').onclick=e=>{let b=e.target.closest('button[data-show]');if(b)openCard(byId.get(b.dataset.show),true)};
function output(mode){
 let arr=[['批次','优先级','镜名','成片起点','整镜用时','此条投片秒数','参考图','用图说明','剪法','固定8秒提示词']];
 for(const s of shots.filter(x=>selected.has(x.id))){
  for(const a of s.clips)arr.push([a.id,s.tier,s.name,tm(s.start),s.dur,'8',s.refs.map(v=>v+'.png').join(' / '),s.refnote,a.cut,a.take]);
 }
 if(mode==='csv')return saveText('劈山-已选'+selected.size+'镜.csv',arr.map(r=>r.map(v=>'"'+String(v).replaceAll('"','""')+'"').join(',')).join('\r\n'));
 saveText('劈山-已选'+selected.size+'镜.txt',arr.slice(1).map(r=>r[0]+'　'+r[2]+'　/　从 '+r[3]+' 起\n'+r[6]+'\n'+r[7]+'\n'+r[8]+'\n\n'+r[9]).join('\n\n━━━━━━━━━━━━━━━━\n\n'))
}
$('get').onclick=()=>output('txt');$('getcsv').onclick=()=>output('csv');renderList();sums();openCard(byId.get(location.hash.slice(1))||current);
'''
 template(OUT/'开拍清单.html','开拍清单','两道门已拍，下一镜看他的手。',body,css,js,dict(shots=[s for s in sheets if s['tier']in 'AB'],four=KICK,names=NAMES))

def filmnotes():
 from tiles import tile
 import cv2
 src=TRIALS/'Flow原片'
 copy_={'A01':('儿子走反了','松手后沉香转身朝镜头走，进了屋。尾帧接近设想，但这三步把离家拍成了回家。第二次把院墙当作目的地，要求蓝衣背影越来越小。',2.32),
 'B01':('父亲站得太早','杨戬刚踏进院，父亲已准备起身。两个人一起动，铁甲压上来的那一拍没了。下一次把父亲的起身往后压。',1.95),
 'A02':('留下背影，镜头不追','父亲松手，沉香跨出左半扇，沿院墙向左走远，约 5.3 秒后出画。父亲退得比预演稍早，低头缩进右边，最后伸手摸回柱子。那只手值得留。',3.25),
 'B02':('时序对了，烟挡住了人','这次院里的人先走，父亲随后站直。但灶烟横穿门柱，在最该看见他肩颈发力时遮掉了后脑。下次保留次序，把灶烟去掉。',4.05),
 'B03':('先看铁甲，再看布鞋','前两秒，右边的人几乎不动。随后父亲站直，约 3.6 秒右掌抵框，4.5 秒重心下沉，5.5 秒站稳。杨戬仍在院外。布鞋挨着槛沿，下一镜补手和脚。',5.6)}
 arr=[]
 for item in json.loads((WD/'flowprompt.json').read_text(encoding='utf8')):
  k=item['id'];title,why,sec=copy_[k]
  assert (TRIALS/'实投提示词'/(k+'.txt')).read_text(encoding='utf-8-sig').strip()==item['prompt'].strip()
  p=next(src.rglob(k+'.mp4'))
  movie=cv2.VideoCapture(str(p),cv2.CAP_FFMPEG,[cv2.CAP_PROP_N_THREADS,2])
  movie.set(cv2.CAP_PROP_POS_FRAMES,round(sec*24));ok,fr=movie.read();assert ok;movie.release()
  cv2.imencode('.jpg',fr,[cv2.IMWRITE_JPEG_QUALITY,92])[1].tofile(ART/(k+'.jpg'))
  arr.append(dict(id=k,url=p.relative_to(TRIALS).as_posix(),title=title,why=why,prompt=item['prompt'],keep=k in ('A02','B03'),refs=ID['0205'if k[0]=='A'else '1903']['refs']))
 css=r'''
.intro{padding:clamp(25px,4vw,53px) 0 40px;display:grid;grid-template-columns:1fr 1.34fr;gap:48px;align-items:center;border-top:1px solid var(--drule)}
.intro h1{margin:18px 0;font-size:clamp(27px,3.85vw,54px)}.intro p{color:var(--dim);margin-bottom:26px;max-width:445px}
.duo{display:grid;grid-template-columns:1fr 1fr;gap:6px;align-items:start}
.duo figcaption{color:var(--gold);font-size:13px;margin-top:9px}
.duo button,.duo button img{width:100%}
.duo button{display:block}
.duo button:hover img{outline:1px solid var(--gold);outline-offset:-2px}
.meta{display:flex;align-items:center;gap:32px;flex-wrap:wrap;row-gap:6px;font-size:13px;letter-spacing:.03em;padding:17px 0;color:var(--label);border-bottom:1px solid var(--rule)}
.meta b{color:var(--red)}
.trials{display:grid;grid-template-columns:25% minmax(0,1fr);gap:4%;padding-top:37px;align-items:start}
#tList{position:sticky;top:13px}
.choose{display:flex;align-items:center;width:100%;gap:12px;padding:13px 9px;border-bottom:1px solid var(--rule);line-height:1.58}
.choose[aria-pressed=true]{background:var(--oil);color:var(--light)}
.choose img{width:39%;flex:none}
.choose span{display:block;font-size:13px}.choose b{color:var(--red);display:inline-block;margin-right:8px}
.choose[aria-pressed=true] b{color:var(--gold)}.choose:hover img{outline:1px solid var(--gold)}
#take{min-width:0}
.titlebar{display:flex;justify-content:space-between;align-items:center;gap:14px;flex-wrap:wrap;margin-bottom:16px}
.titlebar h2{margin-top:6px}
.hold{display:grid;grid-template-columns:minmax(0,2.56fr) minmax(0,1fr);align-items:center;gap:14px}
#original{aspect-ratio:16/9;object-fit:contain;background:var(--night)}
.pair{display:grid;grid-template-columns:1fr;gap:9px}.pair figure{position:relative}
.pair figcaption{position:absolute;bottom:0;left:0;background:var(--shade);padding:2px 9px;color:var(--light);font-size:12px;white-space:nowrap}
.pair a:hover figcaption{color:var(--gold)}
.why{font-size:17px;margin:20px 0 9px;line-height:1.86}
.prompt{padding:24px 0 0;border-top:1px solid var(--rule);margin-top:24px}
.prompt pre{font-size:15px;font-family:Georgia,Book,serif;line-height:1.78;background:var(--light);padding:23px;margin-bottom:12px;border-left:2px solid var(--red)}
.explain{display:grid;grid-template-columns:1fr 1fr;gap:35px;padding-top:32px;border-top:1px solid var(--rule);margin-top:46px}
.explain h3{margin:10px 0 16px}
.explain p{color:var(--label);margin-bottom:16px}
@media(max-width:940px){.intro{gap:22px}.trials{grid-template-columns:21% minmax(0,1fr);gap:3%}.choose{display:block}.choose img{width:100%;margin-bottom:5px}.hold{grid-template-columns:1fr}.pair{grid-template-columns:1fr 1fr}.why{font-size:15px}.meta{gap:12px}}
@media(max-width:720px){.intro{grid-template-columns:1fr;padding-block:24px 30px}.intro h1{margin:10px 0;font-size:clamp(30px,8.7vw,42px)}.intro p{margin-bottom:18px}.trials{display:block;padding-top:0}#tList{display:grid;grid-template-columns:repeat(5,1fr);position:static;margin:20px 0;gap:4px}.choose{padding:5px 4px}.choose span{font-size:11px;text-align:center}.choose b{margin-right:0;display:block;font-size:13px}.choose em{display:none}.titlebar h2{font-size:26px}.titlebar .btn{font-size:13px;min-height:39px}.meta{font-size:12px}.explain{grid-template-columns:1fr;gap:18px}.prompt pre{font-size:14px;padding:16px;line-height:1.65}.intro br{display:block}.duo figcaption{font-size:12px}}
'''
 body=r'''
<section class="dark"><div class="page"><div class="intro">
<div><div class="kicker">两 道 门　/　五 次 试 拍</div><h1>前一次，他退了。<br>这一次，他没退。</h1>
<p>两个八秒的长镜头。左灯、右灶，屋里朝外看。第一次让儿子离开，第二次把杨戬留在门外。</p>
<div class="row"><button class="btn main" data-film="../两道门.mp4" data-caption="两道门 · 入选 16 秒">▷　连看两镜</button><button class="btn" data-film="先听见刀.mp4">先听见刀 · 60 秒</button><button class="btn" data-film="同秒四格.mp4">同秒四格</button></div></div>
<div class="duo"><figure><button data-film="../两道门.mp4" data-caption="A02　父亲退入阴影"><img src="../预览/RETREAT.jpg" alt="父亲退到右边，院里已经没人"></button><figcaption>0205　/　A02　退</figcaption></figure>
<figure><button data-film="../两道门.mp4" data-seek="8" data-caption="B03　父亲挡住杨戬"><img src="../预览/BLOCK.jpg" alt="父亲在门槛内伸手挡住杨戬"></button><figcaption>1903　/　B03　守</figcaption></figure></div>
</div></div></section>
<main class="page">
<div class="meta"><b>Google Flow</b><span>Veo 3.1 Lite　·　16∶9</span><span>1280 × 720　/　24 帧</span><span>8 秒 × 5 次　·　共 50 点</span><span class="spacer wide"></span><a href="../结构图.pdf#page=4" class="underline">翻到同秒对照</a></div>
<section class="trials">
<div id="tList" aria-label="按实际投片顺序选版本"></div>
<article id="take">
<div class="titlebar"><div><div class="kicker" id="k"></div><h2 id="title"></h2></div><a id="solo" target="_blank" rel="noopener" class="btn">打开原片 ↗</a></div>
<div class="hold"><video id="original" controls playsinline preload="none" aria-label="包含平台原声的试拍"></video><div id="pair" class="pair"></div></div>
<p class="why" id="why"></p><p class="sub">上方播放器保留平台原声。点首尾帧可单独打开 PNG 原图。</p>
<div class="prompt"><div class="row"><h3>实投英文原词</h3><span class="spacer"></span><a id="txt" target="_blank" rel="noopener" class="btn">TXT</a><button class="btn main" id="copy">复制原词</button></div>
<pre id="text" lang="en"></pre><a id="back" class="underline">回到这镜的分镜与中文提示词 ↗</a></div></article></section>
<section class="explain">
<div><div class="kicker">剪辑　/　先让刀压下来</div><h3>别一上来就让父亲占满门口。</h3>
<p>60 秒版先用父子争执和第一道门，接刀背压在鞋前三寸的山门场面。到了家里，先听见那一声铁响，再让他进院。到第 46 秒，父亲在屋里把他拦住。</p>
<a class="underline" href="先听见刀·剪辑表.tsv">查看 15 段剪辑表</a></div>
<div><div class="kicker">版本　/　该看哪条</div><h3>门戏连看保留了全部 384 帧。</h3>
<p>16 秒版沿用两条入选原画，换成本片的环境声和动作声。60 秒版另用 11 幅静态参考图和对白字幕串场。四格版上排为 SVG 预演，下排为 Flow 试拍，左退右进。</p>
<a class="underline" href="../开拍清单.html#1904">下一镜看父亲的手和脚</a></div>
</section></main>'''
 js=r'''
let active;
function pick(x){
 const s=D.find(v=>v.id===x)||D[2];active=s;
 for(const b of all('[data-which]'))b.setAttribute('aria-pressed',String(b.dataset.which===s.id));
 const n=s.id[0]==='A'?'0205':'1903';
 $('k').textContent=n+'　/　'+s.id+'　·　'+(s.keep?'入选':'备查');
 $('title').textContent=s.title;$('why').textContent=s.why;
 const player=$('original');player.pause();player.poster='../版式/'+s.id+'.jpg';player.src=s.url;player.load();
 $('solo').href=s.url;$('text').textContent=s.prompt;$('txt').href='实投提示词/'+s.id+'.txt';$('back').href='../导演手册.html#'+n;
 $('pair').innerHTML=s.refs.map((k,i)=>'<a target="_blank" rel="noopener" href="../参考图/'+k+'.png"><figure><img alt="'+k+' 原图" src="../预览/'+k+'.jpg"><figcaption>'+(i?'尾帧':'首帧')+'　'+k+' ↗</figcaption></figure></a>').join('');
 try{history.replaceState(null,'','#'+s.id)}catch(e){}
}
$('tList').innerHTML=D.map(t=>'<button class="choose" data-which="'+t.id+'" title="'+t.id+' '+esc(t.title)+'"><img src="../版式/'+t.id+'.jpg" alt=""><span><b>'+t.id+'</b>'+(t.keep?'入选':'备查')+'<em style="font-style:normal"><br>'+esc(t.title)+'</em></span></button>').join('');
for(const b of all('.choose'))b.onclick=()=>pick(b.dataset.which);
$('copy').onclick=()=>copyWords(active.prompt,active.id+' 英文原词');
pick(location.hash.slice(1)||'B03');window.onhashchange=()=>pick(location.hash.slice(1));
'''
 template(TRIALS/'Flow试拍笔记.html','试拍笔记','两道门的实投原词与首尾参考图。',body,css,js,arr,prefix='../',nav=[('打开礼物.html','放映厅'),('导演手册.html','导演手册'),('开拍清单.html','开拍清单')])

def home():
 css=r'''
.top{position:absolute;z-index:1;inset:0 0 auto;background:linear-gradient(var(--shade),var(--grad))}
.top .brand img{display:none}.top .brand span{padding:0;border:0;display:inline;letter-spacing:.21em}
.hero{background:var(--night);isolation:isolate;position:relative;color:var(--light);min-height:clamp(510px,71vh,825px);max-height:950px;display:flex;align-items:center;overflow:hidden}
.sky{position:absolute;inset:0;z-index:-3;height:100%;object-fit:cover;object-position:50% 44%}
.hero:before,.hero:after{content:"";z-index:-2;position:absolute;inset:0;pointer-events:none}
.hero:before{background:linear-gradient(90deg,var(--shade) 0%,var(--grad) 69%)}
.hero:after{background:linear-gradient(0deg,var(--night) 0%,var(--grad) 35%)}
.hero .page{width:100%;padding-top:64px;padding-bottom:54px}
.hero h1{margin:12px 0 5px -20px;width:clamp(235px,24vw,366px)}
.hero .lede{font-family:var(--title);font-size:clamp(23px,2.15vw,36px);letter-spacing:.05em;margin-bottom:25px;text-shadow:0 1px 14px var(--night)}
.hero .btn.main{padding:13px 24px;font-weight:600}.hero .btn{border-color:var(--dim);padding:13px 20px;background:var(--shade)}
.hero .sub{margin-top:21px;font-size:13px;color:var(--light);text-shadow:0 1px 9px var(--night)}
.hero .row{gap:14px}
.hero .othercut{display:inline-flex;align-items:center;gap:12px;min-height:39px;margin-top:10px;color:var(--gold);font-size:14px;letter-spacing:.04em}
.hero .othercut span{font-size:12px;opacity:.9;letter-spacing:.02em}
.hero .othercut:hover{text-decoration:underline;text-underline-offset:6px}
.hero .othercut+.sub{margin-top:5px}
.toc{display:grid;grid-template-columns:repeat(4,1fr);gap:0;padding:4px 0 28px}
.toc button{border-left:1px solid var(--drule);padding:4px 12px 4px 28px}
.toc button:first-child{padding-left:0;border:0}
.toc .kicker{display:block;font-size:12px;letter-spacing:.12em}
.toc strong{font-family:var(--title);font-size:clamp(19px,2vw,26px);font-weight:normal}
.toc button:hover strong{color:var(--gold)}
section.split{display:grid;grid-template-columns:32% 1fr;gap:4%;align-items:center;padding-block:60px 54px}
.split h2{margin:14px 0 21px}.split p{color:var(--label);line-height:1.88;margin-bottom:21px;max-width:390px}
.twins{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:6px}
.twins span{font-size:12px;display:block;color:var(--label);margin-top:6px}
.twins button:hover img{outline:2px solid var(--red);outline-offset:-2px}
.xlinks{display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:18px;margin-top:17px;background:none}
.xlinks a{font-size:13px;color:var(--red)}
.library{display:grid;grid-template-columns:36% 1fr;gap:7%;padding-block:42px;border-block:1px solid var(--rule)}
.library h2{margin:13px 0 18px}
.library p{font-size:14px;color:var(--label);margin-bottom:18px}
.book img{aspect-ratio:16/9;object-fit:cover;display:block;margin-top:26px}
.index{display:grid;grid-template-columns:1fr;align-content:start}
.index a{display:grid;grid-template-columns:1fr minmax(min-content,30%) 27px;gap:11px;align-items:center;padding:15px 0;border-bottom:1px solid var(--rule);min-height:66px}
.index a:last-child{border-bottom:0}
.index strong{font-family:var(--title);font-size:21px;font-weight:400}
.index a span{font-size:12px;color:var(--label);text-align:right}
.index a:hover,.index a:hover span{color:var(--red);text-decoration:none}
.index a em{text-align:right;font-style:normal;color:var(--red);font-size:19px}
.coda{padding-top:52px;display:grid;grid-template-columns:1fr 1fr;gap:9%;align-items:center}
.coda h3{margin:11px 0 18px}.coda p{color:var(--label);margin-bottom:14px}
.coda audio{max-width:100%;width:100%;display:block;margin-bottom:16px}
.smallnav{display:flex;flex-wrap:wrap;gap:12px 22px;font-size:13px;color:var(--red)}
#cinema{max-width:min(96vw,1460px);width:min(96vw,144dvh);max-height:96dvh}
#cinema video{max-height:calc(96dvh - 62px)}
@media(min-aspect-ratio:21/10){.sky{object-position:50% 35%}}
@media(max-width:900px){.hero{min-height:515px}.hero .page{padding:90px clamp(18px,5vw,66px) 54px}.toc button{padding-left:14px}.toc strong{font-size:19px}section.split{grid-template-columns:1fr;padding-block:43px 38px;gap:22px}.split p{max-width:650px}.split h2 br{display:none}.library{gap:4%}.index strong{font-size:18px}.index a{min-height:60px;padding:11px 0}.index a span{font-size:11px}.coda{gap:6%}}
@media(max-width:650px){.hero{min-height:560px}.sky{object-position:72% center}.hero:before{background:linear-gradient(90deg,var(--shade),var(--grad) 95%)}
.hero:after{background:linear-gradient(0deg,var(--night) 3%,var(--grad) 70%)}
.hero .page{padding-block:100px 33px}.hero h1{width:222px;margin:13px 0 16px -14px}
.hero .lede{line-height:1.55;max-width:none;white-space:nowrap;font-size:clamp(17px,5.45vw,22px)}
.hero .row{gap:10px}.hero .btn{padding:12px 11px;font-size:13px}.hero .btn.main{padding:12px 16px}
.hero .sub{font-size:12px;max-width:285px}.toc{grid-template-columns:1fr 1fr;gap:15px 0;padding-bottom:25px}
.toc button:nth-child(3){padding-left:0;border:0}.toc button{padding-right:0}.toc .kicker{font-size:11px}.toc strong{font-size:19px}
.library,.coda{grid-template-columns:1fr;gap:23px}.library{padding-block:33px}.book img{margin-top:19px}.coda{padding-top:31px}
.index a{grid-template-columns:1fr minmax(min-content,30%) 16px;gap:6px}
.twins{gap:5px}.twins span{font-size:11px}
.xlinks{gap:12px;margin-top:10px}.xlinks a{font-size:12px}
.top .brand span{font-size:11px;letter-spacing:.13em}
}
@media(max-width:364px){.top .brand span{font-size:10px;letter-spacing:0}.hero .row{gap:6px}.hero .btn.main,.hero .btn{font-size:12px;padding:11px 10px}.index strong{font-size:17px}}
'''
 body=r'''
<main>
<section class="hero dark">
<img class="sky" src="构图/0101.svg" alt="">
<div class="page">
<div class="kicker">华山南麓　 ／　黄昏</div>
<h1><img alt="劈山" src="版式/片名.png"></h1>
<p class="lede">“你这一剑，收得住吗？”</p>
<div class="row"><button class="btn main" id="playFilm" data-film="劈山.mp4" data-caption="劈山　/　全片">▷　播放正片　15:24</button><button id="playDoors" class="btn" data-film="两道门.mp4" data-caption="两道门　/　退与守">看两道门　00:16</button></div>
<button class="othercut" data-film="门槛.mp4" data-caption="门槛　/　父亲篇　·　四分钟短片">▷　父亲篇《门槛》<span>04:00</span></button>
<p class="sub">长短两片以 SVG 绘制，配中文合成对白与字幕。<br>两道门是另行生成的 Google Flow 试拍。</p>
</div></section>
<section class="dark"><div class="page"><div class="toc" aria-label="从正片重点段落看">
<button data-film="劈山.mp4" data-seek="71"><span class="kicker">01:11　/　门前</span><strong>父亲不让他走</strong></button>
<button data-film="劈山.mp4" data-seek="151"><span class="kicker">02:31　/　山门</span><strong>刀先到，人后到</strong></button>
<button data-film="劈山.mp4" data-seek="739"><span class="kicker">12:19　/　峰顶</span><strong>锣响，三步，劈山</strong></button>
<button data-film="劈山.mp4" data-seek="817"><span class="kicker">13:37　/　饭桌</span><strong>父亲从暗处站起来</strong></button>
</div></div></section>
<div class="page"><section class="split">
<div><div class="kicker">两 道 门　/　试 拍</div><h2>同一个门口，<br>他走了两次。</h2>
<p>左边是灯，右边是灶。第一次儿子要出去，父亲的手从门框上滑下来。再听到铁靴踩进院子，还是那只手，撑住了同一根木头。</p>
<button class="btn main" data-film="两道门/先听见刀.mp4" data-caption="先听见刀　/　十一幅静帧与两段试拍">▷　先听见刀　01:00</button>
</div>
<div><div class="twins">
<button data-film="两道门.mp4" data-caption="A02　/　让出的门"><img loading="lazy" src="预览/RETREAT.jpg" alt="父亲缩回右侧门影，沉香已走远"><span>0205　让出的门　/　A02</span></button>
<button data-film="两道门.mp4" data-seek="8" data-caption="B03　/　这回没退"><img loading="lazy" src="预览/BLOCK.jpg" alt="父亲站在门里，杨戬在门外停步"><span>1903　这回没退　/　B03</span></button>
</div><div class="xlinks"><button data-film="两道门/同秒四格.mp4" class="underline" data-caption="同秒四格　/　上排预演，下排试拍">看四格对照　00:08</button><a href="两道门/Flow试拍笔记.html">五次试拍与英文原词　↗</a></div>
</div></section>
<section class="library">
<div class="book"><div class="kicker">剧本　/　拍摄资料</div><h2>先看画，再选镜。</h2><p>在导演手册里选一镜，能看全片的前后关系，也能单独取出构图、摄影参考与提示词。</p><a class="btn main" href="导演手册.html">进导演手册　↗</a>
<a href="导演手册.html#1706"><img loading="lazy" src="构图/1706.jpg" alt="打开劈山一镜的机位、动作和提示词"></a></div>
<div class="index">
<a href="开拍清单.html"><strong>接着拍哪四镜</strong><span>清单 · 28 秒</span><em>↗</em></a>
<a href="剧本与提示词/劈山·电影剧本.pdf"><strong>电影剧本</strong><span>PDF · 19 章</span><em>↗</em></a>
<a href="结构图.pdf"><strong>门、斧、水、饭桌</strong><span>结构图 · 10 张</span><em>↗</em></a>
<a href="剧本与提示词/全片分镜册.pdf"><strong>全片分镜册</strong><span>PDF · 126 镜</span><em>↗</em></a>
<a href="剧本与提示词/参考图联系表.pdf"><strong>摄影参考图索引</strong><span>PDF · 52 张</span><em>↗</em></a>
<a href="剧本与提示词/分镜与提示词.csv"><strong>全片原长提示词</strong><span>CSV · 126 镜</span><em>↗</em></a>
<a href="剧本与提示词/固定八秒版/投片与剪接.csv"><strong>固定八秒平台用词</strong><span>CSV · 含剪法</span><em>↗</em></a></div>
</section>
<section class="coda"><div>
<div class="kicker">写在末尾</div>
<h3>给你留了一盏灯。</h3>
<p>一分钟看门口，四分钟看父亲。等有一刻钟了，陪沉香走一趟华山。山开了也别急着关掉，他还有一句话，从开头就想问他娘。</p></div>
<div><audio aria-label="配乐 门里有灯" controls preload="none" src="声音/劈山·门里有灯.mp3"></audio>
<div class="smallnav"><a href="声音/劈山·门里有灯.mp3">门里有灯 · MP3</a><a href="声音/全片.srt">全片字幕</a><a href="声音/门槛.srt">短片字幕</a><a href="剧本与提示词/门槛·剪辑表.tsv">短片剪辑表</a><a href="声音/声音署名.txt">录音与许可</a><a href="声音/片尾署名.mp4">片尾署名卡</a></div></div></section>
</div></main>'''
 template(OUT/'打开礼物.html','放映厅','劈山。一个儿子去救母亲。一个父亲学会站在门口。',body,css,nav=[('导演手册.html','导演手册'),('开拍清单.html','开拍清单'),('结构图.pdf','结构图')])
if __name__=='__main__':
 sheets=make();listpage(sheets);filmnotes();home()

