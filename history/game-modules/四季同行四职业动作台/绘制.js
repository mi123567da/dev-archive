// 纯表现层。样板人物由关节分层绘制。旧 PNG 仅用于独立对照窗与可关闭的背景特效。
(()=>{
'use strict';
const {pose,gait,scale,add,sub,mix,towards,normal,len,smooth,clamp}=StageMotion;
const {sin,cos,PI}=Math,TAU=PI*2;
const ink='#251f2b',gold='#f6cb80',cream='#fff0d2';
const palettes={
 shade:['#473458','#302338','#8663a3','#cda6f3','#cec3de'],
 bloom:['#e6f0fa','#6e80ac','#8db7ee','#aed2ff','#dbe7ff'],
 gale:['#34484b','#202a35','#547370','#7fe0c7','#d6e5dd'],
 blade:['#814839','#402832','#c55243','#ff9371','#3d2a30']
};
const cache=new Map(),base='对照源/public/assets/animations/';
function asset(src){
 if(!cache.has(src)){const im=new Image();im.src=base+src;cache.set(src,im);}
 return cache.get(src);
}
function load(){
 const m=REPLAY.manifest;
 const files=[...Object.values(m.heroBases),...Object.values(m.animations).flatMap(a=>a.frames)];
 return Promise.all([...new Set(files.map(f=>f.src))].map(s=>asset(s).decode()));
}
function frameAt(key,ms){
 const a=REPLAY.manifest.animations[key];if(!a)return null;
 const total=a.frames.reduce((v,f)=>v+f.durationMs,0);
 if(ms>=total&&!a.loop)return null;
 let dt=ms%total;
 for(const [i,f] of a.frames.entries()){if(dt<f.durationMs)return {i,key,src:f.src,anchor:f.anchor||a.anchor,height:a.height||82};dt-=f.durationMs;}
 return null;
}
function legacy(id,mode,take,f){
 const x=take.frames[f],walk=['walk','turn'].includes(mode)||(mode==='brake'&&f<30)||(id==='gale'&&['primary','secondary','utility'].includes(mode));
 if(x.dead)return {key:'倒地标记',dead:true};
 const old=x.old&&id!=='bloom'?frameAt(x.old[0],x.old[1]):null;
 return old||(walk&&frameAt('hero_walk_'+id,1000*f/60))||{key:'待机底图',...REPLAY.manifest.heroBases[id]};
}
function tools(c){
 const shape=(fill,line,width=1)=>{if(fill){c.fillStyle=fill;c.fill();}if(line){c.lineWidth=width;c.strokeStyle=line;c.stroke();}};
 const path=(points,fill,line,width=1,open=false)=>{
  c.beginPath();c.moveTo(...points[0]);for(const p of points.slice(1))p.length===4?c.quadraticCurveTo(...p):c.lineTo(...p);
  if(!open)c.closePath();shape(fill,line,width);
 };
 const stroke=(a,b,w,color)=>{c.beginPath();c.moveTo(...a);c.lineTo(...b);shape(null,color,w);};
 const ring=(p,w,h,color,border,n=1)=>{c.beginPath();c.ellipse(...p,w,h,0,0,TAU);shape(color,border,n);};
 const txt=(s,x,y,color='#f8ecd0',font=12,align='left')=>{c.fillStyle=color;c.font='500 '+font+'px Microsoft YaHei, sans-serif';c.textAlign=align;c.fillText(s,x,y);};
 return {path,stroke,ring,txt};
}
function body(c,p){
 c.save();c.lineJoin=c.lineCap='round';
 const {path,stroke,ring}=tools(c);
 const {id,pelvis:hip,chest,head,ang:a,side,hem,arms,hands,legs,fall,t,tilt}=p;
 const [main,shadow,trim,accent,hair]=palettes[id], skin=REPLAY.rig[id].skin;
 const draw=(o,x,y)=>add(o,[x,y]),H=(x,y)=>draw(head,x,y),C=(x,y)=>draw(chest,x,y),B=(x,y)=>draw(hip,x,y);
 const contour=(a,b,w,f)=>{stroke(a,b,w+1.6,ink);stroke(a,b,w,f);};
 const trail=-cos(p.body), flutter=hem+sin(t*4)*1.4,wind=trail*(15+flutter);
 const fore=cos(a)>0?1:0,back=1-fore;
 // 衣摆从肩、腰和脚分别取样，头发、围巾与手臂独立运动。
 const edge=B(wind*1.13,(18+sin(t*3)*1.8)*(1-fall));
 const cape=id==='blade'?'#af3d37':shadow;
 path([C(-7,0),[...B(wind,1),...edge],B(wind*.5,12*(1-fall)),B(7,14*(1-fall)),C(8,-1)],cape,ink,1.25);
 path([C(-5,1),[...B(wind*.8,3),...edge]],null,trim,1.35,true);
 if(id==='gale'||id==='blade'){
  const end=C(wind*1.45,5+cos(t*4)*3);
  path([C(0,-3),[...C(wind*.8,3),...end],draw(end,2,5),[...C(wind*.82,8),...C(0,2)]],id==='gale'?accent:trim,ink,.8);
 }
 function leg(i){
  const [u,v,w]=legs[i],toe=add(w,towards(a,4,.38));toe[1]-=1;
  contour(u,v,7.7,i===back?shadow:main);
  contour(v,draw(w,0,-2),5.7,shadow);
  stroke(mix(v,w,.32),mix(v,w,.4),5.6,trim);
  contour(draw(w,0,-1.8),toe,4.2,shadow);
  stroke(draw(w,0,.45),draw(toe,0,1.5),1.1,gold);
 }
 function arm(i){
  const [u,v,w]=arms[i];
  contour(u,v,8,i===back?shadow:main);contour(v,w,6.3,i===back?shadow:trim);
  if(['bloom','gale'].includes(id))path([draw(v,-3,-1),draw(v,-3,9*(1-fall)),draw(w,4,2),draw(w,1,-3)],i===back?shadow:main,ink,.7);
  stroke(mix(v,w,.64),mix(v,w,.78),6.5,gold);ring(w,2.6,2.7,skin,ink,.83);
 }
 leg(back);leg(fore);arm(back);
 const skirt=id==='bloom'?17:id==='gale'?14:10;
 const lower=(id==='bloom'?20:id==='gale'?12:9)*(1-fall)+2;
 path([C(-8,-2),C(8,-2),[...B(7,1),...B(skirt+wind*.25,lower-2)],[...B(wind*.18,lower+4),...B(-skirt+wind*.25,lower-2)],B(-7,-6)],main,ink,1.1);
 path([C(-7,0),B(2,-7),B(wind*.23+3,lower),B(-skirt+wind*.25,lower-2),B(-6,-6)],shadow,null);
 path([C(7,-1),B(0,-6),B(-4+wind*.28,lower)],null,gold,1,true);
 stroke(B(-7,-5),B(7,-5),4,trim);ring(B(1,-5),2.3,2.3,gold,ink,.8);
 if(id==='blade')for(let j=0;j<3;j++)stroke(C(-6,4+j*4),C(6,4+j*4),1.3,'#d8975a');
 if(id==='bloom')for(let j=-1;j<=1;j++)ring(B(j*8+wind*.21,lower-3),1.4,1.6,accent);
 if(id==='gale')stroke(C(-6,0),C(5,10),2.4,'#f0e6c8');
 stroke(C(-7,-1),C(7,0),5.4,id==='blade'?trim:id==='gale'?accent:shadow);
 function drawHead(){
 const fx=cos(a)*3.6,fy=sin(a)*2;
 if(id==='blade')ring(H(-fx*1.3,-9),5.6,5.8,hair,ink);
 if(id==='bloom'||id==='shade'){
  path([H(-7,-5),[...H(-8,14),...C(-12+wind*.35,14)],C(0,9),C(9,13),H(8,-4)],id==='shade'?shadow:hair,ink,.93);
 }
 ring(head,9.2,10,hair,ink,1.1);
 const lookingBack=sin(a)<-.83;
 if(!lookingBack){
  ring(H(fx,1+fy),6.9,7.6,skin,ink,.86);
  const eye=H(fx*1.55,1+fy);ring(eye,1.05,1.5,ink);
  if(Math.abs(cos(a))<.69)ring(H(fx*1.55-4.6*side,1+fy),.96,1.5,ink);
  stroke(H(fx*1.35,4+fy),H(fx*1.35+1.6,4+fy),.75,'#925d55');
 }
 path([H(-9,2),H(-9,-6),[...H(0,-15),...H(10,-3)],H(fx+2,-4+fy),H(fx-4,fy-1),H(-5,-2)],hair,ink,.7);
 if(id==='shade'){
  path([H(-11,7),H(-11,-5),H(-3,-13),H(7,-10),H(12,0),H(fx,-5+fy),H(-6,0),H(-7,7)],main,ink,1.1);
  path([H(-8,5),H(-6,0),H(fx,-5+fy),H(11,0)],null,gold,1,true);
  ring(C(-4,1),2.1,2.3,gold);ring(C(-3,.4),1.8,1.8,shadow);
 }else if(id==='bloom'){
  for(let j=-2;j<=2;j++){
    const o=H(j*4,-9+Math.abs(j)*2+fy);ring(o,3,3,j%2?trim:'#5788cd',ink,.63);ring(o,1,1,gold);
  }
 }else if(id==='gale'){
  ring(H(0,-4+fy),18,4.6,shadow,ink,1.2);
  path([H(-10,-5+fy),H(-6,-15),H(-14,-18),H(1,-17),H(10,-5+fy)],main,ink,1.2);
  stroke(H(-9,-7+fy),H(8,-7+fy),2.2,trim);
  stroke(H(-14,-18),H(-15,-11),1,gold);ring(H(-15,-10),1.5,2.5,accent);
 }else {stroke(H(-8,-4+fy),H(8,-5+fy),2.4,trim);}
 }
 const behind=sin(a)<-.4||id==='shade'&&p.use?.slot==='utility'&&cos(a)<-.4;
 if(!behind)drawHead();
 arm(fore);
 // 武器只跟随固定的执具手。深度改变时更换绘制顺序，不翻转整张图。
 const hand=hands[1],aim=towards(a,1,.86),perp=normal(a,1,1);
 const off=(o,u,v)=>add(o,add(scale(aim,u),scale(perp,v)));
 if(id==='shade'){
  const angle=a-tilt*.55,X=towards(angle,1),Y=normal(angle,1,1);
  const Q=(x,y)=>add(hand,add(scale(X,x),scale(Y,y)));
  const hi=Q(-7,-20),lo=Q(-7,20);
  path([hi,[...Q(7,0),...lo]],null,ink,3.9,true);
  path([hi,[...Q(7,0),...lo]],null,gold,2.1,true);
  const live=p.use&&p.use.slot!=='utility',nock=live&&p.use.delta<0?hands[0]:Q(-7,0);
  path([hi,nock,lo],null,'#f6e3fe',.85,true);
  if(live&&p.use.delta<=0){stroke(nock,Q(16,0),1.3,accent);path([Q(10,-2.2),Q(16,0),Q(10,2.2)],cream);}
 }else if(id==='bloom'){
  const staff=add(scale(aim,sin(tilt)),[0,-cos(tilt)*(1-fall)]);
  const tip=add(hand,scale(staff,23));
  contour(add(hand,scale(staff,-17)),tip,2.8,'#c68d48');
  for(let j=0;j<6;j++)ring(add(tip,towards(j*PI/3,4)),2.9,2.8,j%2?accent:'#6393d7',shadow,.65);
  ring(tip,3,3,gold,ink,.63);
 }else if(id==='gale'){
  const bell=add(hand,[2*sin(tilt),5]);
  stroke(hand,bell,1.5,gold);
  path([draw(bell,-2,-2),draw(bell,2,-2),draw(bell,4.5,4),draw(bell,-4.5,4)],gold,ink,1);
  stroke(draw(bell,0,4),draw(bell,sin(tilt)*6,12+sin(t*6)),2.1,accent);
 }else {
  const axis=add(scale(aim,cos(tilt)),[0,-sin(tilt)]);
  const v=len(axis)<.45?add(axis,scale(perp,.48)):axis;
  const tip=add(hand,scale(v,34)),hilt=add(hand,scale(v,-7)),blade=add(hand,scale(v,5));
  const n=normal(Math.atan2(v[1],v[0]),1,1);
  stroke(hilt,blade,4,ink);stroke(add(blade,scale(n,-5)),add(blade,scale(n,5)),2.7,gold);
  path([add(blade,scale(n,-1.9)),add(tip,scale(n,-3.8)),[...add(tip,scale(n,1.4)),...add(blade,scale(n,2.1))]],'#e4ebed',ink,1);
  stroke(blade,tip,.75,'#899ba8');
 }
 ring(hand,2.4,2.5,skin,ink,.7);
 if(behind)drawHead();
 if(p.hit>.15){ring(chest,3.5,3.5,'#ed705a',cream);}
 c.restore();
}
function marks(c,p){
 const {stroke,ring,txt}=tools(c);
 for(const chain of [...p.legs,...p.arms,[p.pelvis,p.chest,p.head]]){
  stroke(chain[0],chain[1],.66,'#8cf8e2');stroke(chain[1],chain[2],.66,'#8cf8e2');
  for(const a of chain)ring(a,1.55,1.55,ink,'#b4ffdf',.8);
 }
 p.feet.forEach((v,i)=>{
  const label=i?'右':'左',bearing=p.support===label||p.support==='双';
  ring(v,4,2.5,bearing?'#ffd67d88':null,bearing?gold:'#a5e4fd',.8);
  txt(label,v[0]+(i?7:-7),v[1]+10,bearing?gold:'#a5e4fd',6,'center');
 });
 stroke([0,3],[0,-3],.8,'#fff');stroke([-3,0],[3,0],.8,'#fff');
}
globalThis.StageDraw={palettes,body,marks,legacy,asset,load,frameAt,tools};
})();
