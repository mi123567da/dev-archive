(()=>{
'use strict';
const G=makeGame(DB),{rooms,edges,config:C,quests}=DB;
const $=id=>document.getElementById(id),cv=$('screen'),g=cv.getContext('2d',{alpha:false});
const camera=C.camera,W=camera.width,H=camera.height,k=1280/W;
const gold='#ffd589',pale='#b9e8dc',cyan='#7de3cf',red='#ff8971',ink='#102831';
const theme={
 mist:['#153b4c','#78b3b6','#cde1cb','#53868e','#396770','#224852','#18353e','#88bcb7'],
 night:['#1c253d','#526389','#a8b7c6','#4e6083','#374968','#263556','#1d2b46','#9faadb'],
 fire:['#482e37','#b76f59','#f7bd81','#a5604b','#733f3a','#492e36','#34282e','#db9b70'],
 high:['#21465d','#7d9eae','#f5dcad','#748e9d','#486878','#2b4659','#1a3340','#c2d7ce']
};
let paused=false,debug=false,backKey='',grad,sky,queued={},keys=new Set(),last=null,acc=0;
function line(points,color,w=1){
 g.beginPath();for(let [i,p] of points.entries())i?g.lineTo(...p):g.moveTo(...p);
 g.strokeStyle=color;g.lineWidth=w;g.stroke();
}
function poly(points,color){g.beginPath();for(let [i,p] of points.entries())i?g.lineTo(...p):g.moveTo(...p);g.closePath();g.fillStyle=color;g.fill()}
function dot(x,y,r,color){g.beginPath();g.arc(x,y,r,0,2*Math.PI);g.fillStyle=color;g.fill()}
function box(x,y,w,h,t){g.fillStyle=t;g.fillRect(x,y,w,h)}
function text(v,x,y,col,size=16,weight=500,align='center'){
 g.font=weight+' '+size+'px "Microsoft YaHei UI","Microsoft YaHei",sans-serif';g.textAlign=align;
 g.textBaseline='middle';g.fillStyle=col;g.fillText(v,x,y);
}
function path(x,y,r,t){poly([[x,y-r],[x+r,y],[x,y+r],[x-r,y]],t)}
function background(s,pal){
 if(sky!==pal){
   sky=pal;grad=g.createLinearGradient(0,0,0,H);
   grad.addColorStop(0,pal[0]);grad.addColorStop(.63,pal[1]);grad.addColorStop(1,pal[2]);
 }
 box(0,0,W,H,grad);
 let sun=826-(s.cx-640)*.07;
 dot(sun,112,77,'#fff3c80f');dot(sun,112,61,'#ffe6af16');dot(sun,112,49,'#ffedbc');
 let n=Object.keys(rooms).indexOf(s.room);
 for(let a=0;a<3;a++){
   let dx=-(s.cx-640)*(.06+.07*a),dy=-(s.cy-350)*.09+41*a;
   let pts=[[-200,H+8]];
   for(let m=-2;m<13;m++){
     const u=m*144+dx-a*48,b=188+dy+67*Math.sin(m*1.81+n*.8+a*2.7)+a*49;
     pts.push([u,b+65],[u+59,b],[u+91,b+17],[u+100,b+48]);
   }
   pts.push([1450,H+8]);poly(pts,pal[3+a]);
 }
 for(let j=0;j<6;j++){
   let x=(j*297+230+n*197+s.tick*.08)%(W+470)-220,y=135+(j*82+n*33)%265;
   poly([[x-80,y],[x,y-4],[x+132,y],[x+47,y+4]],'#e8f3e526');
 }
 for(let a=0;a<3;a++){
   let x=212+a*29+(s.tick*.08)%160, y=121-a*11+Math.sin(s.tick*.03+a)*4;
   line([[x-8,y-4],[x,y],[x+10,y-6]],'#1837479c',1.7);
 }
}
function shelf(points,i,pal,s){
 const [a,y]=points[0],[b,z]=points.at(-1),len=b-a;
 const base=i===0&&!['S','U','W'].includes(s.room);
 const depth=base?520:Math.min(82,26+len*.08);
 const edge=points.map(([x,u])=>[x,u+9]);
 const underside=points.map(([x,u],j)=>[x+(j===0?22:j===points.length-1?-22:0),u+depth]).reverse();
 poly([...points,...underside],pal[6]);
 poly([...points,...edge.reverse()],pal[7]);
 for(let j=0;j<points.length-1;j++){
   let [x,u]=points[j],[v,t]=points[j+1],w=v-x;
   poly([[x+7,u+11],[x+w*.76,u*.24+t*.76+11],[x+w*.39,u+Math.min(depth,45)]],'#feffed0d');
 }
 line(points,'#d2eddc',2.5);
 if(!base){
   for(let x=a+25;x<b-12;x+=38){let yy=G.height(points,x);line([[x,yy+13],[x-5,yy+18]],'#f6f3cd55',2)}
 }
 if(debug){
   line(points,'#53fff0',2);
   points.forEach(([x,y])=>dot(x,y,4,'#f9a864'));
   text('L'+i,a+30,y+27,cyan,14);
 }
}
function tag(x,y,str,color,primary=false){
 const w=str.length*15.6+24,h=25;
 const s=G.s,left=s.cx-W/2+w/2+7,right=s.cx+W/2-w/2-7;
 x=Math.max(left,Math.min(right,x));
 if(y<s.cy-H/2+13||y>s.cy+H/2-13)return;
 // 跳过门牌高度时，文字移至人物另一侧，避免压住头和披带。
 if(Math.abs(x-s.x)<w/2+46&&y>s.y-83&&y<s.y+15){
   const gap=w/2+56,dx=s.x+gap<=right?gap:-gap;
   x=Math.max(left,Math.min(right,s.x+dx));
 }
 poly([[x-w/2-5,y],[x-w/2,y-13],[x+w/2,y-13],[x+w/2+5,y],[x+w/2,y+13],[x-w/2,y+13]],primary?'#3c321f':'#102932e8');
 if(primary)line([[x-w/2,y+13],[x+w/2,y+13]],gold,1.6);
 text(str,x,y+.5,color,15.4,600);
}
function gate(p,s){
 const e=edges[p.edge], [x,y]=p.at,guide=s.goal===p,closed=G.locked(p),seal=!closed&&G.sealed(p);
 const color=closed?'#adc2c4':seal?red:guide?gold:pale;
 if(Math.abs(s.cx-x)>W/2+15)return;
 const cable=C.rides[e.id];
 if(cable&&e.id!=='B26'){
   const end=x<640?-180:1460;
   line([[x,y-66],[end,y-125]],'#253f43',5);line([[x,y-66],[end,y-125]],'#ceaf76',2);
 }
 const base=guide?'#a57843':'#446264';
 box(x-26,y-6,52,6,base);
 line([[x-19,y-5],[x-19,y-60],[x,y-75],[x+19,y-60],[x+19,y-5]],ink,6);
 line([[x-19,y-5],[x-19,y-60],[x,y-75],[x+19,y-60],[x+19,y-5]],color,2);
 if(guide){dot(x,y-42,28,'#ffe38f1a');dot(x,y-42,20,'#ffc45f26')}
 if(seal){
   line([[x-13,y-21],[x+13,y-61]],red,5);line([[x-13,y-61],[x+13,y-21]],red,5);
 }else if(closed){
   line([[x-6,y-40],[x-6,y-49],[x,y-52],[x+6,y-49],[x+6,y-40]],color,2);
   box(x-9,y-42,18,14,color);dot(x,y-36,2,ink);
 }else{
   path(x,y-42,11,color);path(x,y-42,5,base);line([[x,y-29],[x,y-17]],color,2);
 }
 let dx=s.room==='axis'&&x===524?-6:s.room==='axis'&&x===634?9:0;
 let label=rooms[p.to].name;
 if(guide&&cable)label=e.name;
 tag(x+dx,y-97,label,color,guide);
}
function hero(s){
 const x=s.x,y=s.y,o=s.face;
 g.save();g.translate(x,y);g.scale(o,1);
 let run=s.f>=0&&Math.abs(s.vx)>4;
 const phase=run?Math.sin(s.moving*.045):0,arm=s.hitTime>0?Math.cos((.45-s.hitTime)*6):0;
 if(s.f>=0){g.fillStyle='#05141a88';g.beginPath();g.ellipse(0,0,19,3.5,0,0,Math.PI*2);g.fill()}
 for(let j of [-1,1]){
   let xx=j*(s.f<0?10:6+phase*8),lift=run?Math.max(0,j*Math.cos(s.moving*.045))*6:s.f<0&&j===1?8:0;
   line([[0,-23],[xx/2+2,-12-lift],[xx,-3-lift]],'#132435',8);
   line([[xx-3,-2-lift],[xx+5,-2-lift]],'#422d29',4);
 }
 let wave=Math.sin(s.tick*.12)*3;
 poly([[-3,-43],[-20,-46],[-31,-42+wave],[-49,-48+wave],[-38,-36+wave],[-20,-35],[-4,-38]],'#db5035');
 poly([[-9,-40],[9,-40],[11,-27],[16,-15],[1,-19],[-16,-14],[-10,-30]],'#fff0cf');
 poly([[-8,-40],[7,-28],[10,-33],[4,-40]],'#417172');
 box(-10,-29,21,4,'#b54b32');
 line([[-6,-39],[-14,-30],[-12-phase*5,-25]],'#e5c795',6);
 line([[7,-38],[11+phase*5,-31],[16+phase*6,-30-arm*16]],'#ffedc7',6);
 dot(1,-50,10,'#18303a');dot(3,-49,7.4,'#f4bd8d');
 poly([[-9,-48],[-9,-56],[-4,-61],[6,-59],[12,-56],[6,-54],[-2,-53],[-5,-45]],'#152832');
 dot(-4,-62,4.8,'#142934');line([[-7,-58],[0,-58]],gold,1.8);
 line([[-10,-42],[9,-41]],'#ed613b',5);
 dot(7,-50,1.2,ink);
 if(s.ride&&!s.ride.off){line([[6,-38],[14,-57],[5,-73]],'#f8d7a3',5);dot(5,-74,5,gold)}
 if(s.progress>=1){
   line([[-15,-47],[-20,-39],[-21,-28],[-14,-17]],gold,2);line([[-15,-47],[-14,-17]],'#f3e7ba',1);
 }
 if(s.hitTime>0){
   g.save();g.translate(10,-32);g.rotate(1.25-arm*1.75);
   line([[0,0],[1,-44]],'#e8bb6b',4);poly([[0,-41],[17,-48],[16,-28],[0,-35]],'#e1f1db');g.restore();
 }
 g.restore();
 if(debug){
   g.strokeStyle='#ff987d';g.lineWidth=1.3;g.strokeRect(x-15,y-58,30,58);dot(x,y,3,'#ff6b67');
 }
}

function render(){
 const s=G.s,room=rooms[s.room],pal=theme[room.zone],ride=s.ride;
 g.setTransform(k,0,0,k,0,0);background(s,pal);
 g.save();g.translate(W/2-s.cx,H/2-s.cy);
 if(ride){
   let ps=[];
   for(let i=0;i<=64;i++){let [x,y]=G.rideAt(i/64,ride.spec);ps.push([x+5,y-74])}
   line(ps,ink,7);line(ps,gold,2.4);
   for(let j of [0,1]){
     let [x,y]=G.rideAt(j,ride.spec),end=edges[ride.p.edge][j?'b':'a'];
     shelf([[x-95,y],[x+95,y]],1,pal,s);
     tag(x,y-111,rooms[end].name,gold,true);
     line([[x,y],[x,y-74]],ink,6);
   }
 }else{
   room.lines.forEach((l,i)=>shelf(l,i,pal,s));
   const below=G.lower();
   if(below){
     let [x,y,f]=below,ln=room.lines[f];
     const a=Math.max(x-62,ln[0][0]+4),b=Math.min(x+62,ln.at(-1)[0]-4);
     let ls=[[a,G.height(ln,a)],...ln.filter(([xx])=>xx>a&&xx<b),[b,G.height(ln,b)]];
     line(ls,'#62f3d9',5);
     for(let q=0;q<=2;q++)dot(x,s.y+22+q*9,2.4,cyan);
     if(!room.ports.some(p=>Math.abs(p.at[0]-x)<90&&p.at[2]===f))tag(x,y-25,'下穿落点',cyan);
   }
   for(const [x,y] of room.springs){
     for(let i=0;i<3;i++){
       let yy=y-8-i*9;
       line([[x-34,yy],[x-16,yy-6],[x,yy],[x+16,yy-6],[x+34,yy]],'#86f7ee',3);
     }
     for(let i=0;i<7;i++)dot(x+Math.cos(i*3)*29,y-27-(s.tick+i*18)%68,2.6,'#a3faf08c');
     tag(x,y-104,'鸣泉 · 起跳',cyan);
   }
   for(const seed of room.seeds){
     if(s.seeds.has(seed.id))continue;
     let [x,y]=seed.at;y-=30+Math.sin(s.tick*.057)*3;
     dot(x,y,14,'#62ebc632');path(x,y-3,7,cyan);
     poly([[x-13,y-3],[x-5,y],[x,y+10],[x+5,y],[x+13,y-3],[x+8,y+7],[x,y+11],[x-8,y+7]],'#ddfbed');
   }
   room.ports.forEach(p=>gate(p,s));
   const q=G.quest();
   if(q){
     let [x,y]=q.at;
     box(x-20,y-7,40,7,'#d39154');
     poly([[x-18,y-7],[x-8,y-96],[x+8,y-96],[x+18,y-7]],'#ffd08336');
     path(x,y-43,16,gold);path(x,y-43,9,ink);path(x,y-43,5,'#f9d173');
     tag(x,y-104,q.title,gold,true);
   }
 }
 hero(s);g.restore();
 if(debug){
   box(0,0,W,28,'#0c2329ee');
   text('x '+s.x.toFixed(1)+'   y '+s.y.toFixed(1)+'   ·   L'+s.f+'   ·   vx '+s.vx.toFixed(1)+'   vy '+s.vy.toFixed(1)+'   ·   视心 '+s.cx.toFixed(0)+' / '+s.cy.toFixed(0)+'   ·   60 Hz',16,14,cyan,14,500,'left');
 }
 const goal=s.goal;
 let here=ride?edges[ride.p.edge].name:room.name;
 let caption=ride?rooms[ride.p.to].name:goal?.title||(goal?rooms[goal.to].name:'母子归家');
 const key=here+' '+caption+' '+s.progress+' '+s.seeds.size;
 if(key!==backKey){
   backKey=key;$('room').textContent=here;
   $('route').innerHTML='<small>'+(ride?'前往':goal?.title?'当前任务':s.progress===17?'归途':'下一站')+'</small>'+caption;
   $('count').textContent='莲子 '+s.seeds.size+'/17';
   Array.from($('items').children).forEach((el,i)=>el.classList.toggle('active',s.progress>=[1,15,16][i]));
 }
 const tip=G.tip();
 if($('hint').textContent!==tip)$('hint').textContent=tip;
}
function clear(){queued={};keys.clear();acc=0;last=null}
function toggle(forced){
 paused=forced===undefined?!paused:forced;
 clear();$('page').hidden=!paused;
 if(!paused){$('resume').blur();return}
 const s=G.s,m=rooms[s.room],q=quests[s.progress];
 $('restart').textContent='重新出发';
 $('title').textContent=s.progress===17?'山开月明 · 救母归来':'山中行程';
 $('location').textContent=m.name+'　·　莲子 '+s.seeds.size+' / 17';
 $('task').textContent=q?'下一件事　去'+rooms[q.room].name+'，'+q.title+'。':'救母已成。经峰顶裂隙回山脚，或走支路集齐莲子。';
 $('ways').innerHTML=m.ports.map(p=>{
   const e=edges[p.edge],dx=p.at[0]-s.x,dy=p.at[1]-s.y;
   const side=(Math.abs(dx)<49?'':dx<0?'左':'右')+(Math.abs(dy)<70?'':dy<0?'上':'下')||'此处';
   const desc=G.locked(p)?'需'+G.names[e.need]:G.sealed(p)?'破纹':e.name;
   return '<span class="'+(s.goal===p?'next':'')+'">'+side+' · '+rooms[p.to].name+'　'+desc+'</span>';
 }).join('');
 $('visited').textContent='已访 '+s.seen.size+' / 22　·　古道与地表';
 $('track').innerHTML=Object.entries(rooms).map(([id,r])=>s.room===id?'<strong>◆ '+r.name+'</strong>':s.seen.has(id)?'<b>✓ '+r.name+'</b>':'<span>· '+r.name+'</span>').join('');
 $('resume').focus();
}
function diag(){debug=!debug;$('diag').textContent=(debug?'隐藏':'显示')+'碰撞线　F2';render()}
$('diag').onclick=diag;$('map').onclick=()=>toggle();$('resume').onclick=()=>toggle(false);
$('restart').onclick=()=>{if($('restart').textContent==='确认重来'){G.reset();toggle(false);render()}else $('restart').textContent='确认重来'};
function press(code){
 if(keys.has(code))return;
 if(['KeyM','Escape'].includes(code)){toggle();return}
 if(code==='F2'){diag();return}
 if(paused)return;
 keys.add(code);
 if(['Space','ArrowUp','KeyW'].includes(code)){queued.jump=true;queued.down=keys.has('ArrowDown')||keys.has('KeyS')}
 if(code==='KeyE')queued.use=true;
 if(code==='KeyK')queued.axe=true;
 if(code==='KeyQ')queued.recover=true;
}
const codes=['KeyA','KeyD','KeyW','KeyS','KeyE','KeyK','KeyQ','KeyM','ArrowLeft','ArrowRight','ArrowDown','ArrowUp','Space','Escape','F2'];
window.addEventListener('keydown',e=>{
 if(e.altKey||e.metaKey||e.ctrlKey||!codes.includes(e.code))return;
 if(paused&&e.code==='Space'&&e.target.tagName==='BUTTON')return;
 e.preventDefault();if(!e.repeat)press(e.code);
});
window.addEventListener('keyup',e=>keys.delete(e.code));
window.addEventListener('blur',()=>{if(!paused&&!test)toggle(true);else clear()});
for(let el of document.querySelectorAll('[data-key]')){
 el.onpointerdown=e=>{e.preventDefault();el.setPointerCapture(e.pointerId);press(el.dataset.key)};
 el.onlostpointercapture=()=>keys.delete(el.dataset.key);
}
function tick(){
 if(paused)return;
 G.step({...queued,axis:Number(keys.has('ArrowRight')||keys.has('KeyD'))-Number(keys.has('ArrowLeft')||keys.has('KeyA')),
  down:queued.down||keys.has('ArrowDown')||keys.has('KeyS'),float:keys.has('Space')||keys.has('ArrowUp')||keys.has('KeyW')});
 queued={};
}
function frame(now){
 let seconds=last===null?0:(now-last)/1000;last=now;
 if(!paused){
   acc+=Math.min(.15,seconds);
   while(acc+1e-9>=1/C.stepHz){tick();acc-=1/C.stepHz}
   render();
 }
 requestAnimationFrame(frame);
}
// 无头验收使用同一个游戏实例与绘制代码，逐个输入帧推进，无跳关或进度赋值。
const test=location.hash==='#replay';
if(test)window.P12={sample:()=>({room:G.s.room,x:G.s.x,y:G.s.y,f:G.s.f,progress:G.s.progress,cd:G.s.cd,visits:G.s.visits,
   seeds:G.s.seeds.size,mask:G.s.seals,seen:G.s.seen.size,falls:G.s.rescues,tick:G.s.tick,tip:G.tip()}),
   replay(frames){for(const v of frames)G.step(v);render();return this.sample()},
   keyboard(n){for(let i=0;i<n;i++)tick();render();return this.sample()},paint:render};
render();if(!test)requestAnimationFrame(frame);
})();
