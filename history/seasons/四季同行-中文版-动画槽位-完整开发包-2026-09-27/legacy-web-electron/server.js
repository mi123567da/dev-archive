import {StateEncoder} from './public/state-codec.js';
import {inCamp} from './public/world.js';
import {SLOTS,PERMANENT_RULES,campAction,runeReward,upgradeStar,permanentAction,bankRunGold,money} from './campaign.js';
import {equipment,careerThreshold} from './content.js';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { WebSocketServer, WebSocket } from 'ws';
import { catalog, createGame, tick, setInput, choose, rerollChoices, snapshot, activateAbility, placeSignal, lockTarget } from './game.js';

const ROOT = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC = path.join(ROOT, 'public');
const APP_VERSION = JSON.parse(fs.readFileSync(path.join(ROOT,'package.json'),'utf8')).version;
const MIME = {'.mp3':'audio/mpeg','.ogg':'audio/ogg','.html':'text/html; charset=utf-8','.css':'text/css; charset=utf-8','.js':'text/javascript; charset=utf-8','.png':'image/png','.jpg':'image/jpeg','.webp':'image/webp','.svg':'image/svg+xml','.json':'application/json; charset=utf-8','.ico':'image/x-icon'};
const safeName = v => typeof v === 'string' ? v.trim().slice(0,16) || '旅人' : '旅人';
const character = v => ['shade','bloom','gale','blade'].includes(v)?v:'shade';
const hash = v => crypto.createHash('sha256').update(v).digest('hex');
export const NETWORK_LIMITS = Object.freeze({snapshotHz:20,maxBufferedBytes:64*1024,slowTimeoutMs:6000,hardBufferedBytes:1024*1024});

// A snapshot is disposable. Never place another obsolete world behind an unfinished send.
// Control messages remain ordered; a stalled connection reconnects to a fresh full state.
function canSendPacket(ws,{volatile=false,now=Date.now(),metrics}={}) {
  if(ws?.readyState!==WebSocket.OPEN)return false;
  if(ws.bufferedAmount>NETWORK_LIMITS.hardBufferedBytes){
    if(metrics)metrics.slowDisconnects++;
    ws.terminate();return false;
  }
  if(volatile&&(ws.snapshotInFlight||ws.bufferedAmount>0)){
    ws.snapshotBlockedAt??=now;
    if(metrics)metrics.skippedSnapshots++;
    if(now-ws.snapshotBlockedAt>=NETWORK_LIMITS.slowTimeoutMs){if(metrics)metrics.slowDisconnects++;ws.terminate();}
    return false;
  }
  // A completed local write is not proof that a tunneled browser received a frame.
  if(volatile&&ws.stateEncoder?.version===2&&ws.pendingStates?.size>=4){
    if(metrics)metrics.skippedSnapshots++;
    if(now-ws.pendingStates.values().next().value>=NETWORK_LIMITS.slowTimeoutMs){if(metrics)metrics.slowDisconnects++;ws.terminate();}
    return false;
  }
  return true;
}

export function sendPacket(ws,payload,{volatile=false,now=Date.now(),metrics}={}) {
  if(!canSendPacket(ws,{volatile,now,metrics}))return false;
  if(volatile){ws.snapshotInFlight=true;ws.snapshotBlockedAt=null;}
  try{
    ws.send(payload,{compress:true},error=>{
      if(volatile)ws.snapshotInFlight=false;
      if(error&&ws.readyState===WebSocket.OPEN)ws.terminate();
    });
    if(volatile&&metrics){metrics.statePackets++;metrics.stateBytes+=Buffer.byteLength(payload);}
    return true;
  }catch{if(volatile)ws.snapshotInFlight=false;ws.terminate();return false;}
}

export function createService(options = {}) {
  const dataFile = options.dataFile || path.join(ROOT,'data','profiles.json');
  const runtimeFile = options.runtimeFile || path.join(ROOT,'data','runtime.json');
  const downloadFile = options.downloadFile ? path.resolve(options.downloadFile) : null;
  fs.mkdirSync(path.dirname(dataFile), {recursive:true});
  let profiles = {};
  if (fs.existsSync(dataFile)) {
    // Never silently replace a damaged save file.
    profiles = JSON.parse(fs.readFileSync(dataFile,'utf8'));
    if (!profiles || Array.isArray(profiles) || typeof profiles !== 'object') throw new Error('存档格式异常，请保留 data 文件夹并检查 profiles.json');
  }
  for(const p of Object.values(profiles)){
    p.runes=Number.isFinite(p.runes)?Math.max(0,Math.floor(p.runes)):0;p.stars||={};
    p.coins=Number.isFinite(p.coins)?Math.max(0,money(p.coins)):0;
    p.experience=Number.isFinite(p.experience)?Math.max(0,Math.floor(p.experience)):0;
    p.permanentGear=Object.fromEntries(Object.entries(p.permanentGear||{}).filter(([slot,season])=>SLOTS.some(item=>item.id===slot)&&['spring','summer','autumn','winter'].includes(season)));
    p.recoveryTraining=Math.max(0,Math.min(3,Math.floor(Number(p.recoveryTraining)||0)));
    p.owned=Array.isArray(p.owned)?[...new Set(p.owned.filter(id=>equipment.some(e=>e.id===id)))]:[];
    p.equipped=Object.fromEntries(Object.entries(p.equipped||{}).filter(([slot,id])=>p.owned.includes(id)&&equipment.some(e=>e.id===id&&e.slot===slot)));
  }
  const rooms = new Map(), clients = new Map();
  const networkMetrics={snapshotsBuilt:0,statePackets:0,stateBytes:0,skippedSnapshots:0,slowDisconnects:0,inputMessages:0,staleInputs:0};
  function persist() {
    const temp = dataFile + '.tmp';
    fs.writeFileSync(temp, JSON.stringify(profiles,null,2));
    fs.renameSync(temp,dataFile);
  }
  const publicProfile = p => ({runes:p.runes||0,stars:p.stars||{},name:p.name,coins:p.coins||0,level:p.level,unlockedStage:p.unlockedStage,experience:p.experience||0,nextExperience:careerThreshold(p.level),owned:p.owned||[],equipped:p.equipped||{},permanentGear:p.permanentGear||{},recoveryTraining:p.recoveryTraining||0});
  function send(ws,m,volatile=false){
    if(!canSendPacket(ws,{volatile,metrics:networkMetrics}))return false;
    if(m.type==='state'&&ws?.stateEncoder){
      if(ws.stateEncoder.version===2)ws.pendingStates||=new Map();
      const prepared=ws.stateEncoder.prepare(m.state);
      if(ws.stateEncoder.version===2)prepared.frame.deliveryId=(ws.deliveryId||0)+1;
      const sent=sendPacket(ws,JSON.stringify(prepared.frame),{volatile,metrics:networkMetrics});
      if(sent){prepared.commit();if(prepared.frame.deliveryId){ws.deliveryId=prepared.frame.deliveryId;ws.pendingStates.set(ws.deliveryId,Date.now());}}return sent;
    }
    return sendPacket(ws,JSON.stringify(m),{volatile,metrics:networkMetrics});
  }
  const err = (ws,message) => send(ws,{type:'error',message});
  const getRoom = ws => rooms.get(ws.roomCode);
  const connected = id => clients.get(id)?.readyState === WebSocket.OPEN;
  function wireRoom(r) { return {code:r.code,hostId:r.hostId,stage:r.stage,difficulty:r.difficulty,status:r.status,players:r.players.map(p=>({id:p.id,name:profiles[p.id].name,character:p.character,ready:p.ready,connected:connected(p.id)}))}; }
  function broadcast(r,m,volatile=false) {for(const p of r.players)send(clients.get(p.id),m,volatile);}
  function broadcastState(r,volatile=false) {
    // Screen receivers before snapshot() allocates the world. Rejected opportunities
    // must not advance a client's encoder baseline or delivery acknowledgement window.
    const receivers=[];
    for(const player of r.players){
      const ws=clients.get(player.id);
      if(canSendPacket(ws,{volatile,metrics:networkMetrics}))receivers.push(ws);
    }
    if(!receivers.length)return;
    const message={type:'state',state:stateFor(r)};
    for(const ws of receivers)send(ws,message,volatile);
  }
  function updateRoom(r) { broadcast(r,{type:'room',room:wireRoom(r)}); }
  function clearInputs(r) {
    if(!r.game)return;
    for(const p of r.game.players){setInput(r.game,p.id,{x:0,y:0,dash:false});p.dashQueued=false;p.networkInputAge=0;}
  }
  function stateFor(r) {
    const s = snapshot(r.game);
    networkMetrics.snapshotsBuilt++;r.lastSnapshotAt=performance.now();
    s.net={tick:r.netTick||0,snapshotId:r.snapshotId=(r.snapshotId||0)+1,serverTime:Date.now(),snapshotHz:NETWORK_LIMITS.snapshotHz};
    for(const p of s.players){const source=r.game.players.find(player=>player.id===p.id);p.inputAck=source.networkInputSeq??null;p.inputAgeMs=Math.round((source.networkInputAge||0)*1000);}
    s.pausedBy=r.status==='playing'?r.players.filter(p=>r.pausedBy.has(p.id)).map(p=>({id:p.id,name:profiles[p.id].name})):[];
    s.shoppingBy=[...(r.shoppingBy||[])];s.shopReady=r.game.players.every(p=>!p.dead&&inCamp(p))&&r.players.every(p=>connected(p.id));
    s.shopCooldowns=Object.fromEntries(r.players.map(p=>[p.id,Math.max(0,Math.ceil(((r.shopCooldowns?.get(p.id)||0)-Date.now())/1000))]));
    s.shopIdleLeft=Object.fromEntries(s.shoppingBy.map(id=>[id,Math.max(0,Math.ceil((30000-(Date.now()-(r.shopActivity?.get(id)||0)))/1000))]));
    s.pauseReason=r.status!=='playing'?null:r.disconnectedAt?'disconnected':s.shoppingBy.length?'shop':s.pausedBy.length?'manual':s.paused?'choices':r.game.players.some(p=>!p.dead&&inCamp(p))?'camp':null;
    s.paused=s.pauseReason!==null;
    if(s.pauseReason==='disconnected')s.notice='队友正在重新连接，战斗已暂停（最多等待 90 秒）';
    else if(s.pauseReason==='shop')s.notice='营地交易中 · 战斗与计时已暂停，所有人关闭商店后继续';
    else if(s.pauseReason==='manual')s.notice=s.pausedBy.map(p=>p.name).join('、')+' 暂停了冒险，等待继续';
    else if(s.pauseReason==='camp')s.notice='踏入营地内圈 · 全场时间停止，离开后继续';
    return s;
  }
  function finish(r,aborted=false) {
    if (r.settled) return;
    const victory = !aborted && r.game.status === 'victory';
    const earned = Math.max(0,money(aborted ? (r.game.coins || 0)*0.5 : r.game.reward || 0));
    const runes=runeReward(r.game,victory,aborted);
    const experience=Math.max(0,Math.floor(r.game.time/8+r.game.kills/20)+(victory?100:0));
    // Stage unlock is independent of difficulty; permanent levels are capped at 30.
    const bankedByPlayer={},bankRate=aborted?PERMANENT_RULES.abandonBankRate:1;
    for (const p of r.players) {
      const saved=profiles[p.id],runPlayer=r.game.players.find(player=>player.id===p.id);
      bankedByPlayer[p.id]=bankRunGold(saved,runPlayer,bankRate);
      saved.runes=(saved.runes||0)+runes;
      saved.experience=(saved.experience||0)+experience;
      while(saved.level<30&&saved.experience>=careerThreshold(saved.level)){saved.experience-=careerThreshold(saved.level);saved.level++;}
      if(saved.level>=30)saved.experience=0;
      profiles[p.id].unlockedStage=0;
    }
    persist();
    r.settled=true;r.status='ended';r.endedAt=Date.now();r.bankedByPlayer=bankedByPlayer;
    r.result={victory,runes,bossKills:r.game.bossKills||0,coins:earned,experience,stage:r.stage,kills:r.game.kills||0,time:r.game.time||0,settlement:aborted?'abandoned':victory?'victory':'defeat',bankRate};
    broadcastState(r);
    updateRoom(r);
    for(const p of r.players) send(clients.get(p.id),{type:'result',result:{...r.result,bankedCoins:bankedByPlayer[p.id]||0},profile:publicProfile(profiles[p.id])});
  }
  function leave(ws,explicit=true) {
    const r=getRoom(ws);
    if (!r) {ws.roomCode=null;if(explicit) send(ws,{type:'left'});return;}
    if(r.status==='playing') { r.game.status='defeat';finish(r,true); }
    r.players=r.players.filter(p=>p.id!==ws.playerId);
    r.pausedBy.delete(ws.playerId);
    if(r.players.every(p=>connected(p.id)))r.disconnectedAt=0;
    ws.roomCode=null;
    if(!r.players.length) rooms.delete(r.code);
    else {if(r.hostId===ws.playerId) r.hostId=r.players[0].id;updateRoom(r);}
    if(explicit) send(ws,{type:'left'});
  }
  const server=http.createServer((req,res)=>{
    res.setHeader('X-Content-Type-Options','nosniff');
    res.setHeader('Referrer-Policy','same-origin');
    res.setHeader('Content-Security-Policy',"default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; script-src 'self'; connect-src 'self' ws: wss:; font-src 'self'; frame-ancestors 'self'");
    if(req.method!=='GET' && req.method!=='HEAD') {res.writeHead(405);return res.end();}
    let pathname;
    try {pathname=decodeURIComponent(new URL(req.url,'http://local').pathname);} catch {res.writeHead(400);return res.end();}
    if(pathname==='/api/health') {res.setHeader('Content-Type','application/json');res.setHeader('Cache-Control','no-store');return res.end(JSON.stringify({ok:true,game:'seasons-together',version:APP_VERSION}));}
    if(pathname==='/download'){
      if(!downloadFile){res.writeHead(404);return res.end('Not found');}
      return fs.stat(downloadFile,(error,stat)=>{
        if(error||!stat.isFile()){res.writeHead(404);return res.end('Not found');}
        res.setHeader('Content-Type','application/zip');res.setHeader('Content-Length',stat.size);
        res.setHeader('Content-Disposition',`attachment; filename="SeasonsTogether.zip"; filename*=UTF-8''${encodeURIComponent(path.basename(downloadFile))}`);
        res.setHeader('Cache-Control','no-store');
        if(req.method==='HEAD')return res.end();
        const stream=fs.createReadStream(downloadFile);stream.on('error',()=>res.destroy());stream.pipe(res);
      });
    }
    if(pathname==='/api/info') {
      let publicUrl='';
      try { const info=JSON.parse(fs.readFileSync(runtimeFile,'utf8'));if(Number.isInteger(info.pid) && Date.now()-info.updatedAt<86400000) {process.kill(info.pid,0);publicUrl=/^https:\/\/[a-z0-9-]+\.trycloudflare\.com$/.test(info.publicUrl)?info.publicUrl:'';} }catch{}
      let downloadAvailable=false;try{downloadAvailable=!!downloadFile&&fs.statSync(downloadFile).isFile();}catch{}
      res.setHeader('Content-Type','application/json');res.setHeader('Cache-Control','no-store');return res.end(JSON.stringify({publicUrl,downloadAvailable}));
    }
    const file=path.resolve(PUBLIC,'.'+(pathname==='/'?'/index.html':pathname));
    if(!file.startsWith(PUBLIC+path.sep) || !MIME[path.extname(file).toLowerCase()]) {res.writeHead(404);return res.end('Not found');}
    fs.stat(file,(error,stat)=>{
      if(error||!stat.isFile()){res.writeHead(404);return res.end('Not found');}
      res.setHeader('Content-Type',MIME[path.extname(file).toLowerCase()]);
      res.setHeader('Cache-Control',pathname.startsWith('/assets/')?'public, max-age=3600':'no-cache');
      res.setHeader('Content-Length',stat.size);
      if(req.method==='HEAD')return res.end();
      const stream=fs.createReadStream(file);stream.on('error',()=>res.destroy());stream.pipe(res);
    });
  });
  const wss=new WebSocketServer({noServer:true,maxPayload:4096,perMessageDeflate:{threshold:1024,serverNoContextTakeover:true,clientNoContextTakeover:true,concurrencyLimit:2,serverMaxWindowBits:12,zlibDeflateOptions:{level:1}}});
  server.on('upgrade',(req,socket,head)=>{
    if(req.url!=='/ws'||wss.clients.size>=100) return socket.destroy();
    // A public tunnel preserves the Host header. Reject cross-site WebSocket requests.
    if(req.headers.origin) {
      try {if(new URL(req.headers.origin).host!==req.headers.host)return socket.destroy();}catch{return socket.destroy();}
    }
    wss.handleUpgrade(req,socket,head,ws=>wss.emit('connection',ws,req));
  });
  wss.on('connection',ws=>{
    ws.alive=true;ws.started=Date.now();ws.messageCount=0;ws.windowAt=Date.now();ws.inputWindowAt=Date.now();ws.inputCount=0;ws.lastInputSeq=-1;
    ws.on('pong',()=>{ws.alive=true;});
    ws.on('error',()=>{});
    ws.on('message',raw=>{
      try {
        if(Date.now()-ws.windowAt>10000){ws.windowAt=Date.now();ws.messageCount=0;}
        let m;try{m=JSON.parse(raw);}catch{return err(ws,'消息格式不正确');}
        if(!m||typeof m!=='object')return;
        if(m.type==='input'){if(Date.now()-ws.inputWindowAt>=1000){ws.inputWindowAt=Date.now();ws.inputCount=0;}if(++ws.inputCount>120)return;}
        else if(++ws.messageCount>700)return ws.close(1008,'请求过快');
        if(m.type==='hello') {
          if(ws.playerId)return err(ws,'已经连接，请刷新后恢复存档');
          let token=typeof m.token==='string'&&/^[a-f0-9]{48}$/.test(m.token)?m.token:null;
          if(token&&!profiles[hash(token)]) return err(ws,'存档码无效或不属于这台游戏服务器。请检查存档码，或清除后开始新旅程。');
          token ||= crypto.randomBytes(24).toString('hex');
          const id=hash(token);
          if(!profiles[id]) {profiles[id]={name:safeName(m.name),coins:0,level:1,unlockedStage:0,experience:0,owned:[],equipped:{},permanentGear:{},recoveryTraining:0};persist();}
          const old=clients.get(id);if(old){old.superseded=true;old.close(4000,'存档已在另一窗口打开');}
          ws.playerId=id;if(['delta-v1','delta-v2'].includes(m.stateProtocol))ws.stateEncoder=new StateEncoder({version:m.stateProtocol==='delta-v2'?2:1});clients.set(id,ws);
          send(ws,{type:'welcome',token,playerId:id,profile:publicProfile(profiles[id]),catalog});
          for(const r of rooms.values())if(r.players.some(p=>p.id===id)) {
            ws.roomCode=r.code;
            const player=r.game?.players.find(p=>p.id===id);
            if(player){setInput(r.game,id,{x:0,y:0,dash:false});player.dashQueued=false;player.networkInputSeq=null;player.networkInputAge=0;}
            if(r.players.every(p=>connected(p.id)))r.disconnectedAt=0;
            updateRoom(r);if(r.game)send(ws,{type:'state',state:stateFor(r)});
            if(r.result)send(ws,{type:'result',result:{...r.result,bankedCoins:r.bankedByPlayer?.[id]||0},profile:publicProfile(profiles[id])});
            break;
          }
          return;
        }
        if(!ws.playerId)return err(ws,'请先连接旅人存档');
        if(clients.get(ws.playerId)!==ws)return;
        const p=profiles[ws.playerId],r=getRoom(ws);
        if(m.type==='stateAck'){
          if(Number.isSafeInteger(m.deliveryId)&&ws.pendingStates?.has(m.deliveryId))for(const id of ws.pendingStates.keys())if(id<=m.deliveryId)ws.pendingStates.delete(id);
          return;
        }
        if(m.type==='ping')return send(ws,{type:'pong',sent:m.sent});
        if(m.type==='rename') {p.name=safeName(m.name);persist();send(ws,{type:'profile',profile:publicProfile(p)});if(r)updateRoom(r);return;}
        if(m.type==='unlock') {if(!process.env.SEASONS_DEV_CODE || String(m.password)!==process.env.SEASONS_DEV_CODE)return err(ws,'开发者密码错误');p.unlockedStage=0;persist();send(ws,{type:'profile',profile:publicProfile(p)});return;}
        if(m.type==='starUpgrade'){
          if(r)return err(ws,'请结束冒险并离开房间后培养角色');
          const error=upgradeStar(p,m.character);if(error)return err(ws,error);
          persist();send(ws,{type:'profile',profile:publicProfile(p)});return;
        }
        if(m.type==='permanent'){
          if(r)return err(ws,'请结束冒险并离开房间后使用永久商店');
          const error=permanentAction(p,m);if(error)return err(ws,error);
          persist();send(ws,{type:'profile',profile:publicProfile(p)});return;
        }
        if(['upgrade','buy','equip'].includes(m.type))return err(ws,'局外商店已关闭；请在局内中央营地购买装备，局外使用铭文升星');
        if(m.type==='stateResync'){if(ws.stateEncoder&&r?.game){ws.stateEncoder.reset();send(ws,{type:'state',state:stateFor(r)});}return;}
        if(m.type==='campVisit'){
          if(!r?.game||r.status!=='playing'||typeof m.open!=='boolean')return err(ws,'请先开始冒险');
          r.shoppingBy||=new Set();
          r.shopActivity||=new Map();r.shopCooldowns||=new Map();
          if(m.open){
            if((r.shopCooldowns.get(ws.playerId)||0)>Date.now())return err(ws,'商店休息中，请等待20秒冷却结束');
            if(r.shoppingBy.has(ws.playerId))return; // Reopening cannot reset inactivity.
            if(!r.game.players.every(p=>!p.dead&&inCamp(p))||!r.players.every(p=>connected(p.id)))return err(ws,'需要所有旅人存活并回到中央营地后才能打开商店');
            if(r.game.players.some(p=>p.choices.length))return err(ws,'请先选择升级');
            r.shoppingBy.add(ws.playerId);
            r.shopActivity.set(ws.playerId,Date.now());
          }else r.shoppingBy.delete(ws.playerId);
          clearInputs(r);broadcastState(r);return;
        }
        if(m.type==='camp'){
          if(!r?.game||r.status!=='playing')return err(ws,'请先开始冒险');
          if(!r.game.players.every(p=>!p.dead&&inCamp(p)))return err(ws,'需要所有旅人存活并回到地图中央营地才能交易');
          if(r.disconnectedAt||!r.shoppingBy?.has(ws.playerId))return err(ws,'请先打开营地商店');
          const error=campAction(r.game,ws.playerId,m);if(error)return err(ws,error);
          r.shopActivity.set(ws.playerId,Date.now());
          send(ws,{type:'campResult',message:'营地操作完成'});broadcastState(r);return;
        }
        if(m.type==='create') {
          if(r)return err(ws,'请先离开当前房间');
          if(rooms.size>=40)return err(ws,'营地暂时已满，请稍后再试');
          const stage=Number(m.stage);if(!Number.isInteger(stage)||stage!==0)return err(ws,'这一关尚未解锁');
          if(!catalog.difficulties.some(d=>d.id===m.difficulty))return err(ws,'请选择有效难度');
          let code;do{code=crypto.randomBytes(4).toString('hex').slice(0,6).toUpperCase();}while(rooms.has(code));
          const room={code,hostId:ws.playerId,stage,difficulty:m.difficulty,status:'lobby',players:[{id:ws.playerId,character:character(m.character),ready:false}],createdAt:Date.now(),disconnectedAt:0,pausedBy:new Set()};
          rooms.set(code,room);ws.roomCode=code;updateRoom(room);return;
        }
        if(m.type==='join') {
          if(r)return err(ws,'请先离开当前房间');
          const target=rooms.get(String(m.code||'').trim().toUpperCase());
          if(!target)return err(ws,'没有找到这个房间，请核对房间码');
          if(target.status!=='lobby')return err(ws,'这个房间已经出发，请等待下一局');
          if(target.players.length>=2)return err(ws,'这个房间已有两名旅人');
          // Joining a friend is allowed even when their selected stage is ahead of yours.
          target.players.push({id:ws.playerId,character:character(m.character),ready:false});ws.roomCode=target.code;updateRoom(target);return;
        }
        if(m.type==='leave')return leave(ws);
        if(!r)return err(ws,'请先创建或加入房间');
        if(m.type==='ready') {if(r.status!=='lobby')return;const member=r.players.find(x=>x.id===ws.playerId);member.ready=!!m.ready;updateRoom(r);return;}
        if(m.type==='start') {
          if(r.status!=='lobby'||r.hostId!==ws.playerId)return err(ws,'只有房主可以开始冒险');
          if(r.players.some(x=>!connected(x.id)))return err(ws,'请等待队友重新连接');
          if(r.players.length===2&&r.players.some(x=>!x.ready))return err(ws,'两位旅人都准备好后才能开始');
          r.game=createGame({stage:r.stage,difficulty:r.difficulty,players:r.players.map(x=>({id:x.id,name:profiles[x.id].name,character:x.character,metaLevel:1,stars:profiles[x.id].stars?.[x.character]||0,equipment:[],permanentGear:profiles[x.id].permanentGear||{},recoveryTraining:profiles[x.id].recoveryTraining||0}))});
          r.shoppingBy=new Set();r.shopActivity=new Map();r.shopCooldowns=new Map();for(const member of r.players)clients.get(member.id)?.stateEncoder?.reset();r.status='playing';r.netTick=0;r.snapshotId=0;updateRoom(r);broadcastState(r);return;
        }
        if(m.type==='continue') {
          if(r.status!=='ended'||!r.settled||!r.result)return err(ws,'请等待本局结算后再继续');
          if(r.hostId!==ws.playerId)return err(ws,'只有房主可以继续冒险');
          if(typeof m.next!=='boolean')return err(ws,'请选择重试本关或前往下一关');
          if(r.players.some(x=>!connected(x.id)))return err(ws,'请等待队友重新连接');
          if(m.next) {
            if(!r.result.victory)return err(ws,'通关后才能前往下一关');
            if(!catalog.stages[r.stage+1])return err(ws,'已经完成最后一关');
            if(r.stage+1>p.unlockedStage)return err(ws,'下一关尚未解锁');
            r.stage++;
          }
          r.status='lobby';r.disconnectedAt=0;r.pausedBy.clear();r.shoppingBy?.clear();
          delete r.game;delete r.result;delete r.settled;delete r.endedAt;
          for(const member of r.players)member.ready=false;
          updateRoom(r);return;
        }
        if(m.type==='abandon') {
          if(r.status!=='playing'||r.game.status!=='playing')return err(ws,'只有冒险进行中才能结束本局');
          r.game.status='defeat';finish(r,true);return;
        }
        if(m.type==='pause') {
          if(r.status!=='playing'||r.game.status!=='playing')return err(ws,'冒险开始后才能暂停');
          if(typeof m.paused!=='boolean')return err(ws,'暂停状态不正确');
          if(m.paused)r.pausedBy.add(ws.playerId);else r.pausedBy.delete(ws.playerId);
          clearInputs(r);broadcastState(r);return;
        }
        if(r.status!=='playing')return;
        if(m.type==='input') {
          if(r.disconnectedAt||r.shoppingBy?.size||r.pausedBy.size||r.game.players.some(p=>p.choices.length))return;
          if(!Number.isFinite(m.x)||!Number.isFinite(m.y))return;
          if(m.seq!==undefined&&(!Number.isSafeInteger(m.seq)||m.seq<0||m.seq<=ws.lastInputSeq)){networkMetrics.staleInputs++;return;}
          if(m.seq===undefined&&ws.lastInputSeq>=0){networkMetrics.staleInputs++;return;}
          setInput(r.game,ws.playerId,{x:Math.max(-1,Math.min(1,m.x)),y:Math.max(-1,Math.min(1,m.y)),dash:m.dash===true,attack:m.attack===true,aimX:m.aimX,aimY:m.aimY});
          const player=r.game.players.find(p=>p.id===ws.playerId);
          if(m.seq!==undefined){ws.lastInputSeq=m.seq;player.networkInputSeq=m.seq;player.networkInputAge=0;}
          ws.lastInputAt=Date.now();networkMetrics.inputMessages++;return;
        }
        if(m.type==='ability'){
          const slot=m.slot===undefined?'primary':m.slot;
          if(!['primary','secondary','utility'].includes(slot))return err(ws,'请选择有效的角色技能');
          if(!r.disconnectedAt&&!r.pausedBy.size&&!r.shoppingBy?.size&&activateAbility(r.game,ws.playerId,slot))broadcastState(r);
          return;
        }
        if(m.type==='signal'){
          if(!r.disconnectedAt&&!r.pausedBy.size&&!r.shoppingBy?.size&&placeSignal(r.game,ws.playerId,m.x,m.y))broadcastState(r);
          return;
        }
        if(m.type==='target'){
          if(!r.disconnectedAt&&!r.pausedBy.size&&!r.shoppingBy?.size&&lockTarget(r.game,ws.playerId,typeof m.targetId==='string'?m.targetId:null))broadcastState(r);
          return;
        }
        if(m.type==='choose') {if(!choose(r.game,ws.playerId,String(m.choiceId),Date.now()))err(ws,'强化卡出现后需等待2秒才能选择，或这个强化已失效');broadcastState(r);}
        if(m.type==='rerollChoice'){const error=rerollChoices(r.game,ws.playerId,Date.now());if(error)return err(ws,error);broadcastState(r);return;}
      } catch(error) {console.error('处理消息失败:',error.message);err(ws,'操作未完成，请重试；你的已有存档已保留。');}
    });
    ws.on('close',()=>{
      if(ws.superseded||clients.get(ws.playerId)!==ws)return;
      clients.delete(ws.playerId);
      const r=getRoom(ws);if(r){r.shoppingBy?.delete(ws.playerId);if(!r.disconnectedAt)r.disconnectedAt=Date.now();clearInputs(r);updateRoom(r);if(r.game)broadcastState(r);}
    });
  });
  let previous=performance.now(),nextTick=previous+1000/30;
  const interval=setInterval(()=>{
    const now=performance.now();if(now<nextTick)return;do{nextTick+=1000/30;}while(nextTick<=now);const dt=Math.min(0.1,(now-previous)/1000);previous=now;
    for(const r of rooms.values()) {
      try{
        if(r.status==='playing') {
          for(const id of r.shoppingBy||[]){
            if(Date.now()-(r.shopActivity?.get(id)||0)>=30000){
              r.shoppingBy.delete(id);r.shopCooldowns.set(id,Date.now()+20000);clearInputs(r);
              send(clients.get(id),{type:'campEjected',message:'30秒未交易，已退出商店；20秒后可再次进入。'});
              broadcastState(r);
            }
          }
          if(r.game.status!=='playing')finish(r);
          else if(r.disconnectedAt&&Date.now()-r.disconnectedAt>90000){r.game.status='defeat';finish(r,true);}
          else if(!r.disconnectedAt&&!r.pausedBy.size&&!r.shoppingBy?.size){
            // Old input must not keep a character walking when upstream traffic stalls.
            for(const player of r.game.players){const ws=clients.get(player.id);if(ws?.lastInputAt&&Date.now()-ws.lastInputAt>1000){setInput(r.game,player.id,{x:0,y:0,dash:false});player.dashQueued=false;player.networkInputSeq=null;player.networkInputAge=0;}}
            const before=r.game.elapsed;tick(r.game,dt);const advanced=r.game.elapsed-before;
            if(advanced>0){r.netTick=(r.netTick||0)+1;for(const player of r.game.players)player.networkInputAge=(player.networkInputAge||0)+advanced;}
            if(r.game.players.some(player=>player.choices.length))clearInputs(r);
            if(r.game.status!=='playing')finish(r);
          }
          const hardPaused=r.disconnectedAt||r.pausedBy.size||r.shoppingBy?.size||r.game.players.some(p=>p.choices.length);
          const campPaused=!hardPaused&&r.game.players.some(p=>!p.dead&&inCamp(p));
          const paused=hardPaused||campPaused;
          // Keep 30 Hz simulation; send compact snapshots at 20 Hz and paused keepalives at 1 Hz.
          if(r.status==='playing'&&(!!paused!==r.wasPaused||(now>=(r.nextSnapshotAt||0)))){
            broadcastState(r,!!paused===r.wasPaused);
            const step=hardPaused?1000:1000/NETWORK_LIMITS.snapshotHz;
            let deadline=!!paused!==r.wasPaused?now:r.nextSnapshotAt||now;
            do{deadline+=step;}while(deadline<=now);r.nextSnapshotAt=deadline;
          }
          r.wasPaused=!!paused;
        }
        if(r.status!=='playing'&&r.players.every(p=>!clients.has(p.id))&&Date.now()-(r.endedAt||r.disconnectedAt||r.createdAt)>120000)rooms.delete(r.code);
      }catch(error){console.error('战斗错误:',error);r.game.status='defeat';finish(r,true);}
    }
  },8);
  const heartbeat=setInterval(()=>{
    for(const ws of wss.clients){if(!ws.alive||(!ws.playerId&&Date.now()-ws.started>10000)){ws.terminate();continue;}ws.alive=false;ws.ping();}
  },10000);
  return {server,rooms,profiles,networkMetrics,listen(port=options.port??3210,host=options.host??'127.0.0.1'){return new Promise((resolve,reject)=>{server.once('error',reject);server.listen(port,host,()=>{server.removeListener('error',reject);resolve(server.address());});});},async close(){clearInterval(interval);clearInterval(heartbeat);for(const ws of wss.clients)ws.terminate();await new Promise(resolve=>wss.close(resolve));await new Promise(resolve=>server.close(resolve));}};
}

if(process.argv[1]&&pathToFileURL(path.resolve(process.argv[1])).href===import.meta.url){
  try{const service=createService();const address=await service.listen(Number(process.env.PORT)||3210,process.env.HOST||'127.0.0.1');console.log(`四季同行已启动：http://localhost:${address.port}`);console.log('保持此窗口运行。互联网联机请双击“互联网联机.cmd”。');const stop=async()=>{await service.close();process.exit(0);};process.on('SIGINT',stop);process.on('SIGTERM',stop);}catch(e){console.error(e.code==='EADDRINUSE'?'游戏端口已使用：请打开 http://localhost:3210 或关闭原来的启动窗口。':e.message);process.exitCode=1;}
}
