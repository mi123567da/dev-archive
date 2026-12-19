// 世界坐标均为右下正，方向用屏幕弧度。输出为以人物碰撞中心为原点的局部关节。
// 预览用前视关键姿势，前摇不反写游戏。每次使用的时刻和朝向来自取样.mjs。
(()=>{
'use strict';
const cos=Math.cos,sin=Math.sin,PI=Math.PI;
const clamp=x=>Math.min(1,Math.max(0,x));
const smooth=x=>(x=clamp(x),x*x*(3-2*x));
const mix=(a,b,t)=>a.map((n,i)=>n+(b[i]-n)*t);
const add=(a,b)=>[a[0]+b[0],a[1]+b[1]],sub=(a,b)=>[a[0]-b[0],a[1]-b[1]];
const len=v=>Math.hypot(...v), scale=(a,s)=>a.map(x=>x*s);
const r2=n=>Math.round(n*1000)/1000;
const towards=(angle,x,k=1)=>[x*cos(angle),x*sin(angle)*k];
const normal=(angle,x,k=.64)=>[-x*sin(angle),x*cos(angle)*k];
function ik(a,b,l1,l2,side){
 const v=sub(b,a),d=Math.max(.001,len(v)),e=scale(v,1/d);
 const u=Math.min(l1,(l1*l1-l2*l2+d*d)/(2*d)),h=Math.sqrt(Math.max(0,l1*l1-u*u));
 return add(a,[e[0]*u-e[1]*h*side,e[1]*u+e[0]*h*side]);
}
// 根据真实位移分步，逐个支撑段提前求落足点。转弯和被推挤时，上一承重脚的世界位置保持不动。
function gait(id,mode,frames){
 const walking=['walk','brake','turn'].includes(mode)||id==='gale'&&['primary','secondary','utility'].includes(mode);
 const end=mode==='brake'?29:frames.length-1;
 const foot=(i,k)=>add(frames[i].xy,add(normal(frames[i].dir,k*5.6),towards(frames[i].dir,k*3,.72)));
 const settled=i=>({feet:[-1,1].map(k=>sub(foot(i,k),frames[i].xy)),support:'双',lift:[0,0],swing:0,step:-1});
 if(!walking)return frames.map((_,i)=>settled(i));
 const starts=[0],stride=({shade:24,bloom:20,gale:21,blade:25})[id];
 const travel=[0];
 for(let i=1;i<=end;i++)travel.push(travel[i-1]+len(sub(frames[i].xy,frames[i-1].xy)));
 const steps=Math.max(1,Math.round(travel[end]/stride));
 for(let j=1;j<steps;j++)starts.push(travel.findIndex(v=>v>=j*travel[end]/steps));
 starts.push(end);
 const anchor=starts.slice(0,-1).map((s,j)=>foot(Math.round((s+starts[j+1])/2),j%2?1:-1));
 const out=[];
 for(let j=0;j<anchor.length;j++){
   const s=starts[j],t=starts[j+1],lead=j%2,sign=lead?-1:1;
   const a=anchor[j-1]||foot(0,sign), b=anchor[j+1]||foot(end,sign);
   for(let i=s;i<t;i++){
     const u=(i-s)/(t-s),rise=Math.sin(u*PI),lift=[0,0],feet=[];
     feet[lead]=sub(anchor[j],frames[i].xy);
     feet[1-lead]=sub(mix(a,b,smooth(u)),frames[i].xy);
     lift[1-lead]=rise*(id==='bloom'?5:7);
     out[i]={feet,support:lead?'右':'左',lift,swing:sign*Math.cos(u*PI),step:j};
   }
 }
 // 松键后保持末次落足脚，另一脚以短弧收回。禁止同帧移动双脚。
 const tail=anchor.length-1,planted=tail%2;
 for(let i=end;i<frames.length;i++){
   const p=settled(i),u=clamp((i-end)/10);
   p.feet[planted]=mix(sub(anchor[tail],frames[i].xy),p.feet[planted],smooth(u));
   if(u<1){p.support=planted?'左':'右';p.lift[planted]=3*Math.sin(u*PI);p.step=tail+1;}
   out[i]=p;
 }
 return out;
}
// 每行依次为重心前送、屈膝、后手前伸与抬高、执具手前伸与抬高、武器仰角、双臂张开量。
// 三个关键姿势分别为蓄势、生效和随动，角度只处理武器，不旋转整个人物。
const K={
 shade:{
   rest:[0,0,-3,-17,9,-14,6,3],
   attack:[[-3,3,-8,0,16,0,8,1],[2,2,-4,0,22,0,0,0],[3,2,-11,-4,18,-3,-12,2]],
   primary:[[-8,10,-7,-11,3,-14,-36,3],[8,9,-6,1,20,1,0,0],[6,6,-10,-5,17,-1,-12,1]],
   secondary:[[-4,4,-12,2,18,1,12,0],[3,3,-7,1,23,1,0,0],[5,2,-15,-3,18,0,-6,1]],
   utility:[[-2,5,7,-4,5,-8,-50,-4],[0,6,8,12,10,8,58,10],[-2,3,6,2,10,0,24,11]]
 },
 bloom:{
   rest:[0,0,-4,-16,8,-12,9,4],
   attack:[[-4,2,3,-7,-2,3,-27,-3],[4,3,13,-1,15,2,36,4],[2,1,9,-3,11,0,26,7]],
   primary:[[-3,5,1,-3,-5,9,-23,-1],[3,6,16,1,9,-12,12,8],[1,2,12,8,12,-10,16,10]],
   secondary:[[-6,6,-11,5,1,-9,-30,4],[6,3,22,2,13,2,48,1],[8,5,17,-6,17,-6,60,4]],
   utility:[[-3,3,8,-5,6,-5,-19,-5],[0,1,10,13,10,14,8,7],[0,3,8,4,9,6,5,13]]
 },
 gale:{
   rest:[0,0,-3,-15,10,-8,0,6],
   attack:[[-4,3,1,-4,1,3,-12,0],[5,2,20,0,13,9,8,3],[2,3,12,-5,12,4,-16,6]],
   primary:[[4,4,17,0,15,3,14,8],[-5,5,1,-4,4,4,-40,-3],[-3,4,-10,-8,-3,5,-24,2]],
   secondary:[[-2,6,4,-12,3,-8,-30,-3],[5,3,18,2,15,4,24,6],[3,2,12,5,12,-3,38,11]],
   utility:[[-4,5,-9,-12,-4,-3,-45,6],[1,0,10,-5,6,19,16,3],[2,2,14,-10,16,11,33,7]]
 },
 blade:{
   rest:[0,0,-7,-16,10,-15,38,4],
   attack:[[-5,5,2,1,-4,12,116,3],[6,6,8,-7,20,1,0,1],[7,8,-5,-8,14,-13,-49,6]],
   up:[[-6,8,-5,-5,4,-17,-72,7],[5,5,4,-10,19,0,8,1],[4,1,1,-7,9,13,71,6]],
   pierce:[[-7,7,2,-5,0,-6,2,-3],[9,7,13,-3,22,-2,0,0],[6,8,9,-4,19,-3,-5,1]],
   primary:[[-7,9,-5,0,-10,10,147,3],[7,4,9,-5,20,3,2,0],[7,8,-6,-8,8,-12,-81,-7]],
   secondary:[[-8,12,0,-7,0,-10,-10,-1],[10,10,-12,-7,22,0,0,1],[6,6,-14,0,12,-9,-38,6]],
   utility:[[-2,6,3,-9,3,-13,27,-3],[-5,9,14,0,9,-4,76,-2],[0,7,8,2,14,1,54,1]]
 }
};
function curve(id,use,f,base){
 const [start,slot,,count]=use, delta=f-start, chain=(count-1)%3;
 const key=id==='blade'&&slot==='attack'?['attack','up','pierce'][chain]:slot;
 const [prep,instant,follow]=K[id][key], auto=slot==='attack';
 const wind=auto?8:id==='blade'?12:10, last=auto?(id==='blade'?18:24):39, apex=auto?5:8;
 if(delta<-wind||delta>=last)return null;
 let value,stage;
 if(delta< -3){stage='预备示意';value=mix(base,prep,smooth((delta+wind)/(wind-3)));}
 else if(delta<0){stage='起势示意';value=mix(prep,instant,smooth((delta+3)/3));}
 else if(delta<apex){stage=delta===0?'生效':'随动';value=mix(instant,follow,smooth(delta/apex));}
 else {stage='收势';value=mix(follow,base,smooth((delta-apex)/(last-apex)));}
 return {value,stage,delta,key,slot,angle:use[2],count};
}
function pose(id,mode,take,f,g,forcedFall=null){
 const frame=take.frames[f],t=f/60,p=g[f],w=p.step>=0,brake=mode==='brake'&&f>=30?1-smooth((f-30)/14):0;
 const base=K[id].rest.slice();base[0]+=w?2:0;base[1]+=w?Math.max(...p.lift)*.28:0;
 base[2]+=5*p.swing;base[4]-=4*p.swing;base[3]+=sin(t*4);base[5]-=sin(t*4);
 let use=null;
 for(const strike of take.uses){
  const q=curve(id,strike,f,base);
  if(!q)continue;
  if(use&&q.delta<0&&mode==='switch')continue;
  if(use&&q.delta<0)q.value=mix(use.value,q.value,smooth((q.delta+8)/5));
  use=q;
 }
 const value=use?.value||base;
 const [front,bend,ax,az,bx,bz,tilt,spread]=value;
 const hit=mode==='hurt'&&f>=12?smooth((f-12)/3)*(1-smooth((f-15)/19)):0;
 const fall=forcedFall??(mode==='down'?smooth((f-12)/24):0);
 const body=frame.dir,ang=use?.angle??body;
 const dir=(a,b)=>towards(ang,a,b??.72);
 const perp=n=>normal(ang,n);
 const orient=(x,z,l)=>add(add(dir(x),perp(l)),[0,-z]);
 const side=cos(ang)>=0?1:-1;
 const hips=[-1,1].map(k=>add(normal(body,4*k),towards(body,1.5*k,.72)));
 const pelvis=add(towards(body,front*.42+brake*3-2*hit,.7),[0,-30+bend+hit*7+fall*24]);
 const ground=p.feet.map((a,i)=>add(a,[0,-p.lift[i]]));
 const feet=ground.map((v,i)=>mix(v,orient(16+i*6,0,i?5:-5),fall));
 // 透视方向上跨步时，髋的投影必须仍在双脚的可达范围内。
 for(let i=0;i<2;i++){
   const span=feet[i][0]-hips[i][0]-pelvis[0];
   const reach=Math.sqrt(Math.max(0,37.98**2-span**2));
   pelvis[1]=Math.max(pelvis[1],feet[i][1]-hips[i][1]-reach);
 }
 const chest=add(pelvis,orient(front*.65+3*brake-hit*9-19*fall,(23+.8*sin(4*t))*(1-fall),0));
 const head=add(chest,orient(1.4-hit*4-8*fall,(14+.55*sin(4*t))*(1-fall)+fall*2,0));
 const legs=hips.map((h,i)=>{
  const root=add(pelvis,h),end=feet[i];
  return [root,ik(root,end,19,19,-cos(body)*.82+(i?.12:-.12)),end];
 });
 const rootArms=[-1,1].map(k=>add(chest,orient(k*2,0,k*7)));
 const hands=[[ax,az],[bx,bz]].map(([x,z],i)=>{
    const k=i?1:-1;
    let dest=add(chest,orient(x-hit*6,z+hit*10,k*(5+spread)));
    // 风伴唤灵时，把提铃手带到帽檐外侧。影猎的拉弦手停在颌下，向北射击时弓偏到肩线外侧。
    if(use&&id==='gale'&&i===1&&use.slot==='utility'){
      const raise=smooth((use.delta+6)/6)*(1-smooth(use.delta/17));
      dest=mix(dest,add(head,[side*17,-3]),raise);
    }
    if(use&&id==='shade'&&use.slot!=='utility'){
      if(!i)dest[1]=Math.max(dest[1],head[1]+13);
      else if(sin(ang)<-.65){
        const away=smooth((-sin(ang)-.65)/.35)*smooth((use.delta+8)/6)*(1-smooth((use.delta-6)/15));
        dest=mix(dest,add(head,[side*11,-10]),away);
      }
    }
    dest=mix(dest,orient(-9+i*7,1,14*k),fall);
    const arm=sub(dest,rootArms[i]);
    if(len(arm)>25.9)dest=add(rootArms[i],scale(arm,25.9/len(arm)));
    return dest;
 });
 const arms=rootArms.map((a,i)=>[a,ik(a,hands[i],13,13,(i?1:-1)*cos(ang)),hands[i]]);
 const support=fall>.02?'倒地':p.support;
 const cloth=w&&mode!=='brake'||mode==='brake'&&f<30?1:brake;
 const hem=cloth*(11+2*cos(t*14))+ (use?4*sin(Math.max(0,use.delta)*.18)*Math.max(0,1-use.delta/25):0);
 const stage=use?.stage||(mode==='hurt'&&f>=12?(hit>.05?'受击':'复位'):mode==='down'&&f>=12?(fall<1?'失衡':'倒地'):brake?'制动':w?'换步':mode==='rescue'?'锁定同伴':'待机');
 return {id,f,t,stage,ang,body,side,pelvis,chest,head,arms,legs,hands,feet,support,step:p.step,fall,hit,hem,
  use,tilt:tilt*PI/180,weight:front,root:frame.xy};
}
function hint(a){
 if(a.state!=='playing')return '';
 if(a.live)return '风灵在场 '+a.live+' / '+a.total+(a.live<a.total?' · E 可唤醒':'');
 if(a.total)return '风灵休养 '+Math.ceil(a.revive)+' 秒 · E 可唤醒';
 return a.cd>0?'唤灵冷却中':'按 R 唤灵';
}
globalThis.StageMotion={gait,pose,hint,add,sub,scale,normal,towards,mix,len,r2,clamp,smooth};
})();
