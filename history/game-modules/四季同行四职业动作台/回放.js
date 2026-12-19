(()=>{
'use strict';
const {heroes,dirs,px,py}=REPLAY,{gait,pose,hint,add,sub,mix,len,towards,normal,r2,smooth}=StageMotion;
const {palettes,body,marks,legacy,asset,load,frameAt,tools}=StageDraw;
const $=id=>document.getElementById(id),str=(id,s)=>$(id).textContent=s;
const c=$('screen').getContext('2d'),old=$('old').getContext('2d');
const {ring,stroke,txt,path}=tools(c),gold='#f8ca82',aqua='#94edd1',ink='#192824';
const choice={shade:'secondary',bloom:'corridor',gale:'utility',blade:'chain'};
const info={
 idle:'观察呼吸、披风与手臂，脚底固定。',walk:'承重脚锁定在落足点，另一脚以前后两次着地点为端点摆动。',
 turn:'第 20–36 帧按弧线掉头。选择框给出起始方向。',brake:'第 30 帧松键。验证世界坐标停止后支撑脚与衣摆的收回。',
 hurt:'测试弹造成真实扣血。受击姿势仅在表现层反应。',down:'测试弹令生命归零。旧版显示月牙，样板把膝、髋和躯干分开落下。',
 rescue:'锁定倒地队友后自动攻击。接触按救援命中结算，达到 200 后进度清零并获得 3 秒保护。',
 attack:'冻结靶位，保留实装普攻。发射与伤害可能不在同一帧。',chain:'三次自然普攻分成下劈、上挑、突刺。蓄势仅为预览，游戏未加蓄力门槛。',
 switch:'第 12 帧 Q，第 21 帧 R 接手收势。原技能已经生效，冷却保留。',split:'影步沿移动方向走 230，落点朝侧方追射。金色为位移，青色为出手方向。',
 corridor:'实测影步穿过花庭。合招底光先画，人物后画。关闭特效检查花医姿势。'
};
const act={shade:['影步按移动输入结算 230，追射角取 castAngle。','三箭同帧发射，间隔 0.16 弧度。','箭幕护身即时获得 36 点护盾。'],
 bloom:['花庭在脚下展开，保留身体挥杖。','手臂先后引再向目标送出花种。','花瓣护盾在自身应用 30 点护盾。'],
 gale:['移动中铃向内收，召回风灵。','先唤灵，再移动举铃强化，检查右手与支撑脚。','移动中高举铃，风灵出现后取消召唤提示。'],
 blade:['挥刀环斩。旧帧与普攻同源，样板单独设计收刀。','指向 265 单位外的空地，按实测端点落地。','架刀护身，立即获得 42 点护盾。']};
const slots=['primary','secondary','utility'],keys=['Q','E','R'];
let id,mode,d,f,hero,clip,take,plan,playing=false,ready=false,cam,siblings;
let prev=0,fraction=0;
function btn(parent,label,action,cls=''){
 const b=document.createElement('button');b.type='button';b.textContent=label;b.className=cls;b.onclick=action;$(parent).appendChild(b);return b;
}
function drawOld(r){
 old.setTransform(2,0,0,2,0,0);old.clearRect(0,0,92,108);old.save();old.translate(46,94);
 const art=legacy(id,mode,take,f);
 if(art.dead){old.fillStyle=gold;old.font='32px Georgia';old.fillText('☾',-12,-24);}
 else {
   const im=asset(art.src),x=r.old&&Math.abs(Math.cos(r.old[2]))>.05?Math.cos(r.old[2]):Math.cos(r.dir);
   old.scale(x<-.0006?-1:1,1);
   if(art.anchor){
    const s=82/art.height;old.drawImage(im,-art.anchor.x*s,-art.anchor.y*s,im.width*s,im.height*s);
   }else old.drawImage(im,-41*im.width/im.height,-82,82*im.width/im.height,82);
 }
 old.restore();str('oldkey',art.key);str('oldinfo',art.anchor?'帧 '+art.i+' · '+art.anchor.x+', '+art.anchor.y:'原版对照');
}
function fxFrame(key,at,xy,size){
 const art=frameAt(key,at);
 if(!art)return;
 const im=asset(art.src);c.save();c.translate(...xy);c.globalAlpha=.8;
 c.drawImage(im,-size*art.anchor.x/im.width,-size*art.anchor.y/im.height,size,size);c.restore();
}
function actorAt(p,pos,pins=false){
 c.save();c.translate(...pos);
 ring([0,2],19,5,'#0c191966');body(c,p);if(pins)marks(c,p);c.restore();
}
function render(){
 if(!ready)return;
 const r=take.frames[f],p=pose(id,mode,take,f,plan),fx=$('fx').checked,pins=$('pin').checked,trace=$('trace').checked;
 const contact=take.hits.filter(h=>h[0]<=f).at(-1),hit=contact&&f-contact[0]<10;
 const accent=palettes[id][3],rad=180/Math.PI;
 c.setTransform(2,0,0,2,0,0);c.clearRect(0,0,760,410);c.lineCap=c.lineJoin='round';
 c.save();c.translate(380,210);c.scale(cam.s,cam.s);c.translate(-cam.x,-cam.y);
 const u=1/cam.s;
 if(trace){
  for(let i=-600;i<=600;i+=25){
   stroke([i,-500],[i,500],u*.6,i%100===0?'#abcdbe29':'#abcdbe12');stroke([-600,i],[600,i],u*.6,i%100===0?'#abcdbe29':'#abcdbe12');
  }
  if(len(sub(take.frames[0].xy,take.frames.at(-1).xy))>1){
   c.setLineDash([4*u,5*u]);path(take.frames.map(e=>e.xy),null,gold,1.8*u,true);c.setLineDash([]);
   for(const [i,pt] of [take.frames[0].xy,take.frames.at(-1).xy].entries()){
    ring(pt,6,3,null,gold,u);txt(i?'终':'起',pt[0]+17,pt[1]+9,gold,13*u);
   }
  }
 }
 if(fx){
  for(const [kind,x,y,radius,x2,y2] of r.zones||[]){
   if(kind==='corridor'){
     stroke([x,y],[x2,y2],23,'#fff8c326');stroke([x,y],[x2,y2],4,'#fffbd968');
     for(const k of [-1,1]){const off=normal(d*Math.PI/4,k*14,1);stroke(add(off,[x,y]),add(off,[x2,y2]),1,'#ebcc70ae');}
   }else {
     ring([x,y],radius,radius,'#84cfe30c','#a1e7ea50',u*1.5);
     ring([x,y],21,9,'#c4ebff21','#cde8ff81',1);
     for(let j=0;j<8;j++){const a=j*Math.PI/4+f/180;ring([x+Math.cos(a)*30,y+Math.sin(a)*13],2.8,1.7,'#b2d8ff');}
   }
  }
  if(r.shield)ring(r.xy,27,13,'#adcdff22','#b6ddeb',1.3);
  if(id==='bloom'&&p.use&&p.use.slot!=='secondary'&&p.use.delta>=0)fxFrame(p.use.slot==='utility'?'bloom_shield_fx':'bloom_garden_fx',p.use.delta*1000/60,r.xy,90);
  if(id==='shade'&&p.use?.slot==='primary'&&p.use.delta>=0)fxFrame('shadow_blink_afterimage',p.use.delta*1000/60,[0,-31],80);
  if(id==='blade'&&p.use&&p.use.delta>=0&&p.use.slot!=='utility'){
    c.save();c.translate(r.xy[0],r.xy[1]-41);c.rotate(p.ang);
    fxFrame('blade_auto_attack_fx',p.use.delta*1000/60,[24,0],90);c.restore();
  }
 }
 if(r.enemy){
  const pt=r.enemy.slice(0,2);
  ring(pt,11,11,ink,'#db9680',1.4);ring(pt,5,5,'#b6715e');
  txt('靶 '+r.enemy[2],pt[0],pt[1]+12+13*u,'#ffb391',12*u,'center');
 }
 if(r.ally){
   const ally=r.ally.slice(0,2),rev=take.hits.find(a=>a[5]),fall=r.ally[2]?1:rev?1-smooth((f-rev[0])/19):0;
   const altFrame=mode==='corridor'?Math.min(siblings.take.frames.length-1,Math.max(0,f-13)):f%96;
   const alt=pose(siblings.id,siblings.key,siblings.take,altFrame,siblings.gait,fall);
   actorAt(alt,ally);
   if(mode==='rescue'){
    const w=57*u,yy=ally[1]+14;
    stroke([ally[0]-w/2,yy],[ally[0]+w/2,yy],4*u,'#101a16');
    stroke([ally[0]-w/2,yy],[ally[0]+w*((r.ally[2]?r.ally[3]/200:1)-.5),yy],3*u,aqua);
    txt(r.ally[2]?r.ally[3]+' / 200':'救起',ally[0],yy+16*u,aqua,13*u,'center');
   }
 }
 if(r.pets)for(const pet of r.pets)if(pet[2]){
   ring(pet,9,6,'#17312d',aqua,.8);
   if(fx)fxFrame('gale_summon_fx',f*1000/60%640,pet,36);else txt('灵',pet[0],pet[1]+3,aqua,9,'center');
 }
 for(const [x,y,kind,angle] of r.shots){
   if(!fx&&!trace)continue;
   if(fx&&kind==='seed')fxFrame('bloom_seed_fx',f*1000/60,[x,y],36);
   else if(fx){stroke(add([x,y],towards(angle,-10)),[x,y],2.5,accent);ring([x,y],2.5,2.5,creamColor);}
   else ring([x,y],3,3,null,accent,1);
 }
 actorAt(p,r.xy,pins);
 if(trace){
   const o=add(r.xy,[0,19]),v=add(o,towards(p.ang,27));
   stroke(o,v,1.2,aqua);path([v,add(v,towards(p.ang+2.65,6)),add(v,towards(p.ang-2.65,6))],aqua);
 }
 if(hit&&(trace||fx)){
  const pt=contact.slice(1,3),q=(f-contact[0])/10;
  ring(pt,7+14*q,5+10*q,'#7ffff326',aqua,1.2);
  if(trace){stroke(r.xy,pt,u,'#a1e7ea88');txt('+'+contact[3],pt[0]+15,pt[1]-14,aqua,14*u);}
 }
 c.restore();
 drawOld(r);
 const deg=v=>Math.round((v*rad+360)%360)%360+'°';
 str('shot',hero.name+' · '+clip.name);str('subtitle',p.stage+'  /  '+(trace?'金色位移 · 青色朝向':'人物动作'));
 str('position','X '+(px+r.xy[0]).toFixed(1)+'   Y '+(py+r.xy[1]).toFixed(1));
 str('contact',hit?'命中 ('+r2(px+contact[1])+', '+r2(py+contact[2])+')':mode==='rescue'?(r.ally[2]?'救援 '+r.ally[3]+' / 200':'队友已起身'):id==='gale'?hint({state:'playing',live:r.pets?.filter(p=>p[2]).length||0,total:r.spirit,cd:0}):r.shield?'护盾 '+r.shield:'');
 str('phase',p.stage);str('foot',p.support+(p.step>=0?' · 第 '+(p.step+1)+' 步':''));
 str('angles',deg(r.dir)+' / '+(p.use?deg(p.ang):'—'));str('left',r.remaining.toFixed(3)+' s');
 str('cancel',r.dead?'倒地拒绝':p.use&&p.use.slot!=='attack'&&[0,1,3,6,9,12,18,24,30,38].includes(p.use.delta)?'异槽可接 *':'见探针表');
 str('time',String(f).padStart(3,'0')+' / '+(take.frames.length-1)+' · '+Math.round(f*1000/60)+' ms');
 $('seek').value=f;
 const current=take.events.filter(e=>e[0]<=f).length-1;
 Array.from($('events').children).forEach((e,i)=>e.classList.toggle('active',i===current));
}
const creamColor='#ffedd8';
function toggle(on){playing=on;prev=performance.now();fraction=0;str('go',on?'Ⅱ 暂停':'▶ 播放');}
function seek(n){toggle(false);f=Math.min(Math.max(0,n),take.frames.length-1);render();}
function select(heroId,action,dir,at){
 toggle(false);
 id=heroes[heroId]?heroId:'shade';hero=heroes[id];mode=hero.clips[action]?action:choice[id];clip=hero.clips[mode];
 d=dirs[dir]?Number(dir):0;$('direction').value=d;take=clip.takes[d];
 plan=gait(id,mode,take.frames);
 const partner=id==='shade'?'bloom':'shade',altKey=mode==='corridor'?'primary':'idle';
 const alt=heroes[partner].clips[altKey].takes[mode==='corridor'?d:(d+4)%8];
 siblings={id:partner,key:altKey,take:alt,gait:gait(partner,altKey,alt.frames)};
 const pts=take.frames.flatMap(r=>[r.xy,...(r.ally?[r.ally]:r.enemy?[r.enemy]:[])]);
 const xs=pts.map(e=>e[0]),ys=pts.map(e=>e[1]);
 cam={x:(Math.min(...xs)+Math.max(...xs))/2,y:(Math.min(...ys)+Math.max(...ys))/2-35,s:Math.min(2.88,643/(Math.max(...xs)-Math.min(...xs)+115),302/(Math.max(...ys)-Math.min(...ys)+122))};
 document.documentElement.style.setProperty('--accent',palettes[id][3]);
 $('roles').replaceChildren();$('clips').replaceChildren();$('events').replaceChildren();$('ticks').replaceChildren();
 for(const [k,h] of Object.entries(heroes)){
  const b=btn('roles',h.name,()=>select(k,choice[k],d),k===id?'active':'');b.style.setProperty('--dot',palettes[k][3]);b.dataset.hero=k;
 }
 for(const [i,[k,item]] of Object.entries(hero.clips).entries()){
  const b=btn('clips',item.name,()=>select(id,k,d),k===mode?'active':'');
  const n=document.createElement('span');n.textContent=slots.includes(k)?keys[slots.indexOf(k)]:String(i+1).padStart(2,'0');b.prepend(n);b.dataset.action=k;
 }
 str('total',hero.job+' · '+Object.keys(hero.clips).length);
 for(const [n,word] of take.events){
  const b=btn('events',word,()=>seek(n));const num=document.createElement('b');num.textContent='F'+n;b.prepend(num);
  const mark=document.createElement('i');mark.style.left=(100*n/(take.frames.length-1))+'%';$('ticks').appendChild(mark);
 }
 if(!take.events.length)btn('events','循环起点',()=>seek(0));
 str('notice',(info[mode]||act[id][slots.indexOf(mode)])+(take.uses.some(u=>u[1]!=='attack')?' * 满足技能前置且冷却结束。':''));
 for(const [k,v] of [['csv','逐帧.csv'],['test','打断.csv'],['report','验收.md']])$(k).href='运行记录/1218/'+hero.job+'/'+v;
 $('seek').max=take.frames.length-1;
 seek(Number.isFinite(at)?at:mode==='corridor'?25:mode==='rescue'?take.hits[0][0]:mode==='down'?36:mode==='hurt'?16:mode==='turn'?28:mode==='brake'?31:mode==='switch'?21:12);
}
function loop(now){
 if(playing){
   fraction+=(now-prev)*.06*Number($('speed').value);prev=now;
   if(fraction>=1){
    f+=Math.floor(fraction);fraction%=1;
    if(f>=take.frames.length){if($('loop').checked)f%=take.frames.length;else{f=take.frames.length-1;toggle(false);}}
    render();
   }
 }
 requestAnimationFrame(loop);
}
dirs.forEach((s,i)=>$('direction').add(new Option('起向 · '+s,i)));
$('direction').onchange=()=>select(id,mode,+$('direction').value,f);
$('go').onclick=()=>{if(!playing&&f===take.frames.length-1)f=0;toggle(!playing);};
$('prev').onclick=()=>seek(f-1);$('next').onclick=()=>seek(f+1);
$('seek').oninput=()=>seek(+$('seek').value);
$('impact').onclick=()=>seek(take.events.find(e=>e[0]>f)?.[0]??take.events[0]?.[0]??0);
for(const k of ['fx','pin','trace'])$(k).onchange=render;
window.addEventListener('keydown',e=>{
 if(e.target.tagName==='SELECT'||e.target.tagName==='INPUT')return;
 if(e.code==='Space'){e.preventDefault();$('go').click();}
 if(e.key==='ArrowLeft'||e.key==='ArrowRight'){e.preventDefault();seek(f+(e.key==='ArrowLeft'?-1:1));}
});
document.addEventListener('visibilitychange',()=>{if(document.hidden)toggle(false);});
const fromHash=()=>{const [k,m,dir,at]=location.hash.slice(1).split('/');select(k,m,Number(dir),Number(at));};
window.addEventListener('hashchange',fromHash);
load().then(()=>{ready=true;fromHash();requestAnimationFrame(loop);
 window.lab={select,seek,render,get current(){return {id,mode,d,f,playing,cam}}};
}).catch(e=>{str('shot','旧帧读取失败');console.error(e);});
})();
