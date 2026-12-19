import * as T from 'three';
import {build,wishes,camera,renderer,canvas,resize,frame,render,doorway,blockers,exportLevel,performanceMode,levels} from './scenery.js';
import {ROUTE,spots,navPath,valid,terrain,region} from './route.js';
import {startSound,toggleSound,hit,background} from './sound.js';
const $=k=>document.getElementById(k),btn=(id,fn)=>{$(id).onclick=e=>{e.currentTarget.blur();fn()}};
const {cos,sin,atan2,hypot,min,max}=Math,clamp=(x,a,b)=>min(b,max(a,x)),labels=['云','松','日'];
const menu=0,walk=1,pause=2,listen=3,complete=4,photo=5,finale=6;
let mode=menu,rank=0,elapsed=0,t=0,yaw=0,pitch=.145,x=0,z=53,step=0,tilt=0,auto=false,path=[],focus=0,phase=0,quality=0,ratio=1.22;
let ringTime=[-40,-40,-40],memo=null,last=0,toastAt=0,prev=menu,near=false,nFrames=0,seconds=0,fps=0;
let drag=null,joy=null,jx=0,jy=0,prevArea='',lastPin='',lastObjective='';
const point=new T.Vector3(),pressed=new Set(),key=['cloudbell','adventure','travel','v1'].join('.'),expo=location.hash==='#export';
const song=[0,2,1,2];let cursor=0,playing=false,playId=0;

let mask=0,night=false,nearWish=-1;
const clues=['渡云台 · 过第一座钟，向右看','听松院 · 循左侧石栏找一盏灯','照心阶 · 山门右侧有一盏灯'];
function nextClue(){return mask===7?'三灯齐放　·　抬头看山谷':clues[wishes.findIndex((q,i)=>!(mask&(1<<i)))]}
function stamp(){
 $('wishes').textContent='愿灯　'+wishes.map((q,i)=>mask&(1<<i)?'◆':'◇').join('  ')+'　›';
 $('clue').textContent='支线　靠近偏院的金灯，按 E 收集。集齐三盏可让天灯升起。'+(mask===7?'已完成。':'线索　'+nextClue()+'。');
 $('night').textContent=night?'切换日景':'切换夜景'
}
function lightSwitch(){night=!night;stamp()}
function collect(){
 if(nearWish<0)return;
 const i=nearWish;mask|=1<<i;nearWish=-1;auto=false;startSound();hit(329.63*2**(i/4),.72,3.4);
 if(mask===7){night=true;toast('三愿已成，满山灯火为你而起。',4)}
 else toast(wishes[i].verse);
 stamp();save();syncHud()
}
btn('wishes',()=>toast(nextClue(),3.7));btn('night',lightSwitch);btn('photoLight',lightSwitch);

function getSaved(){let r;try{r=JSON.parse(localStorage.getItem(key)||'null')}catch{}return r&&[0,1,2,3,4].includes(r.stage)&&Number.isFinite(r.time)?r:null}
function save(){memo={stage:rank,time:elapsed,mask,night};try{localStorage.setItem(key,JSON.stringify(memo))}catch{}}
function toast(str,stay=2.8){$('toast').textContent=str;$('toast').classList.add('visible');toastAt=t+stay}
function resetInput(){pressed.clear();drag=null;joy=null;jx=jy=0;$('nub').style.transform='';auto=false;path=[]}
function view(m){
 const was=mode;mode=m;resetInput();playId++;playing=false;
 $('home').hidden=m!==menu;$('hud').hidden=m!==walk;$('controls').hidden=![menu,walk].includes(m);
 $('pause').hidden=m!==walk;$('cameraMode').hidden=m!==photo;$('modal').hidden=![pause,listen,complete].includes(m);
 $('help').hidden=m!==pause;$('puzzle').hidden=m!==listen;$('win').hidden=m!==complete;
 $('guide').hidden=rank>=4;$('shade').hidden=m===photo;
 if(was===photo&&m!==photo)lens(56);
 background(m!==pause&&!document.hidden);
 if(m===menu){memo=getSaved();$('start').firstChild.textContent=memo?'重走 ':'入山 ';$('toast').classList.remove('visible');$('continue').hidden=!memo;rank=0;ringTime=[-40,-40,-40];elapsed=0;mask=0;stamp();}
 if(m===pause){stamp();prev=was;$('resume').textContent=prev===menu?'返回':'继续行走';$('photoStart').hidden=prev===menu;$('backHome').hidden=prev===menu}
 if(m===walk){stamp();syncHud()}
 if(m===listen)playTune();
 if(m===complete){$('timing').textContent='三钟已齐　·　愿灯 '+wishes.filter((w,i)=>mask&(1<<i)).length+'/3　·　行程 '+Math.floor(elapsed/60)+' 分 '+Math.floor(elapsed%60)+' 秒'}
}
function start(recover=false){
 startSound();
 const rec=recover?getSaved():null;rank=rec?.stage||0;elapsed=rec?.time||0;
 mask=(rec?.mask||0)&7;night=rec?!!rec.night:night;
 
 [x,z]=[ROUTE.start,[-2.5,40],[8.7,2],[-7,-30],[0,-67]][rank];
 
 step=tilt=0;near=false;nearWish=-1;ringTime=[-40,-40,-40];yaw=0;pitch=rank===4?.44:.145;
 view(walk);toast(recover?'回到上次停留的山路':'跟随金色路标，寻找渡云钟');focus=0
}
function guidance(){
 if(mode!==walk||rank>=4)return;
 if(near&&!auto){interact();return}
 if(auto){auto=false;toast('已停下',1.2);return}
 path=navPath(x,z,rank,blockers);if(!path.length){toast('请稍微挪动，再试引路');return}auto=true;toast('正在引路　·　手动移动可停下',2.1)
}
function interact(){
 if(mode!==walk)return;
 if(nearWish>=0&&!near)return collect();
 if(rank>3)return;
 if(!near){toast('靠近金色路标后再互动',1.8);return}
 auto=false;path=[];startSound();
 if(rank===3){view(listen);return}
 const q=spots[rank];hit(q.note,1);ringTime[rank]=t;rank++;focus=0;
 toast(q.poem,3.25);save();syncHud()
}
function note(k){
 const bt=$('notes').children[k];
 bt.classList.add('lit');hit(spots[k].note, .83,2.35);
 setTimeout(()=>bt.classList.remove('lit'),345)
}
function showPhrase(){
 $('tune').innerHTML=song.map((n,i)=>'<b class="'+(i<cursor?'correct':i===cursor&&!playing?'pending':'')+'">'+labels[n]+'</b>').join('<span>·</span>')
}
function playTune(){
 const id=++playId;playing=true;cursor=0;$('puzzleInfo').textContent='听山间回音，记下这四声。';showPhrase();
 function tick(i){
  if(mode!==listen||id!==playId)return;
  if(i<song.length){note(song[i]);setTimeout(()=>tick(i+1),625)}
  else{playing=false;$('puzzleInfo').textContent='轮到你了，按下面的顺序回应。';showPhrase()}
 }setTimeout(()=>tick(0),215)
}
function answer(i){
 if(playing||mode!==listen)return;note(i);
 if(i!==song[cursor]){cursor=0;$('puzzleInfo').textContent='声音散了，从第一声再试一次。';showPhrase();return}
 cursor++;showPhrase();
 if(cursor===song.length){
  rank=4;save();view(finale);phase=0;hit(110,.8,7.2);setTimeout(()=>{if(mode===finale)hit(330,.6,6.4)},350)
 }else $('puzzleInfo').textContent='已经应和 '+cursor+' 声，还有 '+(4-cursor)+' 声。'
}
function audioSwitch(){const ok=toggleSound();$('audio').querySelector('span').textContent=ok?'声音':'静音';$('audio').style.opacity=ok?'1':'.57';$('audio').setAttribute('aria-pressed',String(ok))}
btn('audio',audioSwitch);btn('start',()=>start());btn('continue',()=>start(true));btn('again',()=>start());
btn('full',()=>{try{(document.fullscreenElement?document.exitFullscreen():document.documentElement.requestFullscreen()).catch(()=>toast('浏览器暂不支持全屏'))}catch{}});
btn('helpHome',()=>view(pause));btn('pause',()=>view(pause));btn('resume',()=>view(prev));btn('backHome',()=>view(menu));btn('leaveTune',()=>view(walk));btn('replay',playTune);
btn('interact',interact);btn('guide',guidance);btn('roam',()=>{view(walk);toast('自由漫游　·　按 P 留影')});
for(const id of ['photoStart','winPhoto'])btn(id,()=>view(photo));
function lens(deg){
 camera.fov=clamp(deg,18,78);camera.updateProjectionMatrix();
 $('zoom').textContent=(Math.tan(56*Math.PI/360)/Math.tan(camera.fov*Math.PI/360)).toFixed(1)+'×'
}
btn('zoom',()=>lens(camera.fov>42?31:camera.fov>22?19:56));
canvas.addEventListener('wheel',e=>{if(mode===photo){e.preventDefault();lens(camera.fov+Math.sign(e.deltaY)*3)}},{passive:false});
btn('photoEnd',()=>view(walk));btn('photoSave',()=>{
 render();canvas.toBlob(blob=>{if(!blob)return;let a=document.createElement('a');a.href=URL.createObjectURL(blob);a.download='云钟山境-'+Date.now()+'.png';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),15000)},'image/png')
});
for(const b of $('notes').children)b.onclick=()=>answer(+b.dataset.n);
let hitches=0,clearRuns=0;
function changeQuality(i){
 hitches=clearRuns=0;
 seconds=nFrames=0;quality=i;ratio=[min(.88,Math.sqrt(870000/(innerWidth*innerHeight))),min(.70,Math.sqrt(670000/(innerWidth*innerHeight))),1.55][i];resize(ratio);performanceMode(i);
 $('quality').textContent='画质 · '+['自动','流畅','精细'][i]
}
btn('quality',()=>changeQuality((quality+1)%3));
function togglePause(){
 if(mode===walk)view(pause);else if(mode===pause)view(prev);else if([listen,complete,photo].includes(mode))view(walk)
}
const moveKeys=['KeyW','KeyA','KeyS','KeyD','ArrowUp','ArrowRight','ArrowDown','ArrowLeft'];
window.addEventListener('keydown',e=>{
 if(e.altKey||e.metaKey||e.ctrlKey)return;
 if((e.code==='Space'&&document.activeElement.tagName!=='BUTTON')||moveKeys.includes(e.code))e.preventDefault();
 if(e.repeat)return;
 pressed.add(e.code);
 if(e.code==='Escape')return togglePause();
 if(e.code==='KeyM')return audioSwitch();
 if(e.code==='KeyN'&&[menu,walk,photo,pause].includes(mode))return lightSwitch();
 if(mode===listen&&/^Digit[123]$/.test(e.code))return answer(+e.code.at(-1)-1);
 if(mode===menu&&e.code==='Enter'&&document.activeElement.tagName!=='BUTTON')return start();
 if(e.code==='KeyP'&&(mode===photo||mode===walk))return view(mode===walk?photo:walk);
 if(mode!==walk)return;
 if(moveKeys.includes(e.code)){auto=false;focus=0}
 if(['KeyE','Space'].includes(e.code))interact();
 if(e.code==='KeyG')guidance()
});
window.addEventListener('keyup',e=>pressed.delete(e.code));
window.addEventListener('blur',()=>{pressed.clear();drag=joy=null;jx=jy=0;$('nub').style.transform=''});
document.addEventListener('visibilitychange',()=>{background(!document.hidden&&mode!==pause);last=performance.now();if(document.hidden&&mode===walk)view(pause)});
canvas.addEventListener('pointerdown',e=>{
 if(mode!==walk&&mode!==photo)return;drag={id:e.pointerId,x:e.clientX,y:e.clientY};canvas.setPointerCapture(e.pointerId);focus=0;auto=false
});
canvas.addEventListener('contextmenu',e=>e.preventDefault());
canvas.addEventListener('pointermove',e=>{
 if(!drag||e.pointerId!==drag.id)return;
 const speed=e.pointerType==='mouse'?.0033:.005;
 yaw-=(e.clientX-drag.x)*speed;pitch=clamp(pitch-(e.clientY-drag.y)*speed,-1.26,1.35);drag.x=e.clientX;drag.y=e.clientY
});
canvas.addEventListener('lostpointercapture',()=>drag=null);
function joystick(e){
 if(joy!==e.pointerId)return;
 const r=$('joystick').getBoundingClientRect();let dx=e.clientX-r.x-r.width/2,dy=e.clientY-r.y-r.height/2,n=max(36,hypot(dx,dy));
 jx=dx/n;jy=-dy/n;$('nub').style.transform='translate('+jx*36+'px,'+-jy*36+'px)'
}
$('joystick').onpointerdown=e=>{auto=false;focus=0;joy=e.pointerId;$('joystick').setPointerCapture(joy);joystick(e)};
$('joystick').onpointermove=joystick;$('joystick').onlostpointercapture=()=>{jx=jy=0;joy=null;$('nub').style.transform=''};
window.addEventListener('resize',()=>changeQuality(quality));

function angle(d){return atan2(sin(d),cos(d))}
function lookAt(dx,dz,up,dt){
 const k=1-Math.exp(-dt*6.8);
 yaw+=angle(atan2(-dx,-dz)-yaw)*k;pitch+=(up-pitch)*k
}
function move(dt){
 const open=rank>=3&&doorway()>=.8;
 const ok=(a,b)=>valid(a,b,open,blockers);
 if(mode===walk)elapsed+=dt;
 const oldx=x,oldz=z;
 if(auto&&path.length){
  const [u,v]=path[0],dx=u-x,dz=v-z,d=hypot(dx,dz),q=spots[rank];
  const part=min(1,dt*ROUTE.guide/max(d,.0001));
  if(path.length===1&&d<4.5)lookAt(q.x-x,q.z-z,rank===3?-.13:.065,dt);
  else lookAt(dx,dz,z< -8&&z> -22?.37:.155,dt);
  if(ok(x+dx*part,z+dz*part)){x+=dx*part;z+=dz*part;if(part>=1)path.shift()}
  else if(open||z> -38){auto=false;toast('请稍微挪动，再试引路')}
  if(!path.length){auto=false;focus=.68;toastAt=t;$('toast').classList.remove('visible')}
 }else{
  const has=k=>+pressed.has(k);
  yaw+=(has('ArrowLeft')-has('ArrowRight'))*2.1*dt;
  pitch=clamp(pitch+(has('ArrowUp')-has('ArrowDown'))*1.35*dt,-1.26,1.35);
  let w=has('KeyW')-has('KeyS')+jy,r=has('KeyD')-has('KeyA')+jx;
  let speed=dt*(has('ShiftLeft')||has('ShiftRight')?ROUTE.run:ROUTE.walk)/max(1,hypot(w,r));
  const dx=speed*(r*cos(yaw)-w*sin(yaw)),dz=-speed*(r*sin(yaw)+w*cos(yaw));
  if(ok(x+dx,z))x+=dx;if(ok(x,z+dz))z+=dz;
  if(dz<0&&z< -39.08&&!open&&t>toastAt)toast(rank<3?'山门紧闭，先敲响三座钟':'山门正在开启',2);
  if(focus>0){
   let q=spots[rank];if(q)lookAt(q.x-x,q.z-z,rank===3?-.13:.06,dt);focus-=dt
  }
 }
 const dist=hypot(x-oldx,z-oldz);step+=dist*1.7;
 tilt+=(min(dist/dt/5,1)-tilt)*min(dt*12,1);

}
let clockMinute=-1;
function visibility(id,hidden){const e=$(id);if(e.hidden!==hidden)e.hidden=hidden}
function syncHud(){
 const now=Date.now(),minute=Math.floor(now/60000);
 if(minute!==clockMinute){
  const d=new Date(now);
  $('clock').textContent=[d.getHours(),d.getMinutes()].map(n=>String(n).padStart(2,'0')).join(':');
  clockMinute=minute
 }
 const q=spots[rank],d=q?hypot(x-q.x,z-q.z):1e5,area=region(z);
 near=d<=ROUTE.interact;
 nearWish=wishes.findIndex((a,i)=>!(mask&(1<<i))&&hypot(x-a.x,z-a.z)<2.72);
 if(area!==prevArea){$('place').textContent=prevArea=area}
 const obj=rank===4?'山行圆满 · 自由漫游':(rank===3?'触碰金莲':'敲响'+q.name)+'　'+max(1,Math.round(d))+' 米';
 if(obj!==lastObjective){
  $('objective').textContent=lastObjective=obj;
  $('progress').textContent=min(3,rank)+' / 3';
  [...$('beads').querySelectorAll('i')].forEach((el,k)=>el.classList.toggle('done',rank>k))
 }
 visibility('interact',(!near&&nearWish<0)||auto);
 if(nearWish>=0&&!near){const label='E　收集愿灯 · '+wishes[nearWish].name;if($('interact').textContent!==label)$('interact').textContent=label}
 if(near){const phrase='E　'+(rank===3?'触碰金莲':'敲响'+q.name);if($('interact').textContent!==phrase)$('interact').textContent=phrase}
 visibility('guide',rank>=4||near&&!auto);$('guide').classList.toggle('active',auto);
 if($('guide').dataset.auto!==String(auto)){
  $('guide').dataset.auto=String(auto);$('guide').innerHTML='<span class="pc">G　</span>'+(auto?'停止引路':'循光引路')
 }
 if(t>=toastAt)$('toast').classList.remove('visible');
}
function pin(){
 const q=spots[rank];visibility('pin',!q||near);
 if(!q||near)return;
 const dx=q.x-x,dz=q.z-z,theta=angle(atan2(-dx,-dz)-yaw);
 point.set(q.x,terrain(q.z)+(rank===3?2.35:4.9),q.z).project(camera);
 let px=(1+point.x)*.5,py=(1-point.y)*.5;
 const behind=Math.cos(theta)<.05||point.z>1;
 if(behind){px=theta>0?0:1;py=.54}
 let title=(px<.07?'‹  ':'')+q.name+(px>.93?'  ›':'');
 if(title!==lastPin)$('pin').firstElementChild.textContent=lastPin=title;
 const margin=min(.3,72/innerWidth);
 const tx=Math.round(clamp(px,margin,1-margin)*innerWidth),ty=Math.round(clamp(py,innerHeight<550?.43:.28,.76)*innerHeight);
 $('pin').style.transform=`translate3d(${tx}px,${ty}px,0) translate(-50%,-100%)`
}
function tick(dt,visual=true){
 t+=dt;
 if(mode===walk||mode===photo)move(dt);
 if(mode===finale){
  phase+=dt;const k=1-Math.exp(-dt*2.2);
  yaw+=angle(-yaw)*k;pitch+=(.448-pitch)*k;x-=x*k;z+=(-67-z)*k;
  if(phase>=4.25)view(complete);
 }
 frame(t,dt,rank,ringTime,mask,night);
 if(!visual)return;
 if(mode===walk)syncHud();
 if(mode===menu||mode===pause&&prev===menu){
  camera.position.set(0,7.58,53);camera.rotation.set(.142+.003*sin(t*.22),.009*sin(t*.15),0,'YXZ')
 }else{
  camera.position.set(x,terrain(z)+ROUTE.height+tilt*sin(step*2)*.036,z);
  camera.rotation.set(pitch,yaw,0,'YXZ')
 }
 camera.updateMatrixWorld();if(mode===walk)pin();
}
function animate(now){
 requestAnimationFrame(animate);
 if(document.hidden)return;
 const raw=(now-last)/1000;if(raw<(mode===menu||mode===pause||mode===complete||mode===listen?1/32:1/125))return;
 last=now;let dt=min(.12,raw);
 if(mode===walk&&quality===0){
  seconds+=raw;nFrames++;if(raw>.05)hitches++;
  if(seconds>=1.8&&nFrames>=10){
   fps=nFrames/seconds;
   const bad=hitches/nFrames,area=innerWidth*innerHeight;
   hitches=nFrames=seconds=0;
   const floorRatio=min(.65,Math.sqrt(455000/area)),cap=min(1.03,Math.sqrt(1210000/area));
   if(fps<33||bad>.12){
    clearRuns=0;
    if(ratio>floorRatio+.025){ratio=max(floorRatio,ratio*(fps<24?.78:.87));resize(ratio)}
   }else if(fps>54&&bad<.025){
    if(++clearRuns>=3&&cap>ratio+.045){ratio=min(cap,ratio+.07);resize(ratio);clearRuns=0}
   }else clearRuns=0
  }
 }
 while(dt>1e-6){let h=min(dt,1/45);tick(h,dt-h<=1e-6);dt-=h}
 render()
}
async function init(){
 await build();changeQuality(0);view(menu);tick(1/60);render();$('loader').hidden=true;
 const check=location.hash==='#check';
 if(check||expo)window.demo={
  read:()=>({tiers:levels(),mode,rank,mask,night,fov:camera.fov,nearWish,x,z,near,auto,pitch,yaw,gate:doorway(),playing,cursor,ratio,elapsed,tri:renderer.info.render.triangles,draw:renderer.info.render.calls}),
  tick:(n=1,dt=1/60,draw=true)=>{for(let j=0;j<n;j++)tick(dt,j===n-1);if(draw)render();return window.demo.read()},
  place:(u,v,a=0,b=.14)=>{x=u;z=v;yaw=a;pitch=b;auto=false;focus=0;tick(.01);render()},
  exportLevel,blockers
 };
 last=performance.now();if(!check)requestAnimationFrame(animate)
}
init().catch(e=>{console.error(e);$('loadText').textContent='场景载入失败。请在启用 WebGL 2 的浏览器中打开完整的本地游戏文件。'})
