// 由复验.py 从内存中的原模块注入依赖。所有游戏状态只属于本次测试。
module.exports=function({runs,samples,w,c,g,ca,make,xy,dist,step,round,size,pt,obs}){
const assert=require('node:assert/strict'),replays=[],follow=[],late=[];
function simulate(run){
 const {mode,steps,down}=run,game=make(mode),r=game.players,dt=1/30,details=[];let ticks=0,peak=0;
 // 隔离战斗。保留原始移动、身体分离、边界、营地与救援处理。
 for(const p of r){p.skills=[];p.petLevels={dragon:0,dog:0,spirit:0}}
 function tick(){
  game.enemies=[];game.spawnBudget=-10;
  g.tick(game,dt);ticks++;
  assert.equal(game.status,'playing');assert(r.every(x=>!x.choices.length));
 }
 for(let j=0;j<steps.length;j++){
  let s=steps[j],idx=[1,1],guard=0;
  if(j===2){r[down].dead=true;r[down].downCount=1;r[down].hp=0}
  while(true){
   let ready=true;
   for(let i=0;i<2;i++){
    let p=r[i],line=s.paths[i];
    while(idx[i]<line.length&&dist(xy(p),line[idx[i]])<.02)idx[i]++;
    let goal=line[idx[i]]||s.at[i],d=dist(xy(p),goal);
    if(d>.02)ready=false;
    assert(g.setInput(game,p.id,{x:(goal[0]-p.x)/(dt*p.speed),y:(goal[1]-p.y)/(dt*p.speed)}));
    if(d>dt*p.speed){g.setInput(game,p.id,{x:(goal[0]-p.x)/d,y:(goal[1]-p.y)/d})}
   }
   if(ready)break;
   if(++guard>380)throw Error('超出步数 '+j+' '+JSON.stringify(r.map(xy)));
   tick();peak=Math.max(peak,dist(...r.map(xy)));
  }
  if(j===3)assert(!c.segmentBlockedByObstacle(r[1-down],r[down],4));
  if(j===4||j===5){for(let t=0;t<30;t++)tick();g.rescueHit(game,r[down],100,r[1-down]);assert.equal(r[down].dead,j===4)}
  if(j===10){r[0].hp=1;let denied=ca.campAction(game,r[0].id,{action:'heal'});assert(denied&&denied.includes('营地'));assert.equal(r[0].hp,1)}
  if(j===11){assert(r.every(w.inCamp));assert.equal(ca.campAction(game,r[0].id,{action:'heal'}),null);assert.equal(details[10].active,round(game.time))}
  details.push({phase:s.name,ticks,active:round(game.time),positions:r.map(p=>xy(p).map(round)),error:round(Math.max(...r.map((p,i)=>dist(xy(p),s.at[i]))))});
 }
 replays.push({route:run.kind,mode,down:down+1,ticks,peak:round(peak),details});
}
for(const run of runs)simulate(run);
function along(path,n){
 for(let j=1;j<path.length;j++){let a=path[j-1],b=path[j],len=dist(a,b);if(n<=len)return step(a,b,n/len);n-=len}
 return path.at(-1);
}
for(let [i,s] of samples.entries())for(let reverse of [false,true])for(let lead of [0,1]){
 const game=make('standard'),r=game.players,p=reverse?[...s.path].reverse():s.path,total=size(p);
 let before=0,min=Infinity,err=0,max=0,frames=0;
 game.enemies=[];game.pets=[];
 for(let x=0;x<total-80+8;x+=8){
  let d=Math.min(x,total-80);
  for(let k of [0,1]){
   let a=r[k],dest=along(p,d+(k===lead?80:0)),q=pt(dest);if(x>0)c.moveAgainstObstacles(q,a.x,a.y,22);Object.assign(a,q);
  }
  c.resolveBodies(game);frames++;
  let gap=dist(...r.map(xy));min=Math.min(min,gap);max=Math.max(max,gap);
  err=Math.max(err,...r.map((a,k)=>dist(xy(a),along(p,d+(k===lead?80:0)))));
  if(d===total-80)break;
 }
 assert(err<.01&&min>44);if(reverse)assert(r.every(w.inCamp));
 follow.push({point:i+1,reverse,lead:lead+1,min:round(min),max:round(max),err:round(err),frames,arrived:r.map(a=>xy(a).map(round))})
}
for(let mode of ['standard','stage'])for(let kind of ['ring','branch']){
 let run=runs.find(x=>x.kind===kind&&x.mode===mode),game=make(mode);
 for(let t of (mode==='standard'?[0,60,300,600,710]:[0,32,120,180,205])){
 const arena=g.gameArena({...game,time:t}),bad=a=>{let p=pt(a);w.constrainPlayer(p,arena,22);return dist(xy(p),a)>.001};
 let stops=run.steps.flatMap(s=>s.paths.flat()).filter(bad),blocked=[...new Set(stops.map(a=>a.join(',')))];
 let exits=run.steps[7].exits.map(line=>line.every(a=>!bad(a)));
 let boss=run.sampleBoss,fullBossSpace=boss[1]+112<=arena.bottom;
 late.push({mode,kind,t,arena,blocked,exits,fullBossSpace})
 }
}
return {conditions:'固定种子 13，双人输入 30 Hz，清敌、抑制杂兵生成、移除自动技能，手动注入倒地和两击。六点另用双身体沿折线跟随，间距 80，步幅 8。收圈只测给定时刻几何。',replays,follow,late}
}
