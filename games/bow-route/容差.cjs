'use strict';
// 与通关实跑隔离的单项边界验算。每个样本用自身的起始脚点创建新实例，不越过真实过门判定。
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const db=require('./地形.json'),make=require('./源码/行走.js'),{rooms,config:c}=db;
const output=path.join(__dirname,'运行记录','1218','P12');
const save=(name,report)=>fs.writeFileSync(path.join(output,name),JSON.stringify(report,null,2));
const fmt=x=>Math.round(x*1000)/1000;
const base=make(db);
function at(key,x,i){
 const y=base.height(rooms[key].lines[i],x);
 assert(y!==null);
 return make({...db,config:{...c,spawn:[key,x,y,i]}});
}
const slopes=[],dropZones=[],arcs=[],jumps=[];
let tested=0,falls=0,fail=[],minMargin=Infinity,minX=Infinity,steps=0,turns=0,rampCount=0,degree=0;
for(const [key,r] of Object.entries(rooms)){
 for(const [f,line] of r.lines.entries()){
   let lo=Math.max(34,line[0][0]+2),hi=Math.min(c.worldWidth-34,line.at(-1)[0]-2);
   let steep=0,prev=0;
   for(let j=1;j<line.length;j++){
     let angle=Math.atan(Math.abs((line[j][1]-line[j-1][1])/(line[j][0]-line[j-1][0])))*180/Math.PI;
     degree=Math.max(degree,angle);
     if(angle)steep++;
   }
   rampCount+=steep;
   for(const axis of [1,-1]){
     const g=at(key,axis>0?lo:hi,f),start=g.s.x;
     let maxDY=0,n=0,takeoffs=0,bad=0;
     while((axis>0?hi-g.s.x:g.s.x-lo)>7&&n<300){
       let prev=g.s.y;
       g.step({axis});n++;steps++;
       if(g.s.f!==f||g.s.vy!==0)takeoffs++;
       if(Math.abs(g.height(line,g.s.x)-g.s.y)>.001)bad++;
       maxDY=Math.max(maxDY,Math.abs(g.s.y-prev));
     }
     slopes.push({key,line:f,axis,from:start,to:fmt(g.s.x),turns:line.length-2,slopeSegments:steep,ticks:n,maxDY:fmt(maxDY),takeoffs,bad});
     turns+=line.length-2;
     assert(n<300&&takeoffs===0&&bad===0&&maxDY<=12,JSON.stringify(slopes.at(-1)));
   }
   if(r.lines.length<=1)continue;
   let block;
   for(let x=lo;x<=hi;x++){
     const y=base.height(line,x),next=at(key,x,f).lower();
     if(!next){block=null;continue}
     if(!block||block.to!==next[2]){
       block={key,from:f,to:next[2],xmin:x,xmax:x,checks:0,minMargin:Infinity};
       dropZones.push(block);
     }
     block.xmax=x;
     // 每个允许下穿的整像素起点，分别无方向、按住左、按住右到落地。
     for(const axis of [-1,0,1]){
     const g=at(key,x,f),s=g.s;
     const margin=s.cy+c.camera.height/2-next[1];
     const edge=c.camera.width/2-Math.abs(s.cx-x);
     minMargin=Math.min(minMargin,margin);minX=Math.min(minX,edge);tested++;
     block.minMargin=fmt(Math.min(block.minMargin,margin));block.checks++;
     g.step({down:true,jump:true,axis});
     for(let frame=0;frame<90&&s.f<0;frame++)g.step({axis});
     if(s.x!==x||s.f!==next[2]||Math.abs(s.y-next[1])>.01||s.rescues||margin<47.9999||edge<30){
       if(fail.length<12)fail.push({key,x,y,f,next,actual:s.f,margin,edge});
       falls++;
     }
     }
   }
 }
}
assert.equal(falls,0,JSON.stringify(fail));
const blocked=[['falls',2,542],['sun',2,912],['coal',2,292],['pool',2,487],['M',2,739]];
for(let [k,f,x] of blocked){
 const v=at(k,x,f);assert.equal(v.lower(),null);
 v.step({down:true,jump:true});assert.equal(v.s.f,f);
}
for(const [key,x,f] of [['E',500,0],['sun',735,0],['falls',689,0]]){
 for(const jump2 of (key==='falls'?[0]:[0,23])){
   const g=at(key,x,f),s=g.s,arc=[],y=s.y;
   let t=0;
   for(;t<130;t++){
     g.step({jump:t===0||t===jump2});
     arc.push([t+1,fmt(y-s.y),fmt(s.vy)]);
     if(s.vy>=0)break;
   }
   arcs.push({key,jump2,topFrame:t+1,rise:Math.max(...arc.map(a=>a[1])),arc});
 }
}
// 静止起跳后一直指向对岸，落地前不松键，不用加速、弓、残魂或二段跳。
for(let key of ['brook','lotus','bridge']){
 const lines=rooms[key].lines;
 for(const [a,b] of [[0,1],[1,0],[1,2],[2,1]]){
   const axis=Math.sign(b-a);
   const lip=axis>0?lines[a].at(-1)[0]:lines[a][0][0];
   let trials=[];
   for(let offset=0;offset<=160;offset++){
     const x=lip-offset*axis,g=at(key,x,a),s=g.s;
     for(let tick=0;tick<90;tick++){
       g.step({axis,jump:tick===0});
       if(s.f>=0||s.rescues)break;
     }
     const pad=Math.min(s.x-lines[b][0][0],lines[b].at(-1)[0]-s.x);
     if(s.f===b&&pad>=30)trials.push([offset,x,fmt(s.x),fmt(pad)]);
   }
   assert(trials.length>=30,JSON.stringify({key,a,b,trials:trials.length}));
   const start=trials.at(0),end=trials.at(-1);
   assert.equal(end[0]-start[0]+1,trials.length);
   jumps.push({key,from:a,to:b,gap:Math.abs(lip-(axis>0?lines[b][0][0]:lines[b].at(-1)[0])),
     offset:[start[0],end[0]],launch:[start[1],end[1]],landing:[start[2],end[2]],safeSamples:trials.length});
 }
}
const summary={status:'PASS',lines:slopes.length/2,rampCount,maxAngle:fmt(degree),turns,steps,
  maxTickDY:Math.max(...slopes.map(r=>r.maxDY)),dropZones:dropZones.length,dropChecks:tested,integerOrigins:tested/3,edgeRefusals:blocked.length,errors:falls,
  minMargin:fmt(minMargin),minX:fmt(minX),gapDirections:jumps.length,smallestWindow:Math.min(...jumps.map(j=>j.safeSamples))};
save('容差.json',{summary,slopes,dropZones,arcs,jumps});
fs.writeFileSync(path.join(output,'跳跃窗口.csv'),'\uFEFF'+[['地点','起台','落台','缺口宽','距边缘最少','距边缘最多','起跳x1','起跳x2','实落x1','实落x2','安全样本数'],
 ...jumps.map(j=>[rooms[j.key].name,j.from,j.to,j.gap,...j.offset,...j.launch,...j.landing,j.safeSamples])].map(row=>row.join(',')).join('\r\n'));
console.log(summary,arcs.map(a=>[a.key,a.jump2,a.rise]));

