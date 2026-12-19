/* P12, 08 player.gd / lotus_motor.gd 参数及行走逻辑的受限移植。授权见资料/LICENSE.txt。 */
'use strict';
function makeGame(db) {
 const {config:c,rooms,edges,quests}=db, dt=1/c.stepHz, cam=c.camera;
 const clamp=(x,a,b)=>Math.max(a,Math.min(x,b));
 function height(line,x,pad=0) {
   if(x<line[0][0]-pad||x>line.at(-1)[0]+pad)return null;
   x=clamp(x,line[0][0],line.at(-1)[0]);
   for(let i=1;i<line.length;i++){
     const [x0,y0]=line[i-1],[x1,y1]=line[i];
     if(x<=x1)return y0+(x-x0)*(y1-y0)/(x1-x0);
   }
 }
 const names={1:'后羿弓',15:'开山斧',16:'母亲残魂',17:'救出母亲'};
 let s;
 function locate(room,point,face=1){
   const [x,y,f]=point;
   Object.assign(s,{room,x,y,f,vx:0,vy:0,face,air:1,grace:0,buf:0,ignore:-1,hit:null,ride:null,
     stable:0,checkpoint:[x,y,f],groundY:y,wait:0,look:0,airTime:0,hold:false});
   s.seen.add(room);
   camera(true);
 }
 function reset(){
   s={tick:0,progress:0,seals:0,seeds:new Set(),seen:new Set(),rescues:0,visits:0,cd:0,
     event:'',toast:'',toastTime:0,moving:0,drop:0,hitTime:0};
   locate(c.spawn[0],c.spawn.slice(1));
   refresh();return s;
 }
 function toast(t,sec=1.35){s.toast=t;s.toastTime=sec}
 function port(){return rooms[s.room].ports.find(p=>p.at[2]===s.f&&Math.abs(s.x-p.at[0])<=c.gateRadius)}
 function quest(){let q=quests[s.progress];return q&&q.room===s.room?q:null}
 function near(q){return q&&q.at[2]===s.f&&Math.abs(q.at[0]-s.x)<=c.gateRadius}
 function locked(p){return s.progress<edges[p.edge].need}
 function sealed(p){let b=edges[p.edge].seal;return !!(b&&!(b&s.seals))}
 function nextPort(start,target){
   if(start===target)return null;
   let visited=new Set([start]),list=[[start,null]];
   for(const [key,first] of list){
     for(const p of rooms[key].ports){
       if(visited.has(p.to)||locked(p))continue;
       if(p.to===target)return first||p;
       visited.add(p.to);list.push([p.to,first||p]);
     }
   }
   return null;
 }
 function refresh(){
   const target=quests[s.progress]?.room||'S';
   s.goal=quest()||nextPort(s.room,target);
 }
 function lower(x=s.x,y=s.y,at=s.f){
   if(at<0)return null;
   const r=rooms[s.room],pad=r.cave?c.cave.pad:c.surface.pad;
   // 先命中下一张物理站面，再审核承重余量。边沿遮挡时不能透过它预报更低一层。
   let best=null;
   for(let i=0;i<r.lines.length;i++){
     if(i===at)continue;
     const v=height(r.lines[i],x,pad);
     if(v!==null&&v>y&&(!best||v<best[1]))best=[x,v,i];
   }
   if(!best||best[1]-y<80||best[1]-y>cam.height-cam.dropMargin-110)return null;
   const l=r.lines[best[2]];
   return Math.min(x-l[0][0],l.at(-1)[0]-x)>=c.safeEdge?best:null;
 }
 function camera(snap=false){
   const decay=k=>snap?1:1-Math.exp(-k*dt);
   const ride=s.ride;
   let range=ride?ride.spec[0]+300:c.worldWidth, half=cam.height/2;
   let desired=clamp(s.vx*cam.look,-cam.maxPan,cam.maxPan);
   s.look+=(desired-s.look)*decay(cam.lookResponse);
   let cx=range<cam.width?range/2:clamp(s.x+s.look,cam.width/2,range-cam.width/2);
   let cy=ride?s.y-62:(s.f>=0?s.y:clamp(s.groundY,s.y-130,s.y+120))-cam.offset;
   if(!ride&&s.f>=0){
     const [top,bottom]=rooms[s.room].framing;
     cy=clamp(cy,bottom-half,top+half);
   }
   let below=lower();
   if(below)cy=Math.max(cy,below[1]-half+cam.dropMargin+14);
   let t=decay(cam.smoothing);
   s.cx=snap?cx:s.cx+(cx-s.cx)*t;
   s.cy=snap?cy:s.cy+(cy-s.cy)*t;
   // 连续运动时把脚面和完整下穿目标都夹在净画幅内，HUD 另占空间。
   let bottom=s.y+cam.gutter;
   if(below)bottom=Math.max(bottom,below[1]+cam.dropMargin);
   s.cy=clamp(s.cy,bottom-half,s.y+half-110);
   s.cx=clamp(s.cx,s.x-cam.width/2+cam.gutter,s.x+cam.width/2-cam.gutter);
 }
 function arrive(p){
   let to=p.to,back=rooms[to].ports.find(q=>q.edge===p.edge);
   locate(to,back.at,back.at[0]>640?-1:1);s.wait=.18;s.hold=true;
   s.visits++;s.event='gate';s.toastTime=0;
   if(edges[p.edge].id==='B25')s.cd=.8;
   refresh();
 }
 function rescue(why){
   const dest=s.checkpoint, face=s.face,room=s.room;
   locate(room,dest,face);s.wait=.16;s.hold=true;s.rescues++;
   s.event='recover';toast(why+' · 已回到稳固脚点');
 }
 function rideAt(t,spec){
   const [w,a,b,d]=spec;
   return [150+w*t,a+(b-a)*t+4*d*t*(1-t)];
 }
 function startRide(p,spec){
   let reverse=s.room===edges[p.edge].b;
   s.ride={p,spec,reverse,time:0,off:false};
   [s.x,s.y]=rideAt(reverse?1:0,spec);
   s.vx=s.vy=0;s.f=-1;s.look=0;s.face=reverse?-1:1;s.toastTime=0;
   s.event='ride';camera(true);
 }
 function rideStep(k){
   const v=s.ride;
   if(k.jump&&!v.off){
     v.off=true;s.vx*=.14;s.vy=0;s.event='release';
   }
   if(v.off){
     s.x+=s.vx*dt;s.vy+=c.surface.g*dt;s.y+=s.vy*dt;
     if(s.y>Math.max(v.spec[1],v.spec[2])+190)rescue('中途松手');
   }else{
     v.time+=dt;
     let t=Math.min(1,v.time/v.spec[4]);
     if(t>=1){arrive(v.p);return}
     let f=t*t*(3-2*t), [x,y]=rideAt(v.reverse?1-f:f,v.spec);
     s.vx=(x-s.x)/dt;s.vy=(y-s.y)/dt;s.x=x;s.y=y;
   }
   camera();
 }
 function action(k){
   const q=quest(), p=port();
   if(s.f<0){toast('先落地再行动',.75);return}
   if(near(q)){
     if((q.key==='K')!==!!k.axe){toast('按 '+q.key+' · '+q.title);return}
     if(s.progress===16&&Math.abs(s.vx)>5){toast('松开方向键，站稳再重击');return}
     s.progress++;s.event='quest';s.hitTime=k.axe?.36:.16;
     toast(s.progress===17?'山门已开 · 带母亲回家':q.title+'  ✓',.85);
     refresh();return;
   }
   if(!p){toast('走近灯座或任务光柱',.8);return}
   const e=edges[p.edge];
   if(locked(p)){toast('尚需'+names[e.need]);return}
   if(sealed(p)){
     if(!k.axe){toast('面朝朱纹，按 K 破印');return}
     if(p.out[0]&&s.face!==p.out[0]){toast('请转身朝向朱纹');return}
     s.hit={p,t:.20};s.hitTime=.44;s.event='swing';return;
   }
   if(k.axe){toast('按 E 前往'+rooms[p.to].name,.9);return}
   if(e.id==='B25'&&s.cd>0){toast('幽门尚在冷却',.45);return}
   if(c.rides[e.id]){startRide(p,c.rides[e.id]);return}
   arrive(p);
 }
 function swing(){
   let h=s.hit;if(!h)return;
   h.t-=dt;
   if(h.t>1e-8)return;
   const p=h.p;s.hit=null;
   if(s.f===p.at[2]&&Math.hypot(s.x-p.at[0],s.y-p.at[1]+46)<=166){
     s.seals|=edges[p.edge].seal;s.event='break';toast('朱纹已破 · E 通过',.9);refresh();
   }else toast('挥空了，回到朱纹旁再试');
 }

 function move(k){
   const R=rooms[s.room],m=R.cave?c.cave:c.surface, prev=s.f;
   let axis=clamp(k.axis||0,-1,1);
   if(axis)s.face=Math.sign(axis);
   s.grace=prev>=0?m.grace:Math.max(0,s.grace-dt);
   s.buf=k.jump?m.buffer:Math.max(0,s.buf-dt);
   if(R.cave){
     const a=dt*(prev>=0||axis?m.accel:m.brake);
     s.vx+=clamp(axis*m.speed-s.vx,-a,a);
   }else s.vx=axis*m.speed;
   s.vy=Math.min(m.maxFall||1500,s.vy+m.g*dt);
   if(s.buf>0){
     if(k.down&&prev>=0){
       const down=lower();
       if(down){
         s.ignore=prev;s.f=-1;s.vy=146;s.air=0;s.grace=0;s.event='drop';s.drop++;
       }else toast('脚下没有可下穿的安全台面',.85);
       s.buf=0;
     }else if(prev>=0||s.grace>0||s.air>0){
       if(prev<0&&s.grace<=0)s.air--;
       const spring=prev>=0&&R.springs.some(([x,y])=>Math.abs(x-s.x)<53&&Math.abs(y-s.y)<7);
       s.ignore=-1;s.f=-1;s.grace=0;s.buf=0;
       s.vy=-(spring?m.spring:m.jump);s.event=spring?'spring':'jump';
     }
   }
   if(R.cave&&s.progress>=16&&k.float&&s.vy>115)s.vy=115;
   // 组合键触发后垂直下穿一次，移动键在落地后重新生效。
   if(s.ignore>=0)s.vx=0;
   let x=clamp(s.x+s.vx*dt,34,c.worldWidth-34),y=s.y+s.vy*dt;
   if(x===34||x===c.worldWidth-34)s.vx=0;
   // 只对同一折线连续投影，遇到断层立刻离地。空中以相对脚面位移检测最早接触。
   let floor=-1;
   if(s.f>=0){
     let v=height(R.lines[s.f],x,m.pad);
     if(v!==null&&Math.abs(v-s.y)<=(m.snap||12)){
       y=v;floor=s.f;
     }
   }
   if(floor<0&&s.vy>=0){
     let best=Infinity;
     for(let i=0;i<R.lines.length;i++){
       if(i===s.ignore||i===prev)continue;
       let l=R.lines[i],newY=height(l,x,m.pad);
       if(newY===null)continue;
       let oldY=height(l,s.x,m.pad)??newY;
       let d0=oldY-s.y,d1=newY-y;
       if(d0<-.01||d1>.00001)continue;
       let t=d0/Math.max(.0001,d0-d1);
       if(t<best){best=t;floor=i}
     }
     if(floor>=0)y=height(R.lines[floor],x,m.pad);
   }
   if(floor>=0){
     if(prev<0)s.event='land';
     s.vy=0;s.air=1;s.ignore=-1;s.groundY=y;s.airTime=0;
     const l=R.lines[floor],ok=Math.min(x-l[0][0],l.at(-1)[0]-x)>=c.safeEdge+12;
     s.stable=ok&&prev===floor?s.stable+1:0;
     if(s.stable>=c.safeTicks)s.checkpoint=[x,y,floor];
   }else{
     s.airTime+=dt;s.stable=0;
   }
   s.x=x;s.y=y;s.f=floor;
   if(s.y>R.rescueY){rescue('坠落');return}
   if(s.f>=0&&Math.abs(s.vx)>5)s.moving+=Math.abs(s.vx)*dt;
   for(const item of R.seeds){
     if(!s.seeds.has(item.id)&&Math.hypot(x-item.at[0],y-item.at[1])<=42){
       s.seeds.add(item.id);toast('拾得莲子  '+s.seeds.size+' / 17',.84);
     }
   }
 }
 function step(k={}){
   s.tick++;s.event='';
   for(let key of ['cd','toastTime','wait','hitTime'])s[key]=Math.max(0,s[key]-dt);
   if(k.recover){rescue('回到落脚处');return}
   if(s.ride){rideStep(k);return}
   if(s.hold&&!k.axis&&!k.use&&!k.axe&&!k.jump&&!k.down)s.hold=false;
   if(s.wait>0||s.hold){camera();return}
   if((k.use||k.axe)&&!s.hit){
     const oldProgress=s.progress;
     action(k);
     if(s.ride||s.event==='gate'||s.progress!==oldProgress)return;
   }
   move(k);swing();camera();
 }
 function tip(){
   if(s.ride)return s.ride.off?'松索坠落 · 返回上一安全落点':edges[s.ride.p.edge].name+'　·　空格松手　/　Q 退回';
   if(s.hold)return '松开按键，再开始移动';
   if(s.toastTime>0)return s.toast;
   if(near(quest()))return quest().key+'　'+quest().title;
   const p=port();
   if(p){
     let e=edges[p.edge],title=rooms[p.to].name;
     if(locked(p))return title+'　·　需'+names[e.need];
     if(sealed(p))return p.out[0]&&p.out[0]!==s.face?'转身面对朱纹　·　K 破印':'K　破除朱纹　·　'+title;
     return 'E　'+(e.name==='古道'?'前往':e.name+' · ')+title;
   }
   if(rooms[s.room].springs.some(a=>near({at:a})))return '空格　借泉跃上高台';
   if(lower())return '↓ + 空格　下穿至亮起的站台';
   if(s.room==='S'&&s.progress===17)return '母子归家　·　仍可探索余下的古道';
   if(s.room==='brook'||s.room==='lotus'||s.room==='bridge')return '接近断崖时起跳　·　空中再按一次可二段跳';
   if(['M','sun','soul','falls'].includes(s.room))return '在最高点再按一次空格，跃上第二层';
   return '靠近灯座按 E 通行　·　M 查看行程';
 }
 reset();
 return {get s(){return s},db,step,reset,port,quest,near,height,lower,locked,sealed,rideAt,tip,nextPort,names};
}
if(typeof module!=='undefined'&&module.exports)module.exports=makeGame;
