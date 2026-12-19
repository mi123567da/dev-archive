import {StateEncoder} from './public/state-codec.js';
import {inCamp} from './public/world.js';
import {SLOTS,PERMANENT_RULES,campAction,buySeasonSet,reforgeAllEquipment,runeReward,upgradeStar,permanentAction,bankRunGold,money} from './campaign.js';
import {equipment,careerThreshold,characters} from './content.js';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { WebSocketServer, WebSocket } from 'ws';
import { RUN_PRESETS, catalog, createGame, tick, setInput, choose, rerollChoices, snapshot, activateAbility, placeSignal, lockTarget, directorAction } from './game.js';

const ROOT = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC = path.join(ROOT, 'public');
const PKG = JSON.parse(fs.readFileSync(path.join(ROOT,'package.json'),'utf8'));
const APP_VERSION = PKG.version;
// Some Windows configurations allocate ephemeral ports in the 1024–15000 range.
// Reject ports that a browser and the bundled Node fetch refuse for HTTP.
const RESERVED_HTTP_PORTS = new Set([
  1,7,9,11,13,15,17,19,20,21,22,23,25,37,42,43,53,69,77,79,87,95,101,102,103,104,
  109,110,111,113,115,117,119,123,135,137,139,143,161,179,389,427,465,512,513,514,
  515,526,530,531,532,540,548,554,556,563,587,601,636,989,990,993,995,1719,1720,
  1723,2049,3659,4045,4190,5060,5061,6000,6566,6665,6666,6667,6668,6669,6679,6697,10080
]);
async function listenForBrowser(server,port,host){
  const blocked=()=>Object.assign(new Error('此端口无法供浏览器打开游戏，请换用其他端口。'),{code:'EBROWSERPORT'});
  if(RESERVED_HTTP_PORTS.has(Number(port)))throw blocked();
  for(let attempt=0;attempt<16;attempt++){
    const addr=await new Promise((resolve,reject)=>{
      const ready=()=>{server.off('error',failed);resolve(server.address());};
      const failed=error=>{server.off('listening',ready);server.off('error',failed);reject(error);};
      server.once('error',failed);
      server.once('listening',ready);
      try{server.listen(port,host);}catch(error){failed(error);}
    });
    if(!RESERVED_HTTP_PORTS.has(addr.port))return addr;
    await new Promise((resolve,reject)=>server.close(error=>error?reject(error):resolve()));
    if(Number(port)!==0)throw blocked();
  }
  throw blocked();
}
const MIME = {'.mp3':'audio/mpeg','.ogg':'audio/ogg','.html':'text/html; charset=utf-8','.css':'text/css; charset=utf-8','.js':'text/javascript; charset=utf-8','.png':'image/png','.jpg':'image/jpeg','.webp':'image/webp','.svg':'image/svg+xml','.json':'application/json; charset=utf-8','.ico':'image/x-icon'};
const safeName = v => typeof v === 'string' ? v.trim().slice(0,16) || '玩家' : '玩家';
// 演示版干净首次进入的默认昵称，和前端 DEMO_DEFAULT_NAME 保持同一个值：
// 课堂演示里不该冒出"玩家"这种正式版兜底名。
const DEMO_DEFAULT_NAME = '旅人甲';
const defaultProfileName = (v, demo) => (typeof v === 'string' && v.trim() ? safeName(v) : demo ? DEMO_DEFAULT_NAME : '玩家');
const character = v => ['shade','bloom','gale','blade'].includes(v)?v:'shade';
const defaultCompanionFor = ch => ch === 'bloom' ? 'shade' : 'bloom';
const hash = v => crypto.createHash('sha256').update(v).digest('hex');
const STAGE_DIRECTOR_ACTIONS = new Set(['teleportSeason','grantLevel','equipSeasonSet','summonSeasonBoss','triggerCoopCombo','toggleGod','showcaseVictory']);
const DEV_DIRECTOR_ACTIONS = new Set(['addGold','advanceTime','spawnWave','healFull']);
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

const RECONNECT_MS = 90_000;
function reconnectMs(r, now) {
  return Math.max(0, RECONNECT_MS - Math.max(0, now - r.disconnectedAt));
}

export function createService(options = {}) {
  const dataFile = options.dataFile || path.join(ROOT,'data','profiles.json');
  const runtimeFile = options.runtimeFile || path.join(ROOT,'data','runtime.json');
  const downloadFile = options.downloadFile ? path.resolve(options.downloadFile) : null;
  const rawBuild = String(options.buildMode || process.env.SEASONS_BUILD || PKG.seasonsBuild || 'dev').toLowerCase();
  const buildMode = rawBuild === 'demo' ? 'demo' : 'dev';
  const directorToken = typeof options.directorToken === 'string' && options.directorToken ? options.directorToken : null;
  // 演示版（demo）= 真·零存档污染：档案模块完全走内存。
  // 绝不创建目录、绝不写 profiles.json、绝不产生 .tmp；旧档若存在只按只读副本载入。
  const memoryOnlyData = buildMode === 'demo';
  if (!memoryOnlyData) fs.mkdirSync(path.dirname(dataFile), {recursive:true});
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
  function persistData(targetProfiles = profiles) {
    // demo：写盘整体短路，返回 true 让调用方以为"已持久化"，实际零磁盘写入。
    if (memoryOnlyData) return true;
    const temp = dataFile + '.tmp';
    // 开发版仍走"临时文件 + 原子 rename"，中途断电不会留下半截存档。
    fs.mkdirSync(path.dirname(dataFile), {recursive:true});
    fs.writeFileSync(temp, JSON.stringify(targetProfiles,null,2));
    fs.renameSync(temp,dataFile);
    return true;
  }
  function persist() {
    persistData(profiles);
  }
  function isValidDirectorToken(candidate) {
    if (!directorToken || typeof candidate !== 'string' || candidate.length !== directorToken.length) return false;
    try {
      return crypto.timingSafeEqual(Buffer.from(candidate), Buffer.from(directorToken));
    } catch {
      return false;
    }
  }
  const humanGamePlayers = r => {
    const list = (r?.game?.players || []).filter(p => !p.isBot);
    return list.length ? list : (r?.game?.players || []);
  };
  const publicProfile = p => ({runes:p.runes||0,stars:p.stars||{},name:p.name,coins:p.coins||0,level:p.level,unlockedStage:p.unlockedStage,experience:p.experience||0,nextExperience:careerThreshold(p.level),owned:p.owned||[],equipped:p.equipped||{},permanentGear:p.permanentGear||{},recoveryTraining:p.recoveryTraining||0});
  function send(ws,m,volatile=false){
    if(!canSendPacket(ws,{volatile,metrics:networkMetrics}))return false;
    if(m.type==='state'&&ws?.stateEncoder){
      if(ws.stateEncoder.version===2)ws.pendingStates||=new Map();
      const prepared=ws.stateEncoder.prepare(m.state,Date.now(),m.forceFull===true);
      if(ws.stateEncoder.version===2)prepared.frame.deliveryId=(ws.deliveryId||0)+1;
      const sent=sendPacket(ws,JSON.stringify(prepared.frame),{volatile,metrics:networkMetrics});
      if(sent){prepared.commit();if(prepared.frame.deliveryId){ws.deliveryId=prepared.frame.deliveryId;ws.pendingStates.set(ws.deliveryId,Date.now());}}return sent;
    }
    return sendPacket(ws,JSON.stringify(m),{volatile,metrics:networkMetrics});
  }
  const err = (ws,message) => send(ws,{type:'error',message});
  const getRoom = ws => rooms.get(ws.roomCode);
  const connected = id => clients.get(id)?.readyState === WebSocket.OPEN;
  function wireRoom(r) {
    return {
      code:r.code,hostId:r.hostId,stage:r.stage,difficulty:r.difficulty,status:r.status,
      preset:r.preset||'standard',aiCompanion:!!r.aiCompanion,companionCharacter:r.companionCharacter||defaultCompanionFor(r.players[0]?.character),
      players:r.players.map(p=>({id:p.id,name:profiles[p.id].name,character:p.character,ready:p.ready,connected:connected(p.id)})),
    };
  }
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
    const humansInGame = humanGamePlayers(r);
    const shopUnlimited = !!r.game?.rules?.shopUnlimited;
    networkMetrics.snapshotsBuilt++;r.lastSnapshotAt=performance.now();
    s.net={tick:r.netTick||0,snapshotId:r.snapshotId=(r.snapshotId||0)+1,serverTime:Date.now(),snapshotHz:NETWORK_LIMITS.snapshotHz};
    for(const p of s.players){const source=r.game.players.find(player=>player.id===p.id);p.inputAck=source?.networkInputSeq??null;p.inputAgeMs=Math.round((source?.networkInputAge||0)*1000);}
    s.pausedBy=r.status==='playing'?r.players.filter(p=>r.pausedBy.has(p.id)).map(p=>({id:p.id,name:profiles[p.id].name})):[];
    s.shoppingBy=[...(r.shoppingBy||[])];
    s.shopUnlimited=shopUnlimited;
    s.shopReady=humansInGame.every(p=>!p.dead&&inCamp(p))&&r.players.every(p=>connected(p.id));
    s.shopCooldowns=shopUnlimited?{}:Object.fromEntries(r.players.map(p=>[p.id,Math.max(0,Math.ceil(((r.shopCooldowns?.get(p.id)||0)-Date.now())/1000))]));
    s.shopIdleLeft=shopUnlimited?{}:Object.fromEntries(s.shoppingBy.map(id=>[id,Math.max(0,Math.ceil((30000-(Date.now()-(r.shopActivity?.get(id)||0)))/1000))]));
    s.pauseReason=r.status!=='playing'?null:r.disconnectedAt?'disconnected':s.shoppingBy.length?'shop':s.pausedBy.length?'manual':s.paused?'choices':humansInGame.some(p=>!p.dead&&inCamp(p))?'camp':null;
    s.paused=s.pauseReason!==null;
    if(s.pauseReason==='disconnected'){
      s.reconnectRemaining=Math.ceil(reconnectMs(r,s.net.serverTime)/1000);
      s.notice=`等待队友重新连接 · ${s.reconnectRemaining} 秒后结束本局`;
    }
    else if(s.pauseReason==='shop')s.notice='营地交易中 · 战斗与计时暂停，关商店后继续';
    else if(s.pauseReason==='manual')s.notice=s.pausedBy.map(p=>p.name).join('、')+' 暂停了游戏，等待继续';
    else if(s.pauseReason==='camp')s.notice='营地内圈 · 时间暂停，离开后继续';
    return s;
  }
  function finish(r,aborted=false) {
    if (r.settled) return;
    const victory = !aborted && r.game.status === 'victory';
    const sandboxRun = r.game.persistProgress === false;
    const earned = Math.max(0,money(aborted ? (r.game.coins || 0)*0.5 : r.game.reward || 0));
    const rawRunes=runeReward(r.game,victory,aborted);
    const rawExperience=Math.max(0,Math.floor(r.game.time/8+r.game.kills/20)+(victory?100:0));
    const runes=sandboxRun?0:rawRunes;
    const experience=sandboxRun?0:rawExperience;
    // Stage unlock is independent of difficulty; permanent levels are capped at 30.
    const bankedByPlayer={},bankRate=aborted?PERMANENT_RULES.abandonBankRate:1;
    if (!sandboxRun) {
      const nextProfiles = structuredClone(profiles);
      for (const p of r.players) {
        const saved=nextProfiles[p.id],runPlayer=r.game.players.find(player=>player.id===p.id);
        const runPlayerCopy = runPlayer ? { ...runPlayer } : null;
        bankedByPlayer[p.id]=bankRunGold(saved,runPlayerCopy,bankRate);
        saved.runes=(saved.runes||0)+runes;
        saved.experience=(saved.experience||0)+experience;
        while(saved.level<30&&saved.experience>=careerThreshold(saved.level)){saved.experience-=careerThreshold(saved.level);saved.level++;}
        if(saved.level>=30)saved.experience=0;
        saved.unlockedStage=0;
      }
      // Atomic save: persist to disk first; only commit memory & settled after write succeeds.
      persistData(nextProfiles);
      for (const p of r.players) {
        profiles[p.id] = nextProfiles[p.id];
        const runPlayer = r.game.players.find(player => player.id === p.id);
        if (runPlayer) runPlayer.earnedGold = 0;
      }
    } else {
      for (const p of r.players) bankedByPlayer[p.id] = 0;
    }
    r.settled=true;r.status='ended';r.endedAt=Date.now();r.bankedByPlayer=bankedByPlayer;
    r.result={
      victory,stageComplete:!!r.game.stageComplete,sandboxRun,
      runes,bossKills:r.game.bossKills||0,
      coins:sandboxRun?0:earned,runCoins:money(r.game.coins||0),
      ...(r.game.stageComplete?{showcase:r.game.showcaseRecap||{stops:[],bosses:[],combos:0}}:{}),
      ...(memoryOnlyData&&!sandboxRun?{sessionOnly:true}:{}),
      experience,stage:r.stage,kills:r.game.kills||0,time:r.game.time||0,
      preset:r.preset||'standard',
      settlement:aborted?'abandoned':victory?'victory':'defeat',bankRate,
    };
    broadcastState(r);
    updateRoom(r);
    for(const p of r.players) send(clients.get(p.id),{type:'result',result:{...r.result,bankedCoins:bankedByPlayer[p.id]||0},profile:publicProfile(profiles[p.id])});
  }
  // A hello can arrive before the next 30 Hz tick. Settle before attaching the
  // returning socket, so it gets welcome first and exactly one stored result.
  function settleExpired(r, now = Date.now()) {
    if (r?.status !== 'playing' || !r.disconnectedAt || reconnectMs(r, now) > 0) return false;
    const abandoned = r.game.status === 'playing';
    if (abandoned) r.game.status = 'defeat';
    finish(r, abandoned);
    return true;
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
    res.setHeader('Content-Security-Policy',"default-src 'self' https://fonts.gstatic.com; img-src 'self' data:; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com 'unsafe-inline'; script-src 'self'; connect-src 'self' ws: wss:; font-src 'self' https://fonts.gstatic.com; frame-ancestors 'self'");
    if(req.method!=='GET' && req.method!=='HEAD') {res.writeHead(405);return res.end();}
    let pathname;
    try {pathname=decodeURIComponent(new URL(req.url,'http://local').pathname);} catch {res.writeHead(400);return res.end();}
    if(pathname==='/api/health') {res.setHeader('Content-Type','application/json');res.setHeader('Cache-Control','no-store');return res.end(JSON.stringify({ok:true,game:'seasons-together',version:APP_VERSION,buildMode}));}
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
    const file=path.resolve(PUBLIC,'.'+(pathname==='/'?'/index.html':pathname));
    if(!file.startsWith(PUBLIC+path.sep) || !MIME[path.extname(file).toLowerCase()]) {res.writeHead(404);return res.end('Not found');}
    fs.stat(file,(error,stat)=>{
      if(error||!stat.isFile()){res.writeHead(404);return res.end('Not found');}
      res.setHeader('Content-Type',MIME[path.extname(file).toLowerCase()]);
      if(file===path.join(PUBLIC,'index.html')){
        res.setHeader('Cache-Control','no-store');
        fs.readFile(file,'utf8',(error,html)=>{
          if(error){res.writeHead(500);return res.end();}
          res.end(html.replace('<html lang="zh-CN">','<html lang="zh-CN" data-seasons-mode="'+buildMode+'">'));
        });
        return;
      }
      // Always revalidate the unversioned entry points. Unchanged resources need no response body.
      const tag=`W/"${APP_VERSION}-${stat.size.toString(16)}-${Math.trunc(stat.mtimeMs).toString(16)}"`;
      res.setHeader('ETag',tag);
      res.setHeader('Cache-Control','no-cache');
      const candidates=String(req.headers['if-none-match']||'').split(',').map(token=>token.trim());
      if(candidates.includes(tag)||candidates.includes('*')){res.writeHead(304);return res.end();}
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
    ws.alive=true;ws.started=Date.now();ws.messageCount=0;ws.windowAt=Date.now();ws.inputWindowAt=Date.now();ws.inputCount=0;ws.lastInputSeq=-1;ws.directorAuthed=false;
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
          if(token&&!profiles[hash(token)]) return err(ws,'存档码无效或不属于这台服务器。检查一下，或清掉后开新档案。');
          token ||= crypto.randomBytes(24).toString('hex');
          const id=hash(token);
          if(!profiles[id]) {profiles[id]={name:defaultProfileName(m.name,memoryOnlyData),coins:0,level:1,unlockedStage:0,experience:0,owned:[],equipped:{},permanentGear:{},recoveryTraining:0};persist();}
          const playerRooms=[...rooms.values()].filter(room=>room.players.some(p=>p.id===id));
          const arrivedAt=Date.now();
          for(const room of playerRooms)settleExpired(room,arrivedAt);
          const old=clients.get(id);if(old){old.superseded=true;old.close(4000,'存档已在另一窗口打开');}
          ws.playerId=id;if(['delta-v1','delta-v2'].includes(m.stateProtocol))ws.stateEncoder=new StateEncoder({version:m.stateProtocol==='delta-v2'?2:1});clients.set(id,ws);
          if(typeof m.directorToken==='string'&&isValidDirectorToken(m.directorToken))ws.directorAuthed=true;
          const activeRoom=playerRooms.find(room=>room.status==='lobby'||room.status==='playing')||null;
          send(ws,{
            type:'welcome',
            token,
            playerId:id,
            profile:publicProfile(profiles[id]),
            catalog,
            buildMode,
            activeRoomCode:activeRoom?activeRoom.code:null,
            directorAllowed:!!ws.directorAuthed,
          });
          for(const r of playerRooms) {
            ws.roomCode=r.code;
            const player=r.game?.players.find(p=>p.id===id);
            if(player){setInput(r.game,id,{x:0,y:0,dash:false});player.dashQueued=false;player.networkInputSeq=null;player.networkInputAge=0;}
            const reunited=r.players.every(p=>connected(p.id));
            const resumed=r.status==='playing'&&!!r.disconnectedAt&&reunited;
            if(reunited)r.disconnectedAt=0;
            updateRoom(r);
            if(resumed)broadcastState(r);
            else if(r.game)send(ws,{type:'state',state:stateFor(r)});
            if(r.result)send(ws,{type:'result',result:{...r.result,bankedCoins:r.bankedByPlayer?.[id]||0},profile:publicProfile(profiles[id])});
            break;
          }
          return;
        }
        if(!ws.playerId)return err(ws,'请先连接玩家存档');
        if(clients.get(ws.playerId)!==ws)return;
        const r=getRoom(ws);
        if(r?.disconnectedAt)settleExpired(r);
        const p=profiles[ws.playerId];
        if(m.type==='authDirector'){
          const ok=isValidDirectorToken(m.token);
          ws.directorAuthed=ok;
          send(ws,{type:'directorAuth',allowed:ok,buildMode,...(ok?{}:{error:'导演令牌无效或无权访问'})});
          return;
        }
        if(m.type==='stateAck'){
          if(Number.isSafeInteger(m.deliveryId)&&ws.pendingStates?.has(m.deliveryId))for(const id of ws.pendingStates.keys())if(id<=m.deliveryId)ws.pendingStates.delete(id);
          return;
        }
        if(m.type==='ping')return send(ws,{type:'pong',sent:m.sent});
        if(m.type==='rename'){
          const name=safeName(m.name),renameId=Number.isSafeInteger(m.renameId)?m.renameId:undefined;
          clearTimeout(ws.renameRetry);
          // Windows 读档时可能暂时占用目标文件。每次重试都取最新档案，避免回滚期间的结算。
          const saveName=(attempt=0)=>{
            if(clients.get(ws.playerId)!==ws||ws.readyState!==WebSocket.OPEN)return;
            const current=profiles[ws.playerId];
            try{
              persistData({...profiles,[ws.playerId]:{...current,name}});
            }catch(error){
              if(attempt<3&&['EPERM','EBUSY','EACCES'].includes(error.code)){
                ws.renameRetry=setTimeout(()=>saveName(attempt+1),25*3**attempt);
                return;
              }
              return send(ws,{type:'error',renameId,message:'名字未保存，请稍后重试。'});
            }
            current.name=name;
            send(ws,{type:'profile',renameId,profile:publicProfile(current)});
            const room=getRoom(ws);if(room)updateRoom(room);
          };
          return saveName();
        }
        if(m.type==='unlock')return err(ws,'四季地图已开放，旧版解锁操作已停用。');
        if(m.type==='starUpgrade'){
          if(r)return err(ws,'先结束本局并退出房间，再培养角色');
          const error=upgradeStar(p,m.character);if(error)return err(ws,error);
          persist();send(ws,{type:'profile',profile:publicProfile(p)});return;
        }
        if(m.type==='permanent'){
          if(r)return err(ws,'先结束本局并退出房间，再开永久商店');
          const error=permanentAction(p,m);if(error)return err(ws,error);
          persist();send(ws,{type:'profile',profile:publicProfile(p)});return;
        }
        if(['upgrade','buy','equip'].includes(m.type))return err(ws,'局外商店已关闭；局内中央营地买装备，局外用铭文升星');
        if(m.type==='stateResync'){
          // A repair is still part of the same stream. Keep seq monotonic so late full frames cannot roll it back.
          if(ws.stateEncoder&&r?.game)send(ws,{type:'state',state:stateFor(r),forceFull:true});
          return;
        }
        if(m.type==='campVisit'){
          if(!r?.game||r.status!=='playing'||typeof m.open!=='boolean')return err(ws,'先开始本局');
          r.shoppingBy||=new Set();
          r.shopActivity||=new Map();r.shopCooldowns||=new Map();
          const shopUnlimited=!!r.game.rules?.shopUnlimited;
          if(m.open){
            if(!shopUnlimited&&(r.shopCooldowns.get(ws.playerId)||0)>Date.now())return err(ws,'商店冷却中，等 20 秒');
            if(r.shoppingBy.has(ws.playerId))return; // Reopening cannot reset inactivity.
            if(!humanGamePlayers(r).every(pl=>!pl.dead&&inCamp(pl))||!r.players.every(pl=>connected(pl.id)))return err(ws,'所有人都要活着回到中央营地，才能打开商店');
            if(humanGamePlayers(r).some(pl=>pl.choices.length))return err(ws,'请先选择升级');
            r.shoppingBy.add(ws.playerId);
            r.shopActivity.set(ws.playerId,Date.now());
          }else r.shoppingBy.delete(ws.playerId);
          clearInputs(r);broadcastState(r);return;
        }
        if(m.type==='camp'||m.type==='buySeasonSet'||m.type==='reforgeAllEquipment'||m.type==='reforgeAll'){
          if(!r?.game||r.status!=='playing')return err(ws,'先开始本局');
          if(!humanGamePlayers(r).every(pl=>!pl.dead&&inCamp(pl)))return err(ws,'所有人都要活着回到中央营地才能交易');
          if(r.disconnectedAt||!r.shoppingBy?.has(ws.playerId))return err(ws,'请先打开营地商店');
          let error=null,msg='营地操作完成';
          if(m.type==='buySeasonSet'||(m.type==='camp'&&m.action==='buySeasonSet')){
            error=buySeasonSet(r.game,ws.playerId,m.season);
            msg='已买齐该季节全套装备';
          }else if(m.type==='reforgeAllEquipment'||m.type==='reforgeAll'||(m.type==='camp'&&m.action==='reforgeAll')){
            error=reforgeAllEquipment(r.game,ws.playerId,m.season);
            msg='已完成全套重铸';
          }else{
            error=campAction(r.game,ws.playerId,m);
          }
          if(error)return err(ws,error);
          r.shopActivity.set(ws.playerId,Date.now());
          send(ws,{type:'campResult',message:msg});broadcastState(r);return;
        }
        if(m.type==='create') {
          if(r)return err(ws,'请先离开当前房间');
          if(rooms.size>=40)return err(ws,'服务器房间已满，稍后再试');
          const stage=Number(m.stage);if(!Number.isInteger(stage)||stage!==0)return err(ws,'这一关尚未解锁');
          if(!catalog.difficulties.some(d=>d.id===m.difficulty))return err(ws,'请选择有效难度');
          let code;do{code=crypto.randomBytes(4).toString('hex').slice(0,6).toUpperCase();}while(rooms.has(code));
          const hostChar=character(m.character);
          const preset=RUN_PRESETS[m.preset]?m.preset:(buildMode==='demo'&&m.preset===undefined?'stage':'standard');
          const aiCompanion=typeof m.aiCompanion==='boolean'?m.aiCompanion:(preset==='stage');
          const companionCharacter=['shade','bloom','gale','blade'].includes(m.companionCharacter)?m.companionCharacter:defaultCompanionFor(hostChar);
          const room={code,hostId:ws.playerId,stage,difficulty:m.difficulty,preset,aiCompanion,companionCharacter,status:'lobby',players:[{id:ws.playerId,character:hostChar,ready:false}],createdAt:Date.now(),disconnectedAt:0,pausedBy:new Set()};
          rooms.set(code,room);ws.roomCode=code;updateRoom(room);return;
        }
        if(m.type==='join') {
          if(r)return err(ws,'请先离开当前房间');
          const target=rooms.get(String(m.code||'').trim().toUpperCase());
          if(!target)return err(ws,'没有找到这个房间，请核对房间码');
          if(target.status!=='lobby')return err(ws,'这个房间已经开局，等下一局吧');
          if(target.players.length>=2)return err(ws,'房间已满员（两人）');
          // Joining a friend is allowed even when their selected stage is ahead of yours.
          target.players.push({id:ws.playerId,character:character(m.character),ready:false});ws.roomCode=target.code;updateRoom(target);return;
        }
        if(m.type==='leave')return leave(ws);
        if(!r)return err(ws,'请先创建或加入房间');
        if(m.type==='roomConfig'){
          if(r.status!=='lobby'||r.hostId!==ws.playerId)return err(ws,'只有房主能调整房间设置');
          if(m.preset&&RUN_PRESETS[m.preset])r.preset=m.preset;
          if(typeof m.aiCompanion==='boolean')r.aiCompanion=m.aiCompanion;
          if(['shade','bloom','gale','blade'].includes(m.companionCharacter))r.companionCharacter=m.companionCharacter;
          updateRoom(r);return;
        }
        if(m.type==='ready') {if(r.status!=='lobby')return;const member=r.players.find(x=>x.id===ws.playerId);member.ready=!!m.ready;updateRoom(r);return;}
        if(m.type==='start') {
          if(r.status!=='lobby'||r.hostId!==ws.playerId)return err(ws,'只有房主能开始游戏');
          if(r.players.some(x=>!connected(x.id)))return err(ws,'请等待队友重新连接');
          if(r.players.length===2&&r.players.some(x=>!x.ready))return err(ws,'两人都准备好后才能开始');
          if(m.preset&&RUN_PRESETS[m.preset])r.preset=m.preset;
          if(typeof m.aiCompanion==='boolean')r.aiCompanion=m.aiCompanion;
          if(['shade','bloom','gale','blade'].includes(m.companionCharacter))r.companionCharacter=m.companionCharacter;
          const gamePlayers=r.players.map(x=>({id:x.id,name:profiles[x.id].name,character:x.character,metaLevel:1,stars:profiles[x.id].stars?.[x.character]||0,equipment:[],permanentGear:profiles[x.id].permanentGear||{},recoveryTraining:profiles[x.id].recoveryTraining||0}));
          if(r.players.length===1&&r.aiCompanion){
            const compChar=['shade','bloom','gale','blade'].includes(r.companionCharacter)?r.companionCharacter:defaultCompanionFor(r.players[0].character);
            const heroName=characters.find(c=>c.id===compChar)?.name||'花医';
            gamePlayers.push({id:'bot-companion',name:`同行伙伴·${heroName}`,character:compChar,isBot:true,metaLevel:1,stars:0,equipment:[],permanentGear:{},recoveryTraining:0});
          }
          r.game=createGame({stage:r.stage,difficulty:r.difficulty,preset:r.preset||'standard',players:gamePlayers});
          r.game.rules.shopUnlimited=!!(r.players.length<=1||r.preset==='stage');
          r.shoppingBy=new Set();r.shopActivity=new Map();r.shopCooldowns=new Map();for(const member of r.players)clients.get(member.id)?.stateEncoder?.reset();r.status='playing';r.netTick=0;r.snapshotId=0;updateRoom(r);broadcastState(r);return;
        }
        if(m.type==='continue') {
          if(r.status!=='ended'||!r.settled||!r.result)return err(ws,'请等待本局结算后再继续');
          if(r.hostId!==ws.playerId)return err(ws,'只有房主能继续游戏');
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
          if(r.status!=='playing'||r.game.status!=='playing')return err(ws,'游戏进行中才能结束本局');
          r.game.status='defeat';finish(r,true);return;
        }
        if(m.type==='pause') {
          if(r.status!=='playing'||r.game.status!=='playing')return err(ws,'游戏开始后才能暂停');
          if(typeof m.paused!=='boolean')return err(ws,'暂停状态不正确');
          if(m.paused)r.pausedBy.add(ws.playerId);else r.pausedBy.delete(ws.playerId);
          clearInputs(r);broadcastState(r);return;
        }
        if(r.status!=='playing')return;
        if(m.type==='director'){
          if(!ws.directorAuthed){
            const msg='无权执行导演指令：缺少有效本地认证';
            send(ws,{type:'directorResult',ok:false,action:m.action,error:msg});
            return err(ws,msg);
          }
          const action=String(m.action||'');
          if(DEV_DIRECTOR_ACTIONS.has(action)&&buildMode!=='dev'){
            const msg='演示版未开放开发调试指令';
            send(ws,{type:'directorResult',ok:false,action,error:msg});
            return err(ws,msg);
          }
          if(!STAGE_DIRECTOR_ACTIONS.has(action)&&!DEV_DIRECTOR_ACTIONS.has(action)){
            const msg='未知导演指令';
            send(ws,{type:'directorResult',ok:false,action,error:msg});
            return err(ws,msg);
          }
          const res=directorAction(r.game,ws.playerId,action,m.payload||m);
          if(!res.ok){
            send(ws,{type:'directorResult',action,...res});
            return err(ws,res.error||'导演指令执行失败');
          }
          // Count accepted cues once per game, outside high-frequency snapshots and player profiles.
          if(action==='teleportSeason'||action==='summonSeasonBoss'||action==='triggerCoopCombo'){
            const recap=r.game.showcaseRecap??={stops:[],bosses:[],combos:0};
            if(action==='triggerCoopCombo')recap.combos++;
            else{
              const list=action==='teleportSeason'?recap.stops:recap.bosses;
              if(res.season&&!list.includes(res.season))list.push(res.season);
            }
          }
          if(action==='showcaseVictory'){
            r.shoppingBy?.clear();r.pausedBy.clear();clearInputs(r);
            finish(r,false);
            send(ws,{type:'directorResult',action,...res});
            return;
          }
          send(ws,{type:'directorResult',action,...res});
          broadcastState(r);
          return;
        }
        if(m.type==='input') {
          if(r.disconnectedAt||r.shoppingBy?.size||r.pausedBy.size||humanGamePlayers(r).some(pl=>pl.choices.length))return;
          if(!Number.isFinite(m.x)||!Number.isFinite(m.y))return;
          if(m.seq!==undefined&&(!Number.isSafeInteger(m.seq)||m.seq<0||m.seq<=ws.lastInputSeq)){networkMetrics.staleInputs++;return;}
          if(m.seq===undefined&&ws.lastInputSeq>=0){networkMetrics.staleInputs++;return;}
          setInput(r.game,ws.playerId,{x:Math.max(-1,Math.min(1,m.x)),y:Math.max(-1,Math.min(1,m.y)),dash:m.dash===true,attack:m.attack===true,aimX:m.aimX,aimY:m.aimY});
          const player=r.game.players.find(pl=>pl.id===ws.playerId);
          if(m.seq!==undefined){ws.lastInputSeq=m.seq;player.networkInputSeq=m.seq;player.networkInputAge=0;}
          ws.lastInputAt=Date.now();networkMetrics.inputMessages++;return;
        }
        if(m.type==='ability'){
          const slot=m.slot===undefined?'primary':m.slot;
          if(!['primary','secondary','utility'].includes(slot))return err(ws,'请选择有效的角色技能');
          const aimOverride=Number.isFinite(m.aimX)&&Number.isFinite(m.aimY)?{x:m.aimX,y:m.aimY}:null;
          if(!r.disconnectedAt&&!r.pausedBy.size&&!r.shoppingBy?.size&&activateAbility(r.game,ws.playerId,slot,aimOverride))broadcastState(r);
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
        if(m.type==='choose') {if(!choose(r.game,ws.playerId,String(m.choiceId),Date.now()))err(ws,'强化卡出现后需等待短暂时间才能选择，或这个强化已失效');broadcastState(r);}
        if(m.type==='rerollChoice'){const error=rerollChoices(r.game,ws.playerId,Date.now());if(error)return err(ws,error);broadcastState(r);return;}
      } catch(error) {console.error('处理消息失败:',error.message);err(ws,'操作没完成，请重试；存档已保留。');}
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
          if(settleExpired(r))continue;
          if(!r.game?.rules?.shopUnlimited){
            for(const id of r.shoppingBy||[]){
              if(Date.now()-(r.shopActivity?.get(id)||0)>=30000){
                r.shoppingBy.delete(id);r.shopCooldowns.set(id,Date.now()+20000);clearInputs(r);
                send(clients.get(id),{type:'campEjected',message:'30秒未交易，已退出商店；20秒后可再次进入。'});
                broadcastState(r);
              }
            }
          }
          if(r.game.status!=='playing')finish(r);
          else if(!r.disconnectedAt&&!r.pausedBy.size&&!r.shoppingBy?.size){
            // Old input must not keep a character walking when upstream traffic stalls.
            for(const player of humanGamePlayers(r)){const ws=clients.get(player.id);if(ws?.lastInputAt&&Date.now()-ws.lastInputAt>1000){setInput(r.game,player.id,{x:0,y:0,dash:false});player.dashQueued=false;player.networkInputSeq=null;player.networkInputAge=0;}}
            const before=r.game.elapsed;tick(r.game,dt);const advanced=r.game.elapsed-before;
            if(advanced>0){r.netTick=(r.netTick||0)+1;for(const player of r.game.players)player.networkInputAge=(player.networkInputAge||0)+advanced;}
            if(humanGamePlayers(r).some(player=>player.choices.length))clearInputs(r);
            if(r.game.status!=='playing')finish(r);
          }
          const hardPaused=r.disconnectedAt||r.pausedBy.size||r.shoppingBy?.size||humanGamePlayers(r).some(p=>p.choices.length);
          const campPaused=!hardPaused&&humanGamePlayers(r).some(p=>!p.dead&&inCamp(p));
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
  return {server,rooms,profiles,networkMetrics,buildMode,
    listen(port=options.port??(buildMode==='demo'?3220:3210),host=options.host??'127.0.0.1'){
      return listenForBrowser(server,port,host);
    },
    async close(){
      clearInterval(interval);clearInterval(heartbeat);
      for(const ws of wss.clients)ws.terminate();
      await new Promise(resolve=>wss.close(resolve));
      await new Promise(resolve=>server.close(resolve));
    }
  };
}

if(process.argv[1]&&pathToFileURL(path.resolve(process.argv[1])).href===import.meta.url){
  try{
    const buildMode=process.argv.includes('--build=demo')||String(process.env.SEASONS_BUILD||'').toLowerCase()==='demo'?'demo':'dev';
    const defaultPort=buildMode==='demo'?3220:3210;
    const service=createService({buildMode});
    const address=await service.listen(Number(process.env.PORT)||defaultPort,process.env.HOST||'127.0.0.1');
    console.log(`四季同行 (${buildMode==='demo'?'演示版':'开发版'}) 已启动：http://localhost:${address.port}`);
    console.log('保持此窗口运行。');
    const stop=async()=>{await service.close();process.exit(0);};
    process.on('SIGINT',stop);process.on('SIGTERM',stop);
  }catch(e){
    console.error(e.code==='EADDRINUSE'?'游戏端口已使用：请打开对应端口或关闭原来的启动窗口。':e.message);
    process.exitCode=1;
  }
}
