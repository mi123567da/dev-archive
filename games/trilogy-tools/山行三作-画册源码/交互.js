'use strict';
const $=id=>document.getElementById(id), icon=name=>'<svg class="ico" aria-hidden="true"><use href="#'+name+'"/></svg>';
const image=(n)=>'实机画面/'+n+'.png', path=n=>'实拍/'+n;
const pad=n=>String(n).padStart(2,'0'), clock=t=>pad(Math.floor(t/60))+':'+pad(Math.floor(t%60));
const stage=$('stage'),media=$('media'),rail=$('rail'),manual=$('manual');
let game,photoIndex=0,pairIndex=0,movieIndex=0,current='photo',priorFocus;
const svg=$('topo');
for(let i=0;i<23;i++){
 const y=35+i*8;
 let d='M-4 '+y+' Q50 '+(y-46)+' 165 '+(y+35)+' T390 '+(y+75)+' Q522 '+(y+23)+' 728 '+(y+120)+' T1110 '+(y+70)+' Q1235 '+(y+50)+' 1330 '+(y-4)+' T1450 '+(y-23);
 const p=document.createElementNS('http://www.w3.org/2000/svg','path');p.setAttribute('d',d);svg.append(p);
}
const action=(id,text)=>'<button class="return" data-do="'+id+'">'+text+'</button>';
function guide(move){
 const [lead,heading,keys]=move||[game.lead,'常用按键',game.keys];
 $('lead').textContent=lead;
 document.querySelector('.basics h2').textContent=heading;
 $('keys').innerHTML=keys.map(([k,text])=>'<dt>'+k.split(' ').map(key=>'<kbd>'+key+'</kbd>').join('')+'</dt><dd>'+text+'</dd>').join('');
}
function update(view){
 const last=media.querySelector('video');if(last){last.pause();last.removeAttribute('src');last.load()}
 current=view;rail.dataset.view=view;
 guide();
 $('watch').innerHTML=view==='film'?icon('picture')+'实机画面':icon('play')+'观看实拍';
 $('compare').innerHTML=view==='pair'?icon('picture')+'实机画面':icon('split')+({shan:'试弓与对照',seasons:'招式与对照',bell:'昼夜与三钟'}[game.id]);
 $('enlarge').hidden=view==='film'||document.body.classList.contains('inZoom');
}
function caption(title,note){$('legend').innerHTML='<b>'+title+'</b><span>'+note+'</span>'}
function highlight(i){[...rail.children].forEach((b,j)=>b.setAttribute('aria-pressed',String(i===j)))}
function show(i=photoIndex){
 const pics=game.photos;
 const index=(pics.length+i)%pics.length, group=Math.floor(index/6), first=group*6;
 const changed=current!=='photo'||rail.dataset.book!==game.id;
 const railFocus=rail.contains(document.activeElement), pictureFocus=media.contains(document.activeElement);
 if(changed||Number(rail.dataset.group)!==group){
   rail.innerHTML=pics.slice(first,first+6).map(([file,name],k)=>'<button class="thumb" data-i="'+(first+k)+'" title="'+name+'" aria-label="'+name+'"><img src="'+image(file)+'" alt=""></button>').join('');
   rail.dataset.book=game.id;
   rail.dataset.group=String(group);
 }
 if(changed){
   $('pager').innerHTML='<output></output>'+(game.groups?'<button class="album" data-do="group"></button>':'')+'<button aria-label="上一张" data-do="prev">'+icon('prev')+'</button><button aria-label="下一张" data-do="next">'+icon('next')+'</button>';
 }
 if(game.groups){
   const b=$('pager').querySelector('.album'), next=game.groups[1-group];
   b.textContent=next;b.title='切换到「'+next+'」图集';b.setAttribute('aria-label',b.title);
 }
 update('photo');photoIndex=index;
 const [file,title,note]=pics[photoIndex];
 media.innerHTML='<button class="picture" aria-label="放大或收起画面"><img class="photo" draggable="false" alt="'+title+'，'+note+'" src="'+image(file)+'"></button>';
 media.firstChild.onclick=zoom;
 caption(title,note);highlight(photoIndex-first);
 if(railFocus)rail.children[photoIndex-first].focus({preventScroll:true});
 else if(pictureFocus)media.firstChild.focus({preventScroll:true});
 $('pager').firstChild.innerHTML='<strong>'+pad(photoIndex+1)+'</strong> / '+pad(pics.length);
}
function aimStudy(){
 media.innerHTML='<div class="aim">'+
  ['满蓄 · 1 秒','短按 · 0.08 秒'].map(t=>'<div class="lane"><img alt="'+t+'的飞箭" draggable="false"><div class="hold">'+t+'<small class="elapsed"></small><small class="drop"></small></div></div>').join('')+
  '<label class="distance"><span>松手</span><input type="range" aria-label="按飞行距离对照两箭" min="0" max="'+(arrowFrames.length-1)+'" value="'+(arrowFrames.length-1)+'"><span>远处</span></label></div>';
 const q=media.querySelector('input'), imgs=media.querySelectorAll('img'), stamps=media.querySelectorAll('.elapsed'),drops=media.querySelectorAll('.drop');
 q.oninput=()=>{
   const shot=arrowFrames[+q.value];
   for(let j=0;j<2;j++){
     imgs[j].src='实机画面/试弓/'+shot[j]+'.jpg';
     const elapsed=(shot[j]-arrowFrames[0][j])/60;
     stamps[j].textContent='飞行 '+elapsed.toFixed(2)+' 秒';
     drops[j].textContent='下坠 '+shot[j+4].toFixed(2);
     imgs[j].alt=(j===0?'满蓄':'短按')+'，飞行 '+elapsed.toFixed(2)+' 秒，向右 '+shot[2+j]+'，下坠 '+shot[4+j]+' 个游戏单位';
   }
   q.nextElementSibling.textContent='约 '+Math.round((shot[2]+shot[3])/2)+' 单位';
   q.setAttribute('aria-valuetext',imgs[0].alt+'。'+imgs[1].alt);
 };
 q.oninput();
}
function compare(i=pairIndex){
 const prev=current;update('pair');
 pairIndex=i;const [old,newer,name,note,l='左图',r='右图']=game.pairs[i];
 if(game.moves?.[i])guide(game.moves[i]);
 if(!old&&!newer&&game.id==='shan')aimStudy();
 else if(!old&&newer){
  media.innerHTML='<button class="picture" aria-label="放大或收起当前画面"><img class="photo" draggable="false" alt="'+name+' · '+note+'" src="'+image(newer)+'"></button>';
  media.firstChild.onclick=zoom;
 }
 else{
 media.innerHTML='<div class="wipe"><img class="photo" src="'+image(newer)+'" alt="'+r+' · '+name+'"><img class="photo older" src="'+image(old)+'" alt="'+l+' · '+name+'"><div class="handle"><span>'+icon('prev')+icon('next')+'</span></div><input type="range" aria-label="拖动分界线查看两侧画面" min="0" max="100" value="50"></div>';
 const range=media.querySelector('input');
 range.oninput=()=>{
   const pos=Number(range.value);
   range.parentElement.style.setProperty('--pos',pos+'%');
   range.setAttribute('aria-valuetext',l+' '+pos+'%，'+r+' '+(100-pos)+'%');
   range.parentElement.querySelector('.handle').hidden=pos===0||pos===100;
   for(const btn of $('legend').querySelectorAll('[data-split]')){
     btn.setAttribute('aria-pressed',String(Number(btn.dataset.split)===(pos>0&&pos<100?50:pos)));
   }
 };
 }
 if(prev!=='pair'){
  $('pager').innerHTML=action('return',icon('back')+'返回图集');
  rail.style.setProperty('--count',game.pairs.length);
  rail.innerHTML=game.pairs.map((p,k)=>'<button class="cut" data-i="'+k+'"><small>'+pad(k+1)+'</small>'+p[2]+'</button>').join('');
  if(game.pairs.length===1)rail.innerHTML='<button class="cut" data-i="0"><small>拖动分界线或使用左右方向键</small>点此回到中线</button>';
 }
 caption(name,note);highlight(i);
 const slider=media.querySelector('.wipe input');
 if(slider){
   const options=document.createElement('div');
   options.className='versions';options.setAttribute('role','group');options.setAttribute('aria-label','选择对照画面');
   for(const [pos,text,action] of [[100,l,'只看左图'],[50,'对照','恢复左右对照'],[0,r,'只看右图']]){
     const button=document.createElement('button');
     button.type='button';button.textContent=text;button.dataset.split=pos;
     button.title=action;button.setAttribute('aria-label',action+' · '+text);
     button.onclick=()=>{slider.value=String(pos);slider.oninput()};
     options.append(button);
   }
   $('legend').querySelector('b').after(options);
   slider.oninput();
 }
}
function play(i=movieIndex){
 update('film');movieIndex=i;
 const film=game.movies[i];
 media.innerHTML='<video controls playsinline preload="auto" aria-label="'+film.name+'" src="'+path(film.src)+'"></video>';
 const v=media.firstChild;
 $('pager').innerHTML='<button class="speed" data-do="speed" title="切换播放速度。逗号、句号逐帧查看" aria-label="播放速度，当前一倍">1×</button>'+(game.movies.length>1?'<button class="swap" data-do="switch">'+game.movies[1-i].name+icon('next')+'</button>':'')+action('return',icon('back')+'返回图集');
 const speed=$('pager').querySelector('.speed');
 speed.onclick=()=>{v.playbackRate=v.playbackRate===1 ? .5 : v.playbackRate===.5 ? .25 : 1};
 v.onratechange=()=>{
  speed.textContent=v.playbackRate+'×';
  speed.setAttribute('aria-label','播放速度，当前 '+v.playbackRate+' 倍');
 };
 caption(film.name,film.desc);
 rail.style.setProperty('--count',film.points.length);
 rail.innerHTML=film.points.map(([t,name],k)=>'<button class="cut" data-i="'+k+'" title="跳转到 '+Number(t.toFixed(3))+' 秒"><small>'+clock(t)+'</small>'+name+'</button>').join('');
 highlight(0);
 const cue=()=>{if(current==='film'&&i===movieIndex)highlight(film.points.reduce((n,[t],j)=>v.currentTime+.0005>=t?j:n,0))};
 v.ontimeupdate=cue;v.onseeked=cue;
 v.onerror=()=>{if(v.isConnected&&v.getAttribute('src'))$('legend').innerHTML='<a href="'+path(film.src)+'">使用本机播放器打开短片</a>'};
 v.play().catch(()=>{});
}
function select(id){
 const next=games.find(g=>g.id===id)||games[0];if(game===next)return;
 game=next;document.title=game.title+' · 山行三作';
 document.body.dataset.game=game.id;
 [...$('games').children].forEach(b=>b.dataset.game===game.id?b.setAttribute('aria-current','page'):b.removeAttribute('aria-current'));
 $('volume').textContent='卷'+game.index;$('genre').textContent=game.kind;
 $('gameTitle').textContent=game.title;$('stamp').textContent=game.series;
 $('how').innerHTML=(game.id==='bell'?'打开游戏':'如何启动'+(game.id==='seasons'?'与存档':''))+icon(game.id==='bell'?'launch':'next');
 pairIndex=movieIndex=0;show(0);
}
function help(){
 $('manualTitle').textContent=game.title+' · 启动与操作';
 $('notes').innerHTML='<p>'+game.start+'</p><section><h3>直接打开</h3><code>'+game.path+'</code>'+(game.id==='seasons'?'<br><code>四季同行\\四季同行-存档版.cmd</code>':'')+'</section>'+game.tips.map(([key,line])=>'<section><h3>'+key+'</h3><p>'+line+'</p></section>').join('')+
 '<div class="links">'+(game.id==='bell'?'<a class="doit gold" href="云钟山境/双击游玩.html" target="_blank" rel="noopener">打开游戏</a>':game.id==='shan'?'<a class="doit gold" href="劈山/弓索捷径.html" target="_blank" rel="noopener">试玩弓索捷径</a>':'')+'<a href="'+game.alt+'" target="_blank" rel="noopener">完整说明</a></div>';
 manual.showModal();manual.scrollTop=0;
}
$('help').onclick=help;$('how').onclick=()=>game.id==='bell'?window.open('云钟山境/双击游玩.html','_blank','noopener'):help();
$('dismiss').onclick=()=>manual.close();manual.onclick=e=>{const r=manual.getBoundingClientRect();if(e.target===manual&&(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom))manual.close()};
$('watch').onclick=()=>current==='film'?show():play();$('compare').onclick=()=>current==='pair'?show():compare();
$('pager').onclick=e=>{const b=e.target.closest('button');if(!b)return;switch(b.dataset.do){case 'prev':show(photoIndex-1);break;case 'next':show(photoIndex+1);break;case 'group':show(photoIndex<6?6:0);break;case 'switch':play(1-movieIndex);$('pager').querySelector('.swap').focus({preventScroll:true});break;case 'return':{const from=current;show();$(from==='pair'?'compare':'watch').focus({preventScroll:true});break}}};
rail.onclick=e=>{const b=e.target.closest('button');if(!b)return;const i=+b.dataset.i;
 if(current==='photo')show(i);else if(current==='pair')compare(i);else{const v=media.firstChild;v.currentTime=game.movies[movieIndex].points[i][0];highlight(i);v.play().catch(()=>{})}
};
function fullState(){
 const on=document.fullscreenElement===stage||stage.classList.contains('pseudo');
 document.body.classList.toggle('inZoom',on);$('exitZoom').hidden=!on;$('enlarge').hidden=on||current==='film';
 if(on){$('exitZoom').focus({preventScroll:true})}else if(priorFocus){if(priorFocus.isConnected)priorFocus.focus({preventScroll:true});priorFocus=null}
}
async function zoom(){
 if(stage.classList.contains('pseudo')){stage.classList.remove('pseudo');fullState();return}
 if(document.fullscreenElement){await document.exitFullscreen();return}
 priorFocus=document.activeElement;
 try{await stage.requestFullscreen()}catch{stage.classList.add('pseudo');fullState()}
}
document.addEventListener('fullscreenchange',fullState);$('enlarge').onclick=zoom;$('exitZoom').onclick=zoom;
$('games').innerHTML=games.map(g=>'<button data-game="'+g.id+'">'+g.title+'</button>').join('');
$('games').onclick=e=>{const b=e.target.closest('button');if(!b)return;location.hash=b.dataset.game;select(location.hash.slice(1))};
window.onhashchange=()=>{if(manual.open)manual.close();select(location.hash.slice(1))};
document.addEventListener('keydown',e=>{
 if(e.ctrlKey||e.metaKey||e.altKey||manual.open)return;
 if(current==='film'&&(e.code==='Comma'||e.code==='Period')){
  const v=media.querySelector('video');
  if(!v||!Number.isFinite(v.duration))return;
  e.preventDefault();v.pause();
  const fps={shan:60,seasons:30,bell:20}[game.id];
  const f=Math.floor(v.currentTime*fps)+(e.code==='Period'?1:-1);
  v.currentTime=(Math.min(Math.round(v.duration*fps)-1,Math.max(0,f))+.5)/fps;
  return;
 }
 if(e.key==='Escape'&&stage.classList.contains('pseudo')){zoom();return}
 if(e.key==='Escape'&&current==='pair'&&!document.fullscreenElement){show();$('compare').focus({preventScroll:true});return}
 if(e.target.matches('video,input'))return;
 if(e.key==='Escape'&&current!=='photo'&&!document.fullscreenElement){show();return}
 if(e.key==='Home'&&current==='photo'&&e.target.closest('#stage,.gallery')){e.preventDefault();show(0);return}
 if(e.key!=='ArrowLeft'&&e.key!=='ArrowRight')return;
 const step=e.key==='ArrowRight'?1:-1;
 if(e.target.closest('#games')){
  e.preventDefault();const btn=$('games').children[(games.indexOf(game)+step+games.length)%games.length];btn.click();btn.focus()
 }else if(current==='photo'){e.preventDefault();show(photoIndex+step)}
 else if(current==='pair'&&game.pairs.length>1){
  e.preventDefault();
  const inRail=e.target.closest('#rail'), split=e.target.dataset.split;
  compare((pairIndex+step+game.pairs.length)%game.pairs.length);
  if(inRail)rail.children[pairIndex].focus({preventScroll:true});
  if(split)($('legend').querySelector('[data-split="'+split+'"]')||rail.children[pairIndex]).focus({preventScroll:true});
 }
});
select(location.hash.slice(1));
