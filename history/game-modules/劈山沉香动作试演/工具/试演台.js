"use strict";
const $=id=>document.getElementById(id), {frames:F,scenes:S}=window.TAKE;
const mountain='源样/assets/map/huashan-hd/', cache=new Map(), screenCanvas=$('screen');
const D={key:'sample',frame:0,run:true,speed:.25,last:0,offset:0,markers:true,bg:true,follow:true,size:0};
const num=n=>n.toFixed(2), pad=n=>String(n).padStart(2,'0');
const states={idle:'呼吸',run:'跑步',walk:'行走',land:'落地',rise:'上升',airborne:'腾顶',fall:'下落',wall:'挂壁',crawl:'匍匐'};
const acts={swMap:['出剑','转腕','下压','收剑','收稳','复位'],bowMap:['重搭','引弓','张满','离弦','回弹','卸力'],shoot:['搭弓','开弓','张满','收势'],sword:['起剑','挥出','压腕','收剑'],hurt:['受击','后仰','缓冲','回稳'],axe:['举斧','劈下','压低','收斧'],wall:['触墙','挂壁','下滑','蹬离']};
const notice={bullet_fired:'发箭信号',sword_swung:'挥剑信号',interact_requested:'互动信号',attack_started:'斧击启动',player_damaged_stub:'注入受击信号',drop_fixture:'从高处释放',jump:'古道起跳',spring:'弹台启动',land:'接触台面',pull:'拉向钩环',cast:'松开钩环',dash:'冲刺',axe:'空中劈斧',sword:'空中出剑'};
const caption={P01:'P01　正面、右侧、背面。核对短马尾、双发带、青衣、腰灯与短斧。',P01b:'P01b　三分之四视图与四种表情。静态身份参考，未当成剧情动作。',P02a:'P02a　右跑 4 × 2。按行从左到右，鞋底在第 3、7 号姿势离地。',P02L:'P02L　左跑 4 × 2。取自独立稿，持斧手的远近侧与腰灯位置待复核。'};
const isNew=k=>k==='sample'||k==='sampleL';
const phase=q=>acts[q.k]?.[q.i]??states[q.state]??q.state;
function getImage(path){
 if(!cache.has(path)){
   const im=new Image(); im.src=path; cache.set(path,im);
 }
 return cache.get(path);
}
const pic=q=>getImage(F[q.k][q.i].path);
const sky=getImage(mountain+'mountain-sky.png'),far=getImage(mountain+'mountain-far-bg.png');
const assets=[sky,far,...Object.values(F).flat().map(f=>getImage(f.path))];
const layerPath=l=>l.file.replace('res://','源样/');
const materials=['pine_varnish','hemp_rope','brass','blue_iron'].map(k=>getImage('源样/assets/weapon_materials/'+k+'.png'));
const layerSet=new Set(Object.values(S).flatMap(s=>s.rows.flatMap(q=>(q.layers||[]).map(layerPath))));
assets.push(...materials,...[...layerSet].map(getImage));
function weapon(c,q,X,Y,z,front){
 for(const l of q.layers||[]){
  if(l.front!==front)continue;
  const [a,b,d,e,x,y]=l.transform;c.save();c.globalAlpha=l.a;
  c.transform(a*z,b*z,d*z,e*z,X(x),Y(y));c.drawImage(getImage(layerPath(l)),...l.draw);c.restore();
 }
 if(front||!q.axe?.length)return;
 // 以原 grip_segment 的三个实测端点恢复斧柄，按 axe_visual 的轮廓绘出五边形斧头。
 const [[x0,y0],[x,y],[u,v]]=q.axe;
 const tail=Math.hypot(x0-x,y0-y),n=Math.hypot(u-x,v-y);
 c.save();c.translate(X(x),Y(y));c.rotate(Math.atan2(v-y,u-x));c.scale(z,q.sx<0?z:-z);
 const strip=(img,x,width,u,v,h)=>c.drawImage(img,0,img.height*v,img.width*u,img.height*h,x,-1.25,width,2.5);
 for(let start=-tail;start<n+3;start+=22){let width=Math.min(n+3-start,22);strip(materials[0],start,width,width/22,.1,.8)}
 strip(materials[1],-4,8,.6,0,1);strip(materials[2],n-4,3,.25,.1,.4);
 c.translate(n,0);c.beginPath();c.moveTo(0,-6);c.lineTo(4,-5);c.lineTo(8,6);c.lineTo(-5,8);c.lineTo(-3,0);c.closePath();
 c.clip();c.drawImage(materials[3],-13,-6,26,14);c.restore();
}
function text(c,txt,x,y,size=20,col='#fff9df',weight=500,align='left',font='"Microsoft YaHei",sans-serif'){
 c.font=weight+' '+size+'px '+font;c.fillStyle=col;c.textAlign=align;c.textBaseline='middle';c.fillText(txt,x,y);
}
function line(c,x,y,u,v,col,w=2){c.strokeStyle=col;c.lineWidth=w;c.beginPath();c.moveTo(x,y);c.lineTo(u,v);c.stroke()}
function rect(c,x,y,w,h,r,color){c.fillStyle=color;c.beginPath();c.roundRect(x,y,w,h,r);c.fill()}
function mark(c,x,y,color,diamond=false){
 c.save();c.translate(x,y);c.beginPath();
 if(diamond){c.rotate(Math.PI/4);c.rect(-6,-6,12,12)}else c.arc(0,0,7,0,2*Math.PI);
 c.strokeStyle='#123b36';c.lineWidth=3;c.stroke();c.fillStyle=color;c.fill();c.restore();
}
function render(canvas,key,index,opt={}){
 const s=S[key],q=s.rows[index],fresh=isNew(key),c=canvas.getContext('2d',{alpha:false});
 const {markers=true,bg=true,follow=true,size=0,film=false,speed=1}=opt;
 const W=1280,H=film||size?720:644;
 c.save();c.setTransform(canvas.width/W,0,0,canvas.height/H,0,0);
 c.fillStyle='#e3e4d7';c.fillRect(0,0,W,H);
 if(bg){
  c.drawImage(sky,0,0,1536,915,0,0,W,H);
  c.globalAlpha=.76;c.drawImage(far,-90-q.x*.025,H*-0.11,W+225,H*1.22);
  c.globalAlpha=1;
  const wash=c.createLinearGradient(0,0,0,H);wash.addColorStop(0,'rgba(240,238,211,.33)');wash.addColorStop(.65,'rgba(243,239,211,.5)');wash.addColorStop(1,'rgba(128,153,125,.5)');c.fillStyle=wash;c.fillRect(0,0,W,H);
 }else{
  for(let x=0;x<W;x+=40)line(c,x,0,x,H,'#d7dace',1);
  for(let y=0;y<H;y+=40)line(c,0,y,W,y,'#d7dace',1);
 }
 const mid=(s.xmin+s.xmax)*.5;
 const z=size?1280/(s.motor==='lotus_motor'?1280:1920):Math.min((H*.66)/(s.high+8),follow?7:1040/(s.xmax-s.xmin+120));
 const cx=follow?q.x:mid, floor=x=>s.floor+(x-s.origin)*s.slope;
 const X=x=>640+(x-cx)*z,Y=y=>H*.799+(y-floor(cx))*z;
 const y0=Y(floor(cx-640/z)),y1=Y(floor(cx+640/z));
 const earth=c.createLinearGradient(0,H*.68,0,H);earth.addColorStop(0,'#3c6254');earth.addColorStop(1,'#173735');
 c.fillStyle=earth;c.beginPath();c.moveTo(0,y0);c.lineTo(W,y1);c.lineTo(W,H);c.lineTo(0,H);c.closePath();c.fill();
 line(c,0,y0,1280,y1,'#deca92',4);line(c,0,y0+5,1280,y1+5,'#28483f',2);
 const unit=z<1.4?100:25;
 for(let i=Math.floor((cx-640/z)/unit);i<(cx+640/z)/unit;i++){
  const v=i*unit,x=X(v),y=Y(floor(v)),major=i%2===0;
  line(c,x,y+5,x,y+(major?22:13),'#abc0ab',1.5);
  if(major&&y<H-65)text(c,v,x,y+37,16,'#c5d2ba',500,'center','Consolas');
 }
 if(s.wall){const x=X(s.wall),y=Y(s.floor),top=Y(220);
  rect(c,x,top,30*z,y-top,3,'#284844');line(c,x,top,x,y,'#b2c49a',3);
  for(let n=0;n<380;n+=20)line(c,x,Y(220+n),x+12,Y(220+n),'#acbfaa',1.5);
 }
 if(s.rings?.length){
  const [a,b]=s.rings[0];mark(c,X(a),Y(b),'#fcd16f');
  if(q.k==='shoot')line(c,X(q.hx),Y(q.hy),X(a),Y(b),'#966434',2);
 }
 if(q.g&&Math.abs(q.gap)<2){
   c.save();c.translate(X(q.x),Y(floor(q.x)));c.rotate(Math.atan(s.slope));c.fillStyle='#20393342';c.beginPath();c.ellipse(0,0,z*20,z*1.35,0,0,Math.PI*2);c.fill();c.restore();
 }
 weapon(c,q,X,Y,z,false);
 const im=pic(q);c.save();c.translate(X(q.left),Y(q.top));c.scale(z*q.sx,z*q.sy);
 c.imageSmoothingEnabled=true;c.imageSmoothingQuality='high';c.drawImage(im,0,0);c.restore();
 weapon(c,q,X,Y,z,true);
 if(markers){
  if(q.state==='wall')for(let j=0;j<2;j++){
   const y=Y(j?q.oy:q.hy);line(c,X(s.wall-q.edges[j]),y,X(s.wall),y,'#ffd577',5)
  }
  const marker=(x,y,col,diamond=false)=>{c.save();c.translate(X(x),Y(y));if(size)c.scale(.33,.33);mark(c,0,0,col,diamond);c.restore()};
  marker(q.hx,q.hy,'#ffc768');if(q.k!=='swMap')marker(q.ox,q.oy,'#4aded1');marker(q.fx,q.fy,'#fffceb',true);
  if(fresh||q.g)line(c,X(q.fx)-15,Y(floor(q.fx))+2,X(q.fx)+15,Y(floor(q.fx))+2,'#fff2a8',3);
 }
 const tag=fresh?(key==='sample'?'P02a　向右':'P02L　向左'):'08　'+s.title;
 c.font='600 23px "Microsoft YaHei"';const l=c.measureText(tag).width+50;
 rect(c,26,24,l,47,5,'#163a36e8');rect(c,39,43,8,8,4,fresh?'#f79459':'#bed3c0');text(c,tag,60,48,23,'#fffce9',600);
 const meta=film?(fresh?'试演 · 主控新稿':'试演 · 08 对照'):size?size+' × '+(size===960?540:720)+' 原尺':(fresh?'主控新稿':'原工程对照');
 rect(c,1042,24,212,47,5,'#faf6e7c9');text(c,meta,1148,48,21,'#223e36',600,'center');
 const base=H-35;
 rect(c,0,H-68,W,68,0,'#142f2eef');
 text(c,(film?'劈山  /  ':'')+s.job+'   '+(fresh?'跑步样板':q.k)+'   '+pad(q.i),32,base,22,'#f8e9bf',600);
 const stepMessage=film&&q.base==='hurt'&&!q.visible?'  ·  受击被遮':film&&q.events.length?'  ·  '+(notice[q.events[0]]||q.events[0]):(film&&(key==='axe'||key==='mapAxe')?'  ·  '+({idle:'待机',windup:'准备',active:'生效',recovery:'恢复'}[q.weapon]||''):'' );
 text(c,phase(q)+stepMessage,640,base,23,'#fffcec',500,'center');
 text(c,(film?(speed===1/3?'⅓':speed)+'×    ':'')+(film?pad(index+1)+' / '+s.rows.length:'步 '+pad(index)+' / '+(s.rows.length-1))+'   ·   '+(index/60).toFixed(3)+' s',1244,base,22,'#f0f2dc',500,'right','Consolas,"Microsoft YaHei"');
 c.restore();
}
for(const s of Object.values(S)){
 s.xmin=Math.min(...s.rows.map(q=>q.x));s.xmax=Math.max(...s.rows.map(q=>q.x));
 s.high=Math.max(...s.rows.map(q=>s.floor+(q.x-s.origin)*s.slope-q.top-F[q.k][q.i].box[1]*q.sy));
}
function thumb(q,canvas){
 const f=F[q.k][q.i], [a,b,r,d]=f.box, h=d-b+1,w=r-a+1, scale=Math.min(144/h,138/w);
 const c=canvas.getContext('2d');c.imageSmoothingQuality='high';c.translate(76,151);c.scale(q.sx<0?-1:1,1);
 c.drawImage(pic(q),a,b,w,h,-w*scale*.5,-h*scale,w*scale,h*scale);
}
function draw(){
 const s=S[D.key],t=D.frame,q=s.rows[t];
 render(screenCanvas,D.key,t,D);
 $('seek').value=t;$('pos').textContent='步 '+pad(t)+' / '+(s.rows.length-1);
 $('phase').textContent=phase(q);$('pose').textContent=(isNew(D.key)?'run':q.k)+' '+pad(q.i);
 $('vx').textContent=num(q.vx);$('metric').textContent=q.state==='wall'?'双掌距墙':'离地距离';
 $('gap').textContent=q.state==='wall'?q.edges.map(num).join(' / '):num(q.gap);
 document.querySelector('.dot1').textContent=q.k==='bowMap'?'弓把':q.k==='swMap'?'剑柄':'主手';
 document.querySelector('.dot2').textContent=q.k==='bowMap'?'弦扣':'副手';
 $('mainH').textContent=num(q.hx)+' , '+num(q.hy);$('offH').textContent=q.k==='swMap'?'未绑定':num(q.ox)+' , '+num(q.oy);
 let hit='';
 for(let i=t;i>=Math.max(0,t-12);i--)if(s.rows[i].events.length){hit='第 '+i+' 步　'+s.rows[i].events.map(e=>notice[e]||e).join('、');break}
 const stage={idle:'',windup:'准备',active:'生效',recovery:'恢复'}[q.weapon]||'';
 $('event').textContent=(q.base==='hurt'&&!q.visible?'受击被遮　':'')+(stage?'斧击判定 · '+stage+'　':'')+hit;
 for(const child of $('strip').children)child.setAttribute('aria-current',String(child.dataset.pose===q.k+':'+q.i));
}
function running(x){
 D.run=x;D.last=0;$('play').setAttribute('aria-label',x?'暂停':'播放');
 $('pauseIcon').hidden=!x;$('playIcon').hidden=x;
 $('pauseIcon').toggleAttribute('hidden',!x);$('playIcon').toggleAttribute('hidden',x);
}
function seek(n){running(false);D.offset=0;D.frame=Math.max(0,Math.min(n,S[D.key].rows.length-1));draw()}
function select(key,auto=true){
 D.key=key;D.frame=0;D.offset=0;
 const s=S[key],fresh=isNew(key),job=s.job;
 document.querySelectorAll('#tabs button').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.job===job)));
 const list=Object.keys(S).filter(k=>S[k].job===job);
 $('catalog').textContent=job;$('count').textContent=list.length+' 段';
 if($('clips').dataset.job!==job){
  $('clips').replaceChildren();$('clips').dataset.job=job;
  for(const k of list){
   const b=document.createElement('button');b.textContent=S[k].title;b.dataset.new=isNew(k);b.dataset.id=k;b.onclick=()=>select(k);$('clips').appendChild(b);
  }
  $('clips').scrollLeft=0;$('clips').scrollTop=0;
 }
 for(const b of $('clips').children)b.setAttribute('aria-current',String(b.dataset.id===key));
 $('stamp').textContent=fresh?(key==='sample'?'P02a':'P02L'):job;
 $('sourceName').textContent=fresh?'主控新稿':(s.motor==='player'?'08 基础层':s.motor==='adapter'?'08 地表适配':'08 古道对照');
 $('title').textContent=s.title;$('note').textContent=s.note;
 $('movie').href='运行记录/1218/'+job+'/试演.mp4';$('check').href='运行记录/1218/'+job+'/验收.md';
 $('seek').max=s.rows.length-1;
 $('strip').replaceChildren();
 const seen=new Set();
 s.rows.forEach((q,i)=>{
  const id=q.k+':'+q.i;if(seen.has(id))return;seen.add(id);
  const b=document.createElement('button');b.dataset.pose=id;b.title=id+' · 第 '+i+' 步';b.setAttribute('aria-label',b.title);
  const cv=document.createElement('canvas');cv.width=152;cv.height=160;thumb(q,cv);b.appendChild(cv);
  const tag=document.createElement('span');tag.textContent=pad(q.i);b.appendChild(tag);b.onclick=()=>seek(i);
  $('strip').appendChild(b);
 });
 $('strip').scrollLeft=0;running(auto);draw();
}
function animate(ts){
 if(D.run){
  if(D.last)D.offset+=Math.max(0,ts-D.last)*D.speed*0.06;
  const delta=Math.floor(D.offset);D.last=ts;
  if(delta){D.offset-=delta;D.frame=(D.frame+delta)%S[D.key].rows.length;draw()}
 }
 requestAnimationFrame(animate);
}
function showRef(id){
 $('sheet').src='源样/'+id+'.png';$('caption').textContent=caption[id];
 for(const b of $('refsNav').children)b.setAttribute('aria-pressed',String(b.dataset.ref===id));
}
async function init(){
 await Promise.all(assets.map(a=>a.decode()));
 $('busy').hidden=true;
 $('play').onclick=()=>running(!D.run);$('seek').oninput=e=>seek(+e.target.value);
 $('speed').onchange=e=>{D.speed=+e.target.value;D.last=0};
 for(const b of document.querySelectorAll('[data-move]'))b.onclick=()=>seek(D.frame+Number(b.dataset.move));
 for(const b of document.querySelectorAll('[data-job]'))b.onclick=()=>select(Object.keys(S).find(k=>S[k].job===b.dataset.job));
 for(const [id,key] of [['pins','markers'],['follow','follow'],['bg','bg']])$(id).onchange=e=>{D[key]=e.target.checked;draw()};
 $('size').onchange=e=>{D.size=+e.target.value;screenCanvas.width=D.size||1280;screenCanvas.height=D.size?D.size*9/16:644;screenCanvas.style.aspectRatio=D.size?'16/9':'1280/644';draw()};
 for(const b of $('refsNav').children)b.onclick=()=>showRef(b.dataset.ref);
 $('refBtn').onclick=()=>{running(false);showRef('P01b');$('refs').showModal()};
 $('tabNotes').onclick=()=>{running(false);$('help').showModal()};
 for(const b of document.querySelectorAll('[data-close]'))b.onclick=()=>b.closest('dialog').close();
 document.addEventListener('keydown',e=>{
  if(document.querySelector('dialog[open]')||e.target.matches('input,select'))return;
  if(e.code==='Space'&&!e.target.matches('button')){e.preventDefault();running(!D.run)}
  if(e.key==='ArrowRight'||e.key==='ArrowLeft'){e.preventDefault();seek(D.frame+(e.key==='ArrowRight'?1:-1))}
 });
 const initial=location.hash.slice(1);
 select(Object.hasOwn(S,initial)?initial:'sample',!matchMedia('(prefers-reduced-motion: reduce)').matches);
 window.lab={select,render,seek,running,state:D,scenes:S,frames:F};requestAnimationFrame(animate);
}
init().catch(e=>{$('busy').textContent='本地资源加载失败，请保持动作台与源样、运行记录、工具在同一目录。';console.error(e)});


