import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import http from 'node:http';
import {pathToFileURL} from 'node:url';
import {createRequire} from 'node:module';

// QA only: fixed seeded renderer workloads are served on loopback, never shipped as game routes.
const args=Object.fromEntries(process.argv.slice(2).map(v=>v.split(/=(.*)/s).slice(0,2)));
const source=path.resolve(args.source||new URL('..',import.meta.url).pathname.replace(/^\/(\w:)/,'$1'));
const out=path.resolve(args.out||'benchmark-results');
if(!args.exe)throw new Error('Usage: node scripts/benchmark-desktop.mjs --exe=... (use exe=PATH, source=PATH, out=PATH, playwright=PATH)');
fs.mkdirSync(out,{recursive:true});
const require=createRequire(import.meta.url);
const {_electron}=args.playwright?await import(pathToFileURL(path.join(args.playwright,'index.mjs'))):await import('playwright');
const {WebSocketServer}=require(path.join(source,'node_modules/ws'));
const {createGame,spawnEnemy,snapshot,catalog}=await import(pathToFileURL(path.join(source,'game.js')));
const {StateEncoder}=await import(pathToFileURL(path.join(source,'public/state-codec.js')));
const profile={name:'基准旅人',runes:0,stars:{},coins:0,level:1,unlockedStage:0,experience:0,nextExperience:100,owned:[],equipped:{}};
let mode='typical',serial=0;
const workload={typical:{enemies:70,projectiles:100,pets:8,effects:22},stress:{enemies:240,projectiles:420,pets:30,effects:120}};
function fixture(kind){
  const n=workload[kind],g=createGame({seed:20260921,players:[{id:'qa1',character:'shade',name:'影之旅人'},{id:'qa2',character:'bloom',name:'花之旅人'}]});
  g.time=g.elapsed=900;g.players[0].x=1800;g.players[0].y=1250;g.players[1].x=1880;g.players[1].y=1320;
  for(let i=0;i<n.enemies;i++){const e=spawnEnemy(g,i%29===0?'mini':['grunt','fast','tank','ranged','warden','hexer','laser','venom'][i%8]);e.x=1800+Math.sin(i*2.4)*(150+(i*31)%650);e.y=1250+Math.cos(i*2.4)*(150+(i*23)%400);e.hp=e.maxHp*.7;}
  for(let i=0;i<n.projectiles;i++)g.projectiles.push({id:`q${i}`,x:1100+(i*67)%1400,y:850+(i*41)%850,vx:120,vy:30,radius:5,kind:['star','wind','shadowOrb','bat'][i%4],enemy:i%3===0,ownerId:'qa1'});
  for(let i=0;i<n.pets;i++)g.pets.push({id:`petqa${i}`,ownerId:i%2?'qa2':'qa1',kind:['dog','dragon','spirit'][i%3],index:i,x:1800+Math.sin(i*2.4)*190,y:1250+Math.cos(i*2.4)*160,hp:160,maxHp:180,level:3,reviveLeft:0});
  for(let i=0;i<n.effects;i++)g.effects.push({id:`fx${i}`,kind:['hit','flower','frost','telegraph','moon'][i%5],x:1400+(i*89)%1000,y:970+(i*47)%650,radius:i%5===3?85:35,ttl:.8,maxTtl:1});
  const s=snapshot(g);Object.assign(s,{paused:false,pausedBy:[],shoppingBy:[],shopReady:false,shopCooldowns:{},shopIdleLeft:{},pauseReason:null,notice:'固定种子渲染基准 · 测试环境'});return s;
}
const fixtures={typical:fixture('typical'),stress:fixture('stress')};
const types={'.js':'text/javascript','.css':'text/css','.html':'text/html','.json':'application/json','.png':'image/png','.jpg':'image/jpeg'};
const server=http.createServer((req,res)=>{
  const pathname=new URL(req.url,'http://localhost').pathname;
  if(pathname==='/api/info'){res.setHeader('Content-Type','application/json');return res.end('{}');}
  if(pathname==='/api/health'){res.setHeader('Content-Type','application/json');return res.end(JSON.stringify({ok:true,game:'seasons-together',version:'qa'}));}
  const root=path.resolve(source,'public'),file=path.resolve(root,'.'+(pathname==='/'?'/index.html':decodeURIComponent(pathname)));
  if(!file.startsWith(root+path.sep)||!fs.existsSync(file)){res.writeHead(404);return res.end();}
  res.setHeader('Content-Type',types[path.extname(file)]||'application/octet-stream');fs.createReadStream(file).pipe(res);
});
const wss=new WebSocketServer({server,path:'/ws'});
wss.on('connection',ws=>{ws.encoder=new StateEncoder({version:2});ws.on('message',data=>{const m=JSON.parse(data);if(m.type==='hello'){
  ws.send(JSON.stringify({type:'welcome',playerId:'qa1',token:'qa-only-not-a-real-profile',profile,catalog}));
  ws.send(JSON.stringify({type:'room',room:{code:'QATEST',hostId:'qa1',stage:0,difficulty:'normal',status:'playing',players:[{id:'qa1',name:'影之旅人',character:'shade',ready:true,connected:true},{id:'qa2',name:'花之旅人',character:'bloom',ready:true,connected:true}]}}));ws.ready=true;
}else if(m.type==='ping')ws.send(JSON.stringify({type:'pong',sent:m.sent}));});});
await new Promise(r=>server.listen(0,'127.0.0.1',r));
const clock=setInterval(()=>{const s=structuredClone(fixtures[mode]);const phase=++serial/20;s.net={tick:serial,snapshotId:serial,serverTime:Date.now(),snapshotHz:20};
  for(let i=0;i<s.enemies.length;i++){s.enemies[i].x+=Math.sin(phase+i)*22;s.enemies[i].y+=Math.cos(phase+i)*13;}
  for(let i=0;i<s.projectiles.length;i++){s.projectiles[i].x+=Math.sin(phase*2+i)*75;s.projectiles[i].y+=Math.cos(phase*2+i)*45;}
  for(const p of s.players){p.attackPose=phase%1<.18?.18-phase%1:0;p.attackSerial=Math.floor(phase);p.moving=true;}
  for(let i=0;i<s.effects.length;i++){s.effects[i].ttl=.2+(Math.sin(phase*3+i)+1)*.4;}
  for(const ws of wss.clients)if(ws.ready&&ws.readyState===1){const p=ws.encoder.prepare(s);ws.send(JSON.stringify(p.frame));p.commit();}
},50);
let app;const errors=[],results={method:'Electron 1920x1080 content viewport, DPR=1; seeded fixture scenes delivered at 20Hz from loopback QA server. Renderer measurements exclude external Node fixture CPU. Fresh isolated profile, OS cache not flushed.',workload,source,executable:args.exe,node:process.version,cpu:os.cpus()[0].model,ramGiB:os.totalmem()/2**30,scenes:{}};
const memory=()=>app.evaluate(({app})=>app.getAppMetrics().map(m=>({type:m.type,pid:m.pid,workingSetKiB:m.memory.workingSetSize,privateKiB:m.memory.privateBytes}))).then(processes=>({workingSetMiB:processes.reduce((s,m)=>s+m.workingSetKiB,0)/1024,processes}));
async function sample(page,label,seconds=12){
  const r=await page.evaluate(ms=>new Promise(resolve=>{const gaps=[];let last=performance.now(),start=last;function f(now){gaps.push(now-last);last=now;if(now-start<ms)requestAnimationFrame(f);else{gaps.shift();const sorted=[...gaps].sort((a,b)=>a-b);resolve({durationMs:now-start,frames:gaps.length,averageFps:1000*gaps.length/gaps.reduce((a,b)=>a+b,0),p99FrameMs:sorted[Math.floor(sorted.length*.99)],worstFrameMs:sorted.at(-1),framesOver33ms:gaps.filter(x=>x>33.34).length,heapUsedMiB:performance.memory?.usedJSHeapSize/2**20,viewport:{width:innerWidth,height:innerHeight,dpr:devicePixelRatio},diagnostics:globalThis.seasonsPerformance?.snapshot?.()||null});}}requestAnimationFrame(f);}),seconds*1000);
  results.scenes[label]={...r,memory:await memory()};if(!args.noscreenshot)await page.screenshot({path:path.join(out,`${label}.png`)});console.log(label,JSON.stringify(results.scenes[label]));
}
try{
  const env={...process.env,SEASONS_QA_DATA:path.join(out,'isolated-profile')};delete env.ELECTRON_RUN_AS_NODE;
  const started=performance.now();app=await _electron.launch({executablePath:args.exe,args:['--force-device-scale-factor=1'],env,timeout:25000});
  if(args.noart)await app.context().route('**/*redrawn.png',route=>route.abort());
  if(args.notiles||args.nomusic)await app.context().route('**/app.js',async route=>{const response=await route.fetch();await route.fulfill({response,body:(await response.text()).replace('terrainTiles.draw(ctx,',args.notiles?'false&&terrainTiles.draw(ctx,':'terrainTiles.draw(ctx,').replace('enabled:musicOn',args.nomusic?'enabled:false':'enabled:musicOn')});});
  const launcher=await app.firstWindow();launcher.on('pageerror',e=>errors.push(String(e)));await launcher.getByRole('button',{name:'打开本机营地'}).waitFor();await launcher.waitForFunction(()=>!document.getElementById('play').disabled);
  results.windowCountBeforePlay=app.windows().length;if(results.windowCountBeforePlay!==1)throw new Error(`Expected one Electron window before play, found ${results.windowCountBeforePlay}`);
  results.launcherReadyMs=performance.now()-started;results.idleMemory=await memory();if(!args.noscreenshot)await launcher.screenshot({path:path.join(out,'launcher.png')});
  const gameStart=performance.now();await Promise.all([launcher.waitForURL(url=>url.startsWith('http://127.0.0.1:'),{timeout:15000}),launcher.getByRole('button',{name:'打开本机营地'}).click()]);const game=launcher;game.on('pageerror',e=>errors.push(String(e)));await game.locator('#create-btn').waitFor();await game.waitForFunction(()=>!document.getElementById('create-btn').disabled);await game.locator('#create-btn').click();await game.locator('#start-btn').click();await game.locator('#game-screen').waitFor({state:'visible'});await game.evaluate(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r))));results.firstGameMs=performance.now()-gameStart;
  results.windowCountAfterPlay=app.windows().length;if(results.windowCountAfterPlay!==1)throw new Error(`Expected launcher-to-game navigation in one Electron window, found ${results.windowCountAfterPlay}`);
  await app.evaluate(({BrowserWindow})=>{const windows=BrowserWindow.getAllWindows();if(windows.length!==1)throw new Error(`Expected exactly one Electron window, found ${windows.length}`);windows[0].setContentSize(1920,1080);windows[0].center();});
  await sample(game,'solo-camp',Number(args.seconds)||6);
  if(!args.quick){await game.goto(`http://127.0.0.1:${server.address().port}/`);await game.locator('#game-screen').waitFor({state:'visible'});
  await game.evaluate(()=>{localStorage.setItem('seasons-quality','full');document.getElementById('quality-mode').value='full';document.getElementById('quality-mode').dispatchEvent(new Event('change'));});
  await sample(game,'typical-full',Number(args.seconds)||12);mode='stress';await sample(game,'stress-full',Number(args.seconds)||12);
  await game.evaluate(()=>{document.getElementById('quality-mode').value='performance';document.getElementById('quality-mode').dispatchEvent(new Event('change'));});await sample(game,'stress-performance',Number(args.seconds)||10);
  }
  results.finalMemory=await memory();results.gpu=await app.evaluate(({app})=>app.getGPUFeatureStatus());results.gpuInfo=await app.evaluate(({app})=>app.getGPUInfo('complete'));results.errors=errors;
}catch(e){results.failure=String(e.stack||e);console.error(e);process.exitCode=1;}
finally{clearInterval(clock);for(const ws of wss.clients)ws.terminate();await new Promise(r=>wss.close(r));await new Promise(r=>server.close(r));if(app){try{await app.close();}catch{app.process().kill();}}fs.writeFileSync(path.join(out,'metrics.json'),JSON.stringify(results,null,2));}
