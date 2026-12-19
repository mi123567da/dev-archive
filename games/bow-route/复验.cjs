'use strict';
const fs=require('node:fs'),assert=require('node:assert/strict'),path=require('node:path'),crypto=require('node:crypto');
const file=(...p)=>path.join(__dirname,...p),rd=p=>fs.readFileSync(file(p),'utf8').replace(/^\uFEFF/,'').replace(/\r\n/g,'\n');
const dir='运行记录/1218/P12',out=(p,v)=>fs.writeFileSync(file(dir,p),v),save=(p,v)=>out(p,JSON.stringify(v,null,2));
const makeGame=require('./源码/行走.js'),db=JSON.parse(rd('地形.json')),{rooms,edges,quests,config:c}=db;
const P11=JSON.parse(rd('资料/乙案.json')),html=rd('劈山·弓索捷径.html');
assert.deepEqual(JSON.parse(html.split('const DB=')[1].split(';')[0]),db);
assert(html.includes(rd('源码/行走.js').trim())&&html.includes(rd('源码/画面.js').trim()),'请先执行源码/打包.py');
assert(!/<(?:link|img|iframe)|\bfetch\(|XMLHttpRequest|https?:\/\//.test(html));
const cHash=t=>crypto.createHash('sha256').update(t).digest('hex');
const sourceChecks=rd('资料/来源.csv').trim().split(/\r?\n/).slice(1).map(l=>{
 let [,auth,p]=l.match(/^"SHA256","(\w+)","(.*)"$/);assert.equal(cHash(fs.readFileSync(p)).toUpperCase(),auth);return p;
});
const names=Object.keys(rooms);
assert.equal(names.length,22);
assert.equal(edges.length,31);
assert.equal(quests.length,17);
let checked=0,blocked=0;
for(const [index,[room,stage,mask]] of P11.Z.entries()){
 const matches=[];
 const r=rooms[room];
 for(const p of r.ports){
   const e=edges[p.edge];checked++;
   if(stage<e.need){blocked++;continue}
   let next=(e.seal&&!(e.seal&mask))?[room,stage,mask|e.seal]:[p.to,stage,mask];
   matches.push(next.join('/'));
 }
 if(quests[stage]?.room===room)matches.push([room,stage+1,mask].join('/'));
 assert.deepEqual(matches.sort(),P11.T[index].map(([target])=>P11.Z[target].join('/')).sort());
}
// 站面间的试走方法。只允许移动、起跳、下穿和原生互动，禁止写入角色坐标或进度。
function links(key){
 let list=[];
 function add(a,b,x,z,how){list.push({a,b,x,z,how})}
 function up(a,b,x,z=x,back=a,returnX=z){add(a,b,x,z,2);add(b,back,returnX,returnX,0)}
 function gap(a,b,x,z){add(a,b,x,z,1);add(b,a,z,x,1)}
 switch(key){
   case 'S':up(1,0,675);break;
   case 'W':up(1,0,650);break;
   case 'U':up(1,0,682);break;
   case 'fern':up(0,1,501);up(1,2,559,786,0);up(0,3,1086);break;
   case 'brook':gap(0,1,245,514);gap(1,2,776,1033);up(1,3,714);break;
   case 'falls':add(0,2,689,689,1);add(2,0,689,689,0);up(0,1,410);break;
   case 'sun':up(0,1,758);up(1,2,833,1035,0);up(0,3,322);break;
   case 'pool':up(0,1,378);up(1,2,430,605,0);up(0,3,974);break;
   case 'lotus':gap(0,1,228,476);gap(1,2,773,1021);up(1,3,612);break;
   case 'soul':up(0,1,468);up(0,2,768);up(2,3,775,1045,0);up(0,4,161);break;
   case 'M':up(0,1,510);up(1,2,691,943,0);break;
   case 'axis':up(0,1,336);up(1,2,379,612,0);up(0,3,978);break;
   case 'coal':up(0,1,177);up(1,2,223,391,0);up(0,3,940);break;
   case 'fire':up(0,1,584);break;
   case 'bell':up(0,1,406);break;
   case 'wind':up(0,1,311);break;
   case 'bridge':gap(0,1,268,526);gap(1,2,737,995);break;
   case 'summit':up(0,1,811);up(0,2,249);break;
 }
 return list;
}
function run(probes=false){
 const G=makeGame(db),s=G.s,tape=[],marks=[],doors=[],trace=[],directions=new Set(),slopes=new Set(),dropPairs=[],flights=[],tests=[];
 let low=Infinity,safe=Infinity,walking=0,maxYStep=0,peak=0,previousEdge=0;
 const snap=()=>({tick:s.tick,room:s.room,x:s.x,y:s.y,f:s.f,progress:s.progress,visits:s.visits,seeds:s.seeds.size,mask:s.seals,seen:s.seen.size,falls:s.rescues});
 function fail(note){
   throw Error(note+' '+JSON.stringify({...snap(),vx:s.vx,vy:s.vy,goal:s.goal,checkpoint:s.checkpoint,hint:G.tip(),trace:trace.slice(-5)}))
 }
 function mark(title){if(!marks.some(m=>m.title===title))marks.push({title,...snap()})}
 function frame(k={}){
   let f=s.f,room=s.room,y=s.y,x=s.x;
   G.step(k);
   const code=(k.axis||0)+1+(k.jump?4:0)+(k.down?8:0)+(k.use?16:0)+(k.axe?32:0)+(k.recover?64:0)+(k.float?128:0);
   if(tape.length&&tape.at(-1)[0]===code)tape.at(-1)[1]++;else tape.push([code,1]);
   assert(Number.isFinite(s.cx+s.cy+s.x+s.y));
   if(!s.ride&&s.f>=0){
     let line=rooms[s.room].lines[s.f],ys=G.height(line,s.x,12);
     assert(ys!==null&&Math.abs(ys-s.y)<.001);
     if(f===s.f&&room===s.room&&Math.abs(x-s.x)<=7&&Math.abs(x-s.x)>0){
       walking++;maxYStep=Math.max(maxYStep,Math.abs(s.y-y));
       assert.equal(s.vy,0);
       if(y!==s.y)slopes.add(s.room+' @ '+s.f);
     }
   }
   if(s.f>=0){
     let below=G.lower();
     if(below){
       const margin=(s.cy+c.camera.height/2-below[1]);
       safe=Math.min(safe,margin);
       if(margin<c.camera.dropMargin-.0001)fail('下穿目标出画');
     }
   }
   const min=Math.min(c.camera.height/2+s.cy-s.y,s.y-67-s.cy+c.camera.height/2,c.camera.width/2-Math.abs(s.x-s.cx)-15);
   if(!s.ride&&!s.hold)low=Math.min(low,min);
   if(min < -1&&!s.ride)fail('角色出画');
   if(s.event==='recover'&&!probes)fail('意外坠落');
 }
 function wait(n){for(let i=0;i<n;i++)frame()}
 function walk(x){
   let f=s.f;
   if(f<0)fail('未站稳');
   let cave=rooms[s.room].cave;
   for(let i=0;i<320;i++){
     const dx=x-s.x;
     if(Math.abs(dx)<=(cave?17.5:3.4))break;
     frame({axis:Math.sign(dx)});
     if(s.f!==f)fail('行走滑出站面至 '+x);
   }
   wait(8);
   if(Math.abs(s.x-x)>18||s.f!==f)fail('未抵达步行目标 '+x);
 }
 function shift({a,b,x,z,how}){
   walk(x);
   const launch=snap();
   let top=s.y;
   if(how===0){
     const below=G.lower();
     if(!below||below[2]!==b)fail('落脚预判错误 '+b);
     let clearance=s.cy+c.camera.height/2-below[1];
     dropPairs.push({from:launch,target:below,margin:clearance});
     if(s.room==='S')mark('山脚下穿前');
     if(s.room==='U')mark('幽门双层');
     if(s.room==='W')mark('炉庭上下层');
     frame({down:true,jump:true});
     if(s.event!=='drop')fail('未下穿');
   }
   for(let i=0;i<120;i++){
     let dx=z-s.x,brake=rooms[s.room].cave?27:3.4;
     const axis=how&&(Math.abs(dx)>brake)?Math.sign(dx):0;
     frame({axis,jump:!!how&&(i===0||i===23&&how===2)});
     top=Math.min(top,s.y);
     if(s.room==='falls'&&how&&b===2&&i===27)mark('鸣泉升台');
     if(s.room==='M'&&b===2&&i===36)mark('登顶二段跳');
     if(s.f>=0)break;
   }
   wait(9);
   if(s.f!==b)fail('跳跃/下穿落错层 '+JSON.stringify({launch,b,x,z,how}));
   if(s.room==='S'&&!how)mark('山脚下穿后');
   flights.push({room:s.room,from:a,to:b,method:['下穿','单跳或泉跳','二段跳'][how],start:launch.x,end:s.x,rise:launch.y-top,landingY:s.y,
      clearance:Math.min(s.x-rooms[s.room].lines[b][0][0],rooms[s.room].lines[b].at(-1)[0]-s.x)});
 }
 function walkTo([x,y,f]){
   if(f!==s.f){
     const list=links(s.room),queue=[[s.f,[]]],seen=new Set([s.f]);
     for(const [cur,moves] of queue){
       if(cur===f){moves.forEach(shift);break}
       for(const link of list)if(link.a===cur&&!seen.has(link.b)){queue.push([link.b,moves.concat(link)]);seen.add(link.b)}
     }
   }
   if(s.f!==f)fail('找不到台面 '+f);
   walk(x);
   if(Math.abs(s.y-y)>13)fail('脚点过高/低');
 }

 function act(){
   const q=quests[s.progress];
   if(q.room!==s.room)fail('任务地点有误');
   walkTo(q.at);
   if(s.progress===0)mark('东峰取弓');
   if(s.progress===14)mark('炉庭试劈');
   if(s.progress===15)mark('幽冥接魂');
   if(s.progress===16)mark('山顶重击');
   const last=s.progress;
   frame(q.key==='E'?{use:true}:{axe:true});
   if(s.progress!==last+1)fail('任务未推进 '+last);
   trace.push(q.title);wait(12);
   if(s.progress===17)mark('救母归来');
 }
 function go(to){
   const p=rooms[s.room].ports.find(p=>p.to===to),from=s.room;
   if(!p)fail('无对应出口 '+to);
   const e=edges[p.edge];
   if(G.locked(p))fail('出口未开 '+to);
   walkTo(p.at);
   if(G.port()!==p)fail('不在门旁');
   if(G.sealed(p)){
     if(p.out[0]&&s.face!==p.out[0]){frame({axis:p.out[0]});wait(6)}
     if(s.room==='pool'&&to==='lotus')mark('忘川西纹');
     const mask=s.seals;
     frame({axe:true});wait(16);
     if(s.seals!==(mask|e.seal))fail('斧纹仍锁');
     trace.push('破纹往'+rooms[to].name);
   }
   if(e.id==='B25')while(s.cd>0)frame();
   if(e.id==='B16'||e.id==='B17')mark(e.id+'跨格门');
   const fromX=s.x,fromY=s.y;
   frame({use:true});
   let n=0;
   while(s.ride&&n++<230){
     frame();if(n===73)mark(e.name+(from===e.a?'正向':'返程'));
   }
   if(s.room!==to)fail('过门失败 '+to);
   let [x,y,f]=rooms[to].ports.find(q=>q.edge===p.edge).at;
   assert.equal(s.x,x);assert(Math.abs(s.y-y)<.001);assert.equal(s.f,f);
   assert.equal(s.vx,0);assert.equal(s.vy,0);
   doors.push([s.tick,e.id,from,to,fromX,fromY,x,y,f,s.progress,s.seals]);
   directions.add(from+'>'+to);trace.push(rooms[to].name);
   wait(15);
   if(s.room==='fern')mark('青萝潭');
   if(s.room==='W')mark('西峰炉庭');
 }
 function stopAt(tag){tests.push({test:tag,...snap()})}
 mark('出生');
 if(probes){
   go('U');walkTo(rooms.U.ports.find(p=>p.to==='D').at);
   frame({use:true});assert.equal(s.room,'U');assert.equal(s.progress,0);stopAt('未持斧拒入幽门');go('S');
   walk(680);wait(16);mark('山脚回程');
 }
 go('fern');go('brook');
 if(probes){
   const count=s.rescues;
   for(let i=0;i<43;i++)frame({axis:1});
   const checkpoint=[...s.checkpoint];
   for(let i=0;i<90&&s.rescues===count;i++)frame();
   assert.equal(s.rescues,count+1);assert.deepEqual([s.x,s.y,s.f],checkpoint);
   mark('断崖复位');stopAt('流萤栈失足恢复');wait(16);
 }
 go('falls');go('sun');go('E');act();
 if(probes){
   walk(1115);wait(15);const cnt=s.rescues;
   frame({use:true});wait(69);assert(s.ride);frame({jump:true});wait(95);
   assert.equal(s.room,'E');assert.equal(s.rescues,cnt+1);assert.equal(s.progress,1);stopAt('弓索松手恢复');
 }
 go('W');while(s.progress<15){
   act();
   if(probes&&s.progress===6){go('E');go('W');assert.equal(s.progress,6);stopAt('扛梁离章返程保留进度')}
   if(probes&&s.progress===14){go('fire');go('W');assert.equal(s.progress,14);stopAt('试劈前离章保留进度')}
 }
 go('U');go('D');
 if(probes){
   frame({use:true});assert.equal(s.room,'D');assert(s.cd>0);stopAt('幽门冷却阻止立即回跳');
 }
 go('pool');
 if(probes){
   walk(90);frame({axis:1});wait(8);frame({axe:true});wait(14);
   assert.equal(s.seals,0);stopAt('背向朱纹拒绝开门');
   frame({jump:true});frame({axe:true});wait(60);assert.equal(s.seals,0);stopAt('空中挥斧不破纹');
 }
 go('lotus');go('soul');go('T');act();go('M');go('P');
 if(probes){
   walk(749);frame({axis:1});frame({axe:true});assert.equal(s.progress,16);wait(10);stopAt('移动重击无效');
 }
 act();
 if(!probes)assert.deepEqual(trace,P11.stats.trace);
 const win={...snap(),trace:[...trace],seals:s.seals,mask:s.seals};
 if(!probes){
   const remaining=Object.fromEntries(names.map(n=>[n,rooms[n].ports.map(p=>p.to)]));
   let stack=['P'],circuit=[];
   while(stack.length){
     let vertex=stack.at(-1);
     if(remaining[vertex].length)stack.push(remaining[vertex].pop());
     else circuit.push(stack.pop());
   }
   circuit.reverse();assert.equal(circuit.length,63);assert.equal(circuit.shift(),'P');
   for(let target of circuit){
     for(const seed of rooms[s.room].seeds)if(!s.seeds.has(seed.id)){
       walkTo(seed.at);
       if(!s.seeds.has(seed.id))fail('莲子未拾取 '+seed.id);
     }
     go(target);
   }
   assert.equal(s.room,'P');go('S');mark('全莲归家');
   assert.equal(s.progress,17);assert.equal(s.seen.size,22);assert.equal(directions.size,62);
   assert.equal(s.seals,15);assert.equal(s.seeds.size,17);assert.equal(s.rescues,0);
   assert.equal(win.visits,14);assert.equal(win.seeds,0);assert.equal(win.seals,8);
   assert.equal(new Set(doors.slice(14,-1).map(d=>d[2]+'>'+d[3])).size,62);
 }
 return {win,finish:snap(),directions:directions.size,walking,slopeGroups:slopes.size,maxYStep,actorMargin:low,
     smallestDropMargin:safe,flights,dropPairs,doors,tape,marks,tests};
}
const main=run(),probe=run(true);
for(const [t,n] of [[main,'全程'],[probe,'边界']]){
 out(n+'按键.json',JSON.stringify({rate:60,tape:t.tape,marks:t.marks,finish:t.finish}));
 delete t.tape;
}
out('逐门行走.csv','\uFEFF'+[['物理帧','边','自','至','出发x','出发y','抵达x','抵达y','线号','任务','开纹位'],...main.doors].map(r=>r.join(',')).join('\r\n'));
save('实跑.json',{sha256:cHash(fs.readFileSync(file('劈山·弓索捷径.html'))),sources:sourceChecks.length,
      proposal:{states:P11.Z.length,checked,blocked},main,probe});
console.log('PASS',JSON.stringify({finish:main.finish,winTick:main.win.tick,winSteps:main.win.trace.length,doors:main.directions,
  slopes:main.slopeGroups,walking:main.walking,peakYChange:main.maxYStep,margin:main.smallestDropMargin,
  flights:main.flights.length,drops:main.dropPairs.length,negative:probe.tests.length,sources:sourceChecks.length,states:P11.Z.length}));

