import {TerrainTiles,AdaptiveQuality,FrameStats} from './render-cache.js';
import {drawHeroSprite as drawHeroSpriteBase,drawEnemyGround,queueDanger,drawDangerTelegraph,drawDangerTimer,isDanger,drawCampAtmosphere,heroPose,createHeroAnimationState,createHeroDashAnimationState,heroAttackFxKey} from './presentation.js';
import {loadRedrawnArt,heroArt,heroActionArt,explorationArt,drawMonsterArt,drawPetArt,campArt,uiArt,petArt,horizontalFacingScale} from './sprite-art.js';
import {createPostFX,hardwarePostFX} from './postfx.js';
import {drawHeroRig} from './hero-rig.js';
import {CombatAudio,sampledCombatCue} from './combat-audio.js';
import {StateDecoder} from './state-codec.js';
import {iconMarkup} from './choice-icons.js';
import {choiceSessionSignature} from './choice-state.js';
import {WORLD,CAMP,REGIONS,WORLD_DECORATIONS,TREE_OBSTACLES,ROCK_OBSTACLES,regionAt,mixedSeason,seasonWeights,mixColor,inCamp} from './world.js';
import {planRescue,rescueGuide,compactFriend} from './rescue-guide.js';
import {drawRouteMap} from './route-minimap.js';
import {MotionWorld} from './motion.js';
import {spawnScale} from './enemy-motion.js';
const enemyBorn=new Map(),deathGhosts=[],stepPhase=new Map();
import {createPlayerHud,createAbilityBar,hpState,healthLabel,bossProgress,createSeasonHint,createVisibleTimer,multiplier,mitigation} from './hud.js';
import {HIT_TIERS,hitTier,createDamageNumbers,createHitReactions,createShake,createBursts,sparkVelocity} from './hit-feedback.js';
import {spawnInkMotes,spawnDust,drawTaperedSlash,drawChargeGlow,drawCritFlare,addProjectileTrail,drawProjectileTrails,addInkStain,drawInkStains,spawnChargeInk,setFxOptions,spawnShards,drawShards,clearShards,addAfterglow,drawAfterglows} from './fx.js';
const damageNumbers=createDamageNumbers(),hitReactions=createHitReactions(),cameraShake=createShake(),bursts=createBursts();
import {createMusic} from './music.js';
import {SEASON_PALETTES,forgeTierLabel,gearDisplayName,weaponEffectStyle,gearIconSvg} from './gear-icons.js';
import {readGamepadFrame,GAMEPAD_BUTTONS,abilityInputLabel,choiceFrameInput,menuNavigationDirection,modalNavigationDirection,moveMenuSelection,selectButtonAction} from './gamepad-input.js';
const $ = id => document.getElementById(id);
const htmlValues=new Map();function setHTML(id,value){if(htmlValues.get(id)!==value){$(id).innerHTML=value;htmlValues.set(id,value);}}
const textEncoder=new TextEncoder();
const TAU = Math.PI * 2;
const clamp = (n, lo, hi) => Math.max(lo, Math.min(hi, n));
const safeText = value => String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const localStore = { get(k) { try { return localStorage.getItem(k); } catch { return null; } }, set(k,v) { try { localStorage.setItem(k,v); } catch {} }, remove(k) { try { localStorage.removeItem(k); } catch {} } };
// 演示版身份只落 sessionStorage：关闭标签页即结束，不污染同域名共享的 localStorage。
const sessionStore = { get(k) { try { return sessionStorage.getItem(k); } catch { return null; } }, set(k,v) { try { sessionStorage.setItem(k,v); } catch {} }, remove(k) { try { sessionStorage.removeItem(k); } catch {} } };
const shellBuildMode = (() => { try { return window.seasonsDesktop?.buildMode === 'demo' ? 'demo' : window.seasonsDesktop?.buildMode === 'dev' ? 'dev' : ''; } catch { return ''; } })();
let identityStore = (shellBuildMode || document.documentElement.dataset.seasonsMode) === 'demo' ? sessionStore : localStore;
const storage = localStore;
const seasons = {
  spring: { name:'春', english:'SPRING', symbol:'✿', description:'万物生长，怪也变多。', ground:'#7d9362', grass:'#617d52', light:'#a1ac7a', path:'#a1a984', shadow:'#4c634a', accent:'#dfb6ac', names:['芽语林径','花雨幽庭','青苔遗迹','古樱之心'] },
  summer: { name:'夏', english:'SUMMER', symbol:'☀', description:'热浪滚滚，小心火系怪物。', ground:'#ab975d', grass:'#899053', light:'#c9b274', path:'#cbb482', shadow:'#786d45', accent:'#eda767', names:['流萤浅滩','烈日沙洲','熔火神庙','赤焰王座'] },
  autumn: { name:'秋', english:'AUTUMN', symbol:'❧', description:'金叶满地，收成前先过Boss。', ground:'#9c7d56', grass:'#7f754e', light:'#b49364', path:'#bb9c71', shadow:'#6d5d43', accent:'#e6aa5f', names:['金叶旧路','南瓜夜市','暮色墓园','丰收祭坛'] },
  winter: { name:'冬', english:'WINTER', symbol:'❄', description:'漫长雪夜，抱团打怪更稳。', ground:'#b7c9c6', grass:'#90aba6', light:'#d2dcd3', path:'#c5d3cc', shadow:'#788f8d', accent:'#e2f2e4', names:['初雪松林','冰镜湖畔','长夜古堡','永冬之巅'] }
};
const skillIcons = {flower:'✿',shadowOrb:'🏹',bat:'♠',blade:'刃', star:'✦', wind:'〰', orbit:'◈', moon:'☾', lightning:'ϟ', frost:'❄', power:'✧', vitality:'♥', speed:'➶', haste:'⌁', heal:'✚' };
let catalog = { stages:[{id:0,name:'四季交汇之地',season:'spring',duration:720}], skills:[], difficulties:[{id:'beginner',name:'简单',description:'敌人伤害降低 · 适合第一次玩'},{id:'normal',name:'普通',description:'标准挑战 · 推荐选择'},{id:'hard',name:'困难',description:'更强敌潮 · 更丰厚奖励'},{id:'nightmare',name:'绝境',description:'全屏敌潮 · 适合高手'}] };
const savedDifficulty=storage.get('seasons-difficulty');
let profile = { name:shellBuildMode==='demo'?'旅人甲':'玩家',coins:0,level:1,unlockedStage:0 }, selectedSeason='spring', selectedStage=0, difficulty=['beginner','normal','hard','nightmare'].includes(savedDifficulty)?savedDifficulty:'normal', character=['shade','bloom','gale','blade'].includes(storage.get('seasons-character'))?storage.get('seasons-character'):'shade';
// 演示版干净首次进入用的默认昵称（服务端在 demo 模式下也会用同一默认值兜底）。
const DEMO_DEFAULT_NAME='旅人甲';
const isDemoBuild=()=>buildMode==='demo'||shellBuildMode==='demo';
const defaultCompanionFor=ch=>ch==='bloom'?'shade':'bloom';
const startupParams=new URLSearchParams(location.search);
// Opt in per tab; unrecognized values retain the previous selection policy.
// A failed or disabled optional layer leaves the stock renderer available.
let winterTrail=null;
if(startupParams.get('trail')!=='0'){
  import('./winter-trail.js').then(m=>m.loadBranchTerrain()).then(layer=>{
    terrainTiles?.clear();terrainTiles=null;
    winterTrail=layer;
  }).catch(error=>console.warn('地貌样板加载失败，保留原地图',error.message));
}
const terrainPolicy=startupParams.get('terrainCache')==='center'?'center':'legacy';
let pendingIntent=startupParams.get('intent')||'';
const startupMode=startupParams.get('mode')||'';
const startupCompanion=startupParams.get('companion');
// 启动器可以点名本局节奏：standard = 12:00 标准局，stage = 03:30 舞台局。
const startupPreset=['standard','stage'].includes(startupParams.get('preset'))?startupParams.get('preset'):'';
let directorTokenValue=startupParams.get('directorToken')||null;
let pendingHashPanel=(location.hash||'').slice(1);
if(pendingHashPanel)history.replaceState(null,'',location.pathname+location.search);
let intentApplied=false,presetInitialized=false;
let buildMode='dev',directorAllowed=false,directorPanelOpen=false,directorGodMode=false,devDebugOpen=false,devOverlay=false;
let selectedPreset='standard',aiCompanion=true,companionCharacter=defaultCompanionFor(character),companionManuallyChosen=false,currentPrepMode='online';
let socket, playerId, room=null, state=null, online=false, connectionAttempt=0, connectNonce=0, reconnectTimer, pendingSolo=false, pendingAction=false, token=identityStore.get('seasons-token'), choiceSignature='', choosing=false, choiceUnlockTimer=0, lastNotice='', noticeUntil=0, lastHud=0, lastSnapshotAt=0;
let userZoom=1,targetZoom=1,lastTpSeq=0,lastBannerSeason='',lastTimelineKey='';
// 中央主信息槽：季节横幅 / 双人协作 / 首领公告 共用一条，同一时刻只显示优先级最高的一条。
const mainSlot={kind:'',priority:0,until:0,publishedAt:0};
const MAIN_SLOT_PRIORITY={boss:3,coop:2,season:1};
let toastSafeBottom=0;
const seenComboBeams=new Set(),heroCastPulses=new Map();
let bufferedAction=null,artReady=false;
let music, musicOn=storage.get('seasons-music')!=='off', musicVolume=Number(storage.get('seasons-music-volume')??35)/100;
if(!Number.isFinite(musicVolume))musicVolume=.35;musicVolume=clamp(musicVolume,0,1);
let combatAudio,soundVolume=clamp(Number(storage.get('seasons-sound-volume')??60)/100||0,0,1),bestiarySeason='spring';
let audioContext, soundOn=storage.get('seasons-sound')!=='off', lastTone=0, damageFlash=0, ambientFlash=0, shake=0, inputDash=false, joystickInput={x:0,y:0}, gamepadMove={x:0,y:0}, gamepadAimVector=null, lastGamepadFrame=null;
let gamepadButtons=new Set(), gamepadStatus='未连接手柄', gamepadConnected=false, lastGamepadButtonDiagnostic='';
const keys = new Set(), interpolated = new Map(), particles=[], floatingTexts=[];
let inputFocused=true;
let mouseWorld=null, mouseScreen=null, pointerScreenX=0, pointerScreenY=0, pointerTracking=false;
const canvas=$('game-canvas'),miniCtx=$('minimap').getContext('2d');
// ctx is assigned right below: either the offscreen 2D surface (WebGL postfx
// active) or the visible canvas's 2D context (fallback). Never both on one
// element — a canvas can only ever hold one context type.
let ctx=null;
let terrainCache=null,terrainKey='',buildingTerrain=false,terrainBounds=null,groundTexture=null,terrainTiles=null,lastMinimap=0,frameCount=0,fpsSince=performance.now(),fps=0,lowFrames=0,highFrames=0,performanceMode=false;
const adaptiveQuality=new AdaptiveQuality(),frameStats=new FrameStats(),renderEntities=[];
let frameInput={x:0,y:0};
let reducedMotion=storage.get('seasons-reduced-motion')==='on'||(storage.get('seasons-reduced-motion')===null&&matchMedia('(prefers-reduced-motion: reduce)').matches),screenShake=storage.get('seasons-screen-shake')!=='off';
const presentationOptions={reducedMotion,performanceMode:false,reserve:reserveCombatText};
const arrival=$('party-arrival');
let actorsReady=false,sceneReady=false,actorDeadline=0,arrivalTimer;
loadRedrawnArt(()=>{
  actorsReady=true;
}).then(()=>{
  artReady=true;
  if(!$('bestiary-modal').classList.contains('hidden')&&catalog.bestiary?.length)renderBestiary();
});
Object.defineProperty(globalThis,'seasonsPerformance',{value:{snapshot:()=>({...frameStats.snapshot(),terrain:(winterTrail?.tiles||terrainTiles)?.stats(),winterTrail:!!winterTrail,terrainPolicy,entities:state?{enemies:state.enemies.length,projectiles:state.projectiles.length,pets:state.pets?.length||0}:null,quality:performanceMode?'performance':'full',music:music?.trackId})}});
let qualityMode=storage.get('seasons-quality')||'auto';if(!['auto','full','performance'].includes(qualityMode))qualityMode='auto';performanceMode=qualityMode==='performance';
// Performance / reduced-motion users skip postfx entirely (fxSurface stays null,
// ctx keeps drawing straight to the visible canvas — zero behaviour change).
let viewport={w:innerWidth,h:innerHeight,dpr:1,scale:1}, camera={x:CAMP.x,y:CAMP.y}, previousFrame=performance.now();
const motion=new MotionWorld();let stateDecoder=new StateDecoder();const assets={};const seenEffects=new Set();let playerHud=null,abilityBar=null,clockHud=null;
const heroAnimationState=createHeroAnimationState(),heroDashAnimationState=createHeroDashAnimationState();
const finiteNumber=(value,fallback=0)=>Number.isFinite(value)?value:fallback;
// 表现层包装：把快照里的 attackSerial / castSerial 边沿翻成手绘动作帧，再交给 presentation.js 画主体。
// 只读 player，不改任何状态，也不参与伤害、冷却或命中判定。
function drawHeroSprite(ctx,image,crop,player,motion,time,options={}){
  const animNow=performance.now()/1000;
  const animated=['shade','blade','gale','bloom'].includes(player.character);
  const attack=animated?heroAnimationState.sample(player,animNow):null;
  const attackFrame=attack?heroActionArt(attack.key,attack.elapsedMs,options):null;
  const walkKey='hero_walk_'+player.character;
  const walkStart=motion?.blend>.05?heroActionArt(walkKey,0,options):null;
  const walkCandidate=walkStart&&Number.isFinite(motion.phase)?heroActionArt(walkKey,(motion.phase/(2*Math.PI)%1)*walkStart.durationMs,options):walkStart;
  const blink=player.character==='shade'?heroDashAnimationState.sample(player,animNow):null;
  const blinkFrame=blink?heroActionArt(blink.key,blink.elapsedMs,options):null;
  if(blinkFrame?.image&&!options.reducedMotion){
    const progress=clamp(blink.elapsedMs/300,0,1),dx=finiteNumber(blink.dx),dy=finiteNumber(blink.dy),scale=82/Math.max(1,blinkFrame.height||blinkFrame.crop[3]);
    // 残影只做水平镜像 + 极轻俯仰：绝不按方向角整体旋转，否则向左闪避时人形会倒立 180°。
    const flip=horizontalFacingScale(Math.abs(dx)>.05?dx:finiteNumber(player.facingX,1),blinkFrame.facing||'right');
    const ax=blinkFrame.anchor?.x??64,ay=blinkFrame.anchor?.y??64;
    ctx.save();
    ctx.globalAlpha*=.44*(1-progress);
    ctx.translate(-dx*15,-30-dy*15);
    ctx.rotate(Math.asin(clamp(dy,-1,1))*.25);
    ctx.scale(flip,1);
    ctx.drawImage(blinkFrame.image,...blinkFrame.crop,-ax*scale,-ay*scale,blinkFrame.crop[2]*scale,blinkFrame.crop[3]*scale);
    ctx.restore();
  }
  const attackAngle=attack&&Number.isFinite(attack.angle)?attack.angle:null;
  // 出手方向锁定人物水平朝向；接近垂直出手（|cos|<0.05）时交回移动朝向，避免人物鬼畜乱翻。
  const overrideFacingX=attackAngle!==null&&Math.abs(Math.cos(attackAngle))>.05?Math.cos(attackAngle):undefined;
  const ice=!performanceMode;
  if(ice){ctx.save();ctx.shadowColor='#081a29e8';ctx.shadowBlur=3.2*viewport.dpr;ctx.shadowOffsetY=1.9*viewport.dpr;}
  drawHeroSpriteBase(ctx,image,crop,player,motion,time,{...options,actionFrame:attackFrame||walkCandidate,overrideFacingX});
  if(ice)ctx.restore();
  const fxKey=attackFrame?.image?heroAttackFxKey(attack):null,fxFrame=fxKey?heroActionArt(fxKey,attack.elapsedMs,options):null;
  if(fxFrame?.image&&!options.reducedMotion){
    const fxAngle=attackAngle??Math.atan2(finiteNumber(player.facingY),finiteNumber(player.facingX,1));
    const fxScale=82/Math.max(1,fxFrame.height||82),ax=fxFrame.anchor?.x??64,ay=fxFrame.anchor?.y??64;
    // 刀光与程序刀弧 bladeSlash 同侧：朝左时先转 π 再纵向翻转，等价于左右镜像，弯月开口不会倒翻。
    ctx.save();
    ctx.globalAlpha*=.9;
    ctx.translate(0,-41);
    ctx.rotate(fxAngle);
    if(Math.cos(fxAngle)<0)ctx.scale(1,-1);
    ctx.scale(fxScale,fxScale);
    ctx.drawImage(fxFrame.image,...fxFrame.crop,-ax,-ay,fxFrame.crop[2],fxFrame.crop[3]);
    ctx.restore();
  }
  // 普攻与主动施法共用动作。只在主动施法时将风灵放在肩侧，避开姓名和血条。
  if(attack?.key==='gale_cast'&&attack.source==='cast'&&attackFrame?.image&&!options.performanceMode&&!options.reducedMotion){
    const summon=heroActionArt('gale_summon_fx',attack.elapsedMs,options);
    if(summon?.image&&summon.crop){
      const s=34/Math.max(1,finiteNumber(summon.height,60)),ax=finiteNumber(summon.anchor?.x,64),ay=finiteNumber(summon.anchor?.y,64);
      ctx.save();
      ctx.globalAlpha*=.9;
      ctx.translate(Math.cos(attack.angle)<0?45:-45,-46);
      ctx.drawImage(summon.image,...summon.crop,-ax*s,-ay*s,summon.crop[2]*s,summon.crop[3]*s);
      ctx.restore();
    }
  }
}
// 武器季节色只读缓存：按玩家 id 记住最近一次快照里的 weaponEffectStyle，避免每帧每个投射物都重算。
const weaponStyleCache=new Map();
function weaponStyleOf(player){
  const weapon=player?.runGear?.weapon;if(!weapon)return null;
  const cached=weaponStyleCache.get(player.id);
  if(cached&&cached.season===weapon.season&&cached.level===weapon.level)return cached.style;
  let style=null;try{style=weaponEffectStyle(weapon);}catch{style=null;}
  weaponStyleCache.set(player.id,{season:weapon.season,level:weapon.level,style});
  return style;
}
function weaponStyleById(id){
  if(!id||!state?.players)return null;
  for(const p of state.players)if(p.id===id)return weaponStyleOf(p);
  return null;
}
const projectileTrailColor=p=>p.enemy?null:weaponStyleById(p.ownerId)?.palette.trail||null;
// 角色脚下的元素光晕：很轻的椭圆环 + 环绕光点，强度随锻造等级；性能模式下整个关闭。
function drawWeaponAura(player,t){
  if(performanceMode||reducedMotion)return;
  const style=weaponStyleOf(player);if(!style)return;
  const {palette,glowAlpha,widthScale}=style,spin=reducedMotion?0:t*1.4;
  ctx.save();
  ctx.globalAlpha=clamp(glowAlpha*.55,0,.5);
  ctx.translate(0,8);ctx.scale(1,.38);
  circle(0,0,24*widthScale,null,palette.main,1.2*widthScale);
  ctx.globalAlpha=clamp(glowAlpha*.3,0,.3);circle(0,0,28*widthScale,null,palette.glow,2.5*widthScale);
  ctx.restore();
  ctx.save();ctx.globalAlpha=clamp(glowAlpha*.9,0,.75);
  const count=1+style.level;
  for(let i=0;i<count;i++){const a=spin+i*TAU/count;circle(Math.cos(a)*26*widthScale,8+Math.sin(a)*10,1.4+style.level*.3,palette.glow);}
  ctx.restore();
}
let pauseIntent=null, restSignature='', lastResult=null, continuing=false;
let superseded=false, pendingReady=null, starting=false, leaving=false, ending=false;
let repairTimer=0, repairAttempts=0, lastDelivery=0;
const otherWindow='已在另一个窗口登录，请在那边继续。';
function connectionHint(){
  if(superseded)return otherWindow;
  if(!online)return '你的连接已中断，正在重连…';
  if(room?.status==='playing' && (state?.pauseReason==='disconnected'||state?.disconnected||room.players.some(p=>!p.connected))){
    const seconds=state?.reconnectRemaining;
    return Number.isFinite(seconds)
      ? `等待队友重新连接 · ${Math.max(0,seconds)} 秒后结算，可提前结束本局`
      : '等待队友重新连接…';
  }
  return '';
}
function resetRequests(){
  pendingReady=null;starting=false;leaving=false;ending=false;continuing=false;pauseIntent=null;
}
function resetFrames(){
  clearTimeout(repairTimer);repairTimer=0;repairAttempts=0;
  stateDecoder.reset();
}
function requestFullState(){
  if(repairTimer||!online)return;
  // Bound retries if even the full reply was lost. Never replay a player's action.
  if(repairAttempts>=2){socket.close();return;}
  if(send({type:'stateResync'})){
    repairAttempts++;
    repairTimer=setTimeout(()=>{repairTimer=0;requestFullState();},2000);
  }
}
function decodeState(packet){
  const id=packet.deliveryId;
  if(!Number.isSafeInteger(id)||id<1){requestFullState();return null;}
  if(id<=lastDelivery || (repairTimer && packet.base!==null))return null;
  // 09c increments both counters per sent frame. Their difference is the delivery
  // count just before this round. An older stream can still have unacknowledged frames.
  if(!stateDecoder.seq && Number.isSafeInteger(packet.seq) && packet.seq<=id && id-packet.seq<lastDelivery)return null;
  // Legacy 2.1.0 restarts seq at 1 on an explicit resync. Validate separately
  // so a torn repair cannot destroy the current frame or its dictionaries.
  const legacyReset=repairTimer && packet.base===null && packet.seq===1;
  const decoder=legacyReset ? new StateDecoder() : stateDecoder;
  const decoded=decoder.decode(packet);
  if(!decoded){requestFullState();return null;}
  stateDecoder=decoder;lastDelivery=id;
  clearTimeout(repairTimer);repairTimer=0;repairAttempts=0;
  send({type:'stateAck',deliveryId:id});
  return decoded;
}
// The same server pause rule drives both views. Lecture mode only changes how the local stage presents it.
let lecturePause=false;
function canHoldStage(){
  return directorAllowed&&state?.preset==='stage'&&room?.players?.length===1&&inLiveRun();
}
function toggleLecturePause(){
  if(!canHoldStage()||!online||pauseIntent!==null||anyGameplayBlockingModalOpen()||me()?.choices?.length)return false;
  const pressed=!lecturePause;
  if(!send({type:'pause',paused:pressed}))return false;
  lecturePause=pressed;pauseIntent=pressed;clearControls();
  return true;
}
$('stage-hold').addEventListener('click',toggleLecturePause);
let inputSeq=0,lastInputAt=0,congestionSince=0,networkRtt=null,networkBytes=0,networkBytesAt=performance.now(),networkKbps=0;
// campTrade 也进绑定表：这样设置页既会显示“B 商店（营地）”，
// 又能在改键时用同一套唯一性校验挡住“把其它动作错绑到 B”。
const defaultBindings={up:'KeyW',down:'KeyS',left:'KeyA',right:'KeyD',dash:'Space',ability:'KeyQ',secondary:'KeyE',utility:'KeyR',signal:'KeyG',campTrade:'KeyB',pause:'Escape'};
const bindingNames={up:'向上移动',down:'向下移动',left:'向左移动',right:'向右移动',dash:'闪避',ability:'主技能',secondary:'第二技能',utility:'辅助技能',signal:'集合标记',campTrade:'商店（营地）',pause:'暂停 / 继续'};
const abilityBindings={primary:'ability',secondary:'secondary',utility:'utility'};
const abilityTouchIds={primary:'touch-ability',secondary:'touch-secondary',utility:'touch-utility'};
let configuredBindings={...defaultBindings}, listeningFor=null;
function freeBinding(action,used){
  return [defaultBindings[action],...'QERFGTYUIOPZXCVBNM'.split('').map(letter=>'Key'+letter)].find(code=>!used.has(code));
}
function allowedKey(code){return /^(Key[A-Z]|Digit[0-9]|Arrow(Up|Down|Left|Right)|Numpad[0-9]|Space|Escape|Enter|Backspace|Minus|Equal|BracketLeft|BracketRight|Comma|Period|Slash|Semicolon|Quote|Backslash)$/.test(code);}
try{
  const saved=JSON.parse(storage.get('seasons-bindings'));
  if(saved){
    const used=new Set(),migrated={};
    for(const action of Object.keys(defaultBindings))if(allowedKey(saved[action])&&!used.has(saved[action])&&(saved[action]!=='Escape'||action==='pause')){migrated[action]=saved[action];used.add(saved[action]);}
    for(const action of Object.keys(defaultBindings))if(!migrated[action]){const candidate=freeBinding(action,used);migrated[action]=candidate;used.add(candidate);}
    configuredBindings=migrated;storage.set('seasons-bindings',JSON.stringify(configuredBindings));
  }
}catch{}

function keyLabel(code){return ({Space:'空格',Escape:'Esc',ArrowUp:'↑',ArrowDown:'↓',ArrowLeft:'←',ArrowRight:'→',Enter:'Enter',Backspace:'退格',Minus:'−',Equal:'=',BracketLeft:'[',BracketRight:']',Comma:',',Period:'.',Slash:'/',Semicolon:';',Quote:"'",Backslash:'\\'})[code]||code.replace(/^Key|^Digit/,'').replace('Numpad','小键盘 ');}
const movementKeys={KeyW:'up',KeyS:'down',KeyA:'left',KeyD:'right',ArrowUp:'up',ArrowDown:'down',ArrowLeft:'left',ArrowRight:'right'};
function singlePlayer(){
  return room?.status==='playing' && room.players?.length===1;
}
let bindings=configuredBindings;
function syncBindings(){
  // Fixed solo directions may shadow a co-op action. Resolve only the live layout.
  bindings={...configuredBindings};
  if(singlePlayer()){
    const used=new Set(Object.values(bindings));
    for(const [action,code] of Object.entries(bindings)){
      if(!movementKeys[code]||movementKeys[code]===action)continue;
      const base=defaultBindings[action];
      bindings[action]=movementKeys[base]?base:freeBinding(action,used);
      used.add(bindings[action]);
    }
  }
  renderControlHint();
}
function held(action){
  if(singlePlayer()){
    // Both standard layouts always work in solo. A custom third movement key remains additive.
    for(const code of keys)if((movementKeys[code]||Object.keys(bindings).find(k=>bindings[k]===code))===action)return true;
    return false;
  }
  const arrow={up:'ArrowUp',down:'ArrowDown',left:'ArrowLeft',right:'ArrowRight'}[action];
  return keys.has(bindings[action])||(arrow&&!Object.values(bindings).includes(arrow)&&keys.has(arrow));
}
function movementBlocked(){
  const own=me();
  return !sceneReady||!inputFocused||document.hidden||!online||!inLiveRun()||isTyping(document.activeElement)||
    (state.paused&&state.pauseReason!=='camp')||!own||own.dead||own.choices?.length||
    !!activeGamepadModal()||!$('choice-modal').classList.contains('hidden');
}
function movementVector(){
  let x=Number(!!held('right'))-Number(!!held('left'))+joystickInput.x+gamepadMove.x;
  let y=Number(!!held('down'))-Number(!!held('up'))+joystickInput.y+gamepadMove.y;
  const length=Math.max(1,Math.hypot(x,y));
  return {x:x/length,y:y/length};
}
const symbolCodes={' ':'Space','-':'Minus','=':'Equal','[':'BracketLeft',']':'BracketRight',',':'Comma','.':'Period','/':'Slash',';':'Semicolon',"'":'Quote','\\':'Backslash'};
function movementCode(event){
  if(event.code && event.code!=='Unidentified')return event.code;
  if(allowedKey(event.key)||event.key==='Tab')return event.key;
  if(/^[a-z]$/i.test(event.key))return 'Key'+event.key.toUpperCase();
  if(/^[0-9]$/.test(event.key))return (event.location===3?'Numpad':'Digit')+event.key;
  return symbolCodes[event.key]||'';
}
function characterIcon(id){return id==='blade'?'刃':id==='gale'?'〰':id==='bloom'?'✿':'☾';}
function characterDefinition(id=me()?.character||character){return catalog.characters?.find(c=>c.id===id);}
function characterAbilities(id){const definition=characterDefinition(id);return definition?.abilities|| (definition?[{slot:'primary',name:definition.ability,icon:id==='bloom'?'✿':'☽',cooldown:id==='bloom'?11:8,description:definition.description}]:[]);}
function abilityCooldown(own,slot){return Math.max(0,own?.abilityCooldowns?.[slot]??(slot==='primary'?own?.abilityCd:0)??0);}
function pathDefinition(own=me()){return characterDefinition(own?.character)?.paths?.find(path=>path.id===own?.characterPath);}
function effectiveScale(){return viewport.scale*userZoom;}
function screenPointToWorld(sx,sy){const s=effectiveScale();return {x:camera.x+(sx-viewport.w/2)/s,y:camera.y+(sy-viewport.h/2)/s};}
function currentAimWorld(){
  const own=me();
  if(gamepadAimVector&&own)return {x:own.x+gamepadAimVector.x*600,y:own.y+gamepadAimVector.y*600};
  if(mouseWorld)return mouseWorld;
  if(own)return {x:own.x+(own.facingX??1)*200,y:own.y+(own.facingY||0)*200};
  return null;
}
function clearBufferedAction(){bufferedAction=null;}
function anyGameplayBlockingModalOpen(){return ['controls-modal','skill-guide-modal','bestiary-modal','game-menu-modal','shop-modal'].some(id=>!$(id).classList.contains('hidden'));}
function petRequirement(own,slot){
  if(own?.character!=='gale'||slot!=='secondary'||state?.pets?.some(pet=>pet.ownerId===own.id))return '';
  const key=abilityInputLabel('utility',gamepadConnected,keyLabel(bindings[abilityBindings.utility]));
  return `先按 ${key} 召唤风灵，再强化伙伴`;
}
function useAbility(slot='primary',fromBuffer=false){
  const own=me();
  if(!own||own.dead||!state||state.paused||room?.status!=='playing'||anyGameplayBlockingModalOpen())return false;
  const requirement=petRequirement(own,slot);
  if(requirement){bufferedAction=null;if(!fromBuffer)toast(requirement);return false;}
  if(abilityCooldown(own,slot)>.05){
    if(!fromBuffer)bufferAction('ability',slot);
    return false;
  }
  bufferedAction=null;
  sendInput(true);
  const aim=currentAimWorld();
  return send({type:'ability',slot,...(aim?{aimX:Math.round(aim.x),aimY:Math.round(aim.y)}:{})});
}
function signalHere(x,y){const own=me();if(!own||state.paused)return;const aim=currentAimWorld();send({type:'signal',x:x??aim?.x??own.x+(own.facingX||0)*120,y:y??aim?.y??own.y+(own.facingY||0)*120});}
function syncMenuGamepadHint(){
  $('pc-menu-hint')?.classList.toggle('hidden',gamepadConnected);
  $('gamepad-menu-hint')?.classList.toggle('hidden',!gamepadConnected);
}
function updateBuildBadge(){
  const badge=$('build-badge');if(!badge)return;
  badge.textContent=buildMode==='demo'?'演示版':'开发版';
  badge.classList.remove('hidden','is-demo','is-dev');
  badge.classList.add(buildMode==='demo'?'is-demo':'is-dev');
}
// 开发者工具（F8 调试条）：服务端 buildMode 与桌面壳层 buildMode 必须同时为 dev。
// 浏览器直开时没有壳层，只看 welcome 的 buildMode。
function devToolsAllowed(){
  if(buildMode!=='dev')return false;
  if(shellBuildMode&&shellBuildMode!=='dev')return false;
  try{const live=window.seasonsDesktop?.buildMode;if(live&&live!=='dev')return false;}catch{}
  return true;
}
function syncDirectorUI(){
  const inPlay=!!state&&state.status==='playing'&&room?.status==='playing'&&$('result-modal').classList.contains('hidden');
  const showDir=directorAllowed&&inPlay;
  $('director-bar')?.classList.toggle('hidden',!showDir);
  $('director-panel')?.classList.toggle('hidden',!showDir||!directorPanelOpen);
  $('director-god-btn')?.classList.toggle('is-active',directorGodMode);
  const hold=$('stage-hold'),available=showDir&&canHoldStage();
  hold.classList.toggle('hidden',!available);
  if(available){
    const on=!!(lecturePause&&state.pausedBy?.some(p=>p.id===playerId));
    if(hold.getAttribute('aria-pressed')!==String(on)){
      hold.setAttribute('aria-pressed',String(on));
      hold.querySelector('span').textContent=on?'继续演示':'讲解暂停';
      hold.title=on?'恢复演示计时和战斗':'保留战场画面，暂停演示计时';
    }
    hold.querySelector('kbd').hidden=Object.values(bindings).includes('KeyP');
  }
  const showDev=directorAllowed&&devToolsAllowed()&&inPlay&&devDebugOpen;
  $('dev-debug-bar')?.classList.toggle('hidden',!showDev);
  $('dev-god-btn')?.classList.toggle('is-active',directorGodMode);
  $('dev-overlay-btn')?.classList.toggle('is-active',devOverlay);
}
function sendDirector(action,payload={}){
  if(!directorAllowed||!state||state.status!=='playing')return false;
  return send({type:'director',action,payload});
}
function toggleDirectorPanel(){
  if(!directorAllowed||!state||state.status!=='playing')return;
  directorPanelOpen=!directorPanelOpen;
  syncDirectorUI();
}
function toggleDevDebugBar(){
  if(!directorAllowed||!devToolsAllowed()||!state||state.status!=='playing')return;
  devDebugOpen=!devDebugOpen;
  syncDirectorUI();
}
const DIRECTOR_HOTKEYS={F1:'teleportSeason',F2:'grantLevel',F3:'equipSeasonSet',F4:'summonSeasonBoss',F5:'triggerCoopCombo',F6:'toggleGod',F7:'showcaseVictory'};
function inLiveRun(){return !!state&&state.status==='playing'&&room?.status==='playing'&&!$('game-screen').classList.contains('hidden');}
function toggleCampShop(){
  if(!state||state.status!=='playing'||room?.status!=='playing')return false;
  if(!$('shop-modal').classList.contains('hidden')){closeDialog('shop-modal');clearControls();return true;}
  const own=me();
  if(!own||own.dead||own.choices?.length||activeGamepadModal())return false;
  if(!own.inCamp){toast('先走进中央营地内圈，再打开商店。');return true;}
  if(!state.shopReady){toast('等所有玩家都活着回到中央营地再交易。',true);return true;}
  if(state.shopCooldowns?.[playerId]>0){toast(`商店冷却中，还剩 ${state.shopCooldowns[playerId]} 秒。`,true);return true;}
  clearControls();send({type:'campVisit',open:true});return true;
}
function setPrepMode(m){
  currentPrepMode=m==='solo'?'solo':'online';
  document.querySelectorAll('.mode-card').forEach(c=>c.classList.toggle('is-active',c.dataset.mode===currentPrepMode));
  document.querySelector('.prep-col--dispatch')?.setAttribute('data-mode',currentPrepMode);
}
function companionComboText(mainChar,compChar){
  const pair=[mainChar,compChar].sort().join('+');
  const map={
    'bloom+shade':'✦ 影猎 + 花医：花影共鸣 · 花影回廊',
    'gale+shade':'✦ 影猎 + 风伴：风影双驱 · 护阵聚怪',
    'bloom+gale':'✦ 花医 + 风伴：春风花阵 · 灵群续航',
    'blade+bloom':'✦ 刀客 + 花医：繁花护刃 · 前排强攻',
    'blade+shade':'✦ 刀客 + 影猎：前锋破阵 · 远程集火',
    'blade+gale':'✦ 刀客 + 风伴：疾风连斩 · 灵群协战',
  };
  return map[pair]||'✦ 双人同修 · 火力集中与轮换掩护';
}
function renderPresetAndCompanion(){
  $('preset-options')?.querySelectorAll('[data-preset]').forEach(btn=>{
    const active=btn.dataset.preset===selectedPreset;
    btn.classList.toggle('active',active);
    btn.setAttribute('aria-pressed',String(active));
  });
  const toggle=$('companion-toggle');
  if(toggle)toggle.checked=!!aiCompanion;
  document.querySelector('.companion-block')?.classList.toggle('is-disabled',!aiCompanion);
  $('companion-pills')?.querySelectorAll('[data-companion]').forEach(btn=>{
    const c=btn.dataset.companion;
    btn.classList.toggle('is-selected',c===companionCharacter);
    btn.setAttribute('aria-pressed',String(c===companionCharacter));
    btn.disabled=!aiCompanion||c===character;
  });
  const hint=$('companion-combo-hint');
  if(hint)hint.textContent=aiCompanion?companionComboText(character,companionCharacter):'已关闭 AI 搭档 · 单人独自挑战';
}
function renderBindings(){
  syncBindings();
  $('key-bindings').innerHTML=Object.keys(defaultBindings).map(action=>`<div class="binding-row"><span>${bindingNames[action]}</span><button data-bind="${action}" class="${listeningFor===action?'listening':''}" aria-label="设置${bindingNames[action]}按键">${listeningFor===action?'请按键…':safeText(keyLabel(configuredBindings[action]))}</button></div>`).join('');
  $('binding-hint').textContent=listeningFor?`请按下“${bindingNames[listeningFor]}”的新按键；${listeningFor==='pause'?'点击取消录入可退出':'Esc 可取消录入'}。`:'点击按键，再按下你想使用的新按键。设置自动保存。';
  show('binding-cancel',!!listeningFor);
  const conflicts=Object.keys(bindings).filter(k=>bindings[k]!==configuredBindings[k]);
  if(!listeningFor&&conflicts.length)$('binding-hint').textContent+=' 单人局保留 WASD 和方向键移动，本局改用 '+conflicts.map(k=>bindingNames[k]+' '+keyLabel(bindings[k])).join('、')+'。';
  renderGamepadStatus();
}
function renderControlHint(){
  if(gamepadConnected){
    document.querySelector('.controls-hint').innerHTML='<kbd>左摇杆</kbd> 移动　<kbd>RB</kbd> 闪避　<span>右摇杆瞄准</span><br><span>A 普攻 · RT 锁定 · X / Y / B 技能</span><br><span>Start 休整 · View/Select 营地商店</span>';
    return;
  }
  const solo=singlePlayer(),order=['up','left','down','right'],arrows=['ArrowUp','ArrowLeft','ArrowDown','ArrowRight'];
  const primary=order.map(k=>keyLabel(solo?defaultBindings[k]:bindings[k])).join(' ');
  const spare=arrows.filter(code=>solo||!Object.values(bindings).includes(code)).map(keyLabel).join('');
  const extra=solo?order.map((k,i)=>movementKeys[bindings[k]]?'':keyLabel(bindings[k])+keyLabel(arrows[i])).filter(Boolean).join(' '):'';
  const moveHint=[`<kbd>${safeText(primary)}</kbd>`,spare,safeText(extra)].filter(Boolean).join(' / ');
  document.querySelector('.controls-hint').innerHTML=`${moveHint} 移动　<kbd>${safeText(keyLabel(bindings.dash))}</kbd> 闪避　<span>鼠标瞄准 · 点击锁定敌人</span><br><span>${safeText(keyLabel(bindings.pause))} 休整 · 攻击倒地队友救援</span><br><span>${['ability','secondary','utility'].map(action=>safeText(keyLabel(bindings[action]))).join(' / ')} 角色技能 · ${safeText(keyLabel(bindings.signal))} 集合 · ${safeText(keyLabel(bindings.campTrade))} 商店（营地）</span>`;
}
function renderGamepadStatus(){
  const node=$('gamepad-status');if(!node)return;
  if(node.textContent!==gamepadStatus)node.textContent=gamepadStatus;
  const hint=`左摇杆移动 · 右摇杆瞄准 · RB 闪避 · A 普攻 · X/Y/B 使用 Q/E/R 技能 · RT 锁定/瞄准 · View/Select（按钮8）在中央营地任意位置打开交易；营地外提示返回，不会发集合 · Start/Menu（按钮9）休整 · 升级选卡方向键/左摇杆移动、A 确认、B 返回${lastGamepadButtonDiagnostic?` · 最近输入：${lastGamepadButtonDiagnostic}`:''}`;
  if($('gamepad-hint')&&$('gamepad-hint').textContent!==hint)$('gamepad-hint').textContent=hint;
}
function openControls(){if(state?.status==='playing'&&room?.status==='playing'&&$('game-menu-modal').classList.contains('hidden'))openRest();listeningFor=null;renderBindings();$('quality-mode').value=qualityMode;show('controls-modal');renderMusicSettings();clearControls();}
const musicNames={town:'Town Theme RPG',field:'The Field Of Dreams',explore:'Unexplored Expansion',battle:'Fairy Battles'};
function musicCaption(){
  if(!musicOn)return '配乐已关闭';
  if(!musicVolume)return '配乐已静音 · 音量为 0%';
  if(!audioContext||audioContext.state!=='running')return '点击页面启用配乐';
  const track=music?.trackId;
  if(!track||track==='cc0-loading')return '正在准备配乐…';
  const title=musicNames[track.replace(/^cc0-/,'')];
  return title?'当前配乐 · '+title:'当前使用合成配乐';
}
let musicLabelTimer;
function updateMusicLabel(){
  clearTimeout(musicLabelTimer);
  const label=$('music-track-label'),caption=musicCaption();
  if(label.textContent!==caption)label.textContent=caption;
  // The home screen has no gameplay HUD tick. Follow asynchronous audio changes only while settings are visible.
  if(!$('controls-modal').classList.contains('hidden')){
    musicLabelTimer=setTimeout(()=>{
      if(!$('controls-modal').classList.contains('hidden'))updateMusicLabel();
    },250);
  }
}
function renderMusicSettings(){
  $('music-toggle').textContent=musicOn?'背景音乐：开':'背景音乐：关';
  $('music-toggle').setAttribute('aria-pressed',String(musicOn));
  const volume=Math.round(musicVolume*100);
  $('music-volume').value=volume;
  $('music-volume-label').textContent=volume+'%';
  updateMusicLabel();
}
document.addEventListener('keydown',event=>{
  if(!listeningFor||event.isComposing||!inputFocused||document.hidden||isTyping(event.target))return;
  event.preventDefault();event.stopImmediatePropagation();
  if(event.repeat)return;
  const code=movementCode(event);
  if(code==='Escape'&&listeningFor!=='pause'){listeningFor=null;renderBindings();return;}
  if(event.ctrlKey||event.altKey||event.metaKey||!allowedKey(code)){toast('请选择单个字母、数字、方向键或空格等按键。',true);return;}
  const other=Object.keys(configuredBindings).find(action=>action!==listeningFor&&configuredBindings[action]===code);
  if(other){toast(`该按键已用于“${bindingNames[other]}”，请换一个按键。`,true);return;}
  configuredBindings[listeningFor]=code;storage.set('seasons-bindings',JSON.stringify(configuredBindings));listeningFor=null;clearControls();renderBindings();toast('按键已保存。');
},true);

function renderStageBrief(){
 $('stage-brief').innerHTML=`<div class="brief-heading"><span>✥</span><strong>四季交汇之地</strong><small>4800 × 3200 · 无缝大地图</small></div><p>左上春、右上夏、右下秋、左下冬；中央营地购买六部位装备并锻造克制属性。安全圈从 1:00 开始收缩，12:00 收至中央 1400 × 900。</p><div class="brief-bosses"><span><b>1:15 起每 75 秒</b> 新增 1 只 Boss</span><span><b>10:00</b> 第 8 只登场；12:00 未清除则结算失败</span></div>`;
}
function renderSkillGuide(){
  const currentPlayer=me();
  $('character-guide').innerHTML=(catalog.characters||[]).map(definition=>{const isCurrent=definition.id===(currentPlayer?.character||character);return `<article class="character-guide-card${isCurrent?' selected-character':''}"><div class="character-guide-heading"><h3>${safeText(definition.name|| (definition.id==='shade'?'影猎':'花医'))}</h3><span>${isCurrent?'当前角色':'队友'}</span></div><p>${safeText(definition.role||'')}</p><div class="ability-guide-list">${characterAbilities(definition.id).map(ability=>`<div><b><kbd>${safeText(keyLabel(bindings[abilityBindings[ability.slot]]))}</kbd> ${safeText(ability.icon||'✦')} ${safeText(ability.name)} <small>${ability.cooldown} 秒</small></b><p>${safeText(ability.description)}</p></div>`).join('')}</div><div class="character-paths">${(definition.paths||[]).map(path=>{const chosen=currentPlayer?.character===definition.id&&currentPlayer.characterPath===path.id;return `<section class="character-path${chosen?' chosen':''}"><h4>${safeText(path.icon||'✧')} ${safeText(path.name)}${chosen?` <span>已选择 · ${currentPlayer.pathLevel} / 3</span>`:''}</h4><p>${safeText(path.description)}</p><ol>${(path.levels||[]).map((level,i)=>`<li class="${chosen&&currentPlayer.pathLevel>i?'unlocked':''}">${safeText(level)}${chosen&&currentPlayer.pathLevel>i?' ✓':''}</li>`).join('')}</ol></section>`;}).join('')}</div></article>`;}).join('');
  $('combo-guide').innerHTML=(catalog.combos||[]).map(c=>`<article><strong>${safeText(c.name)}</strong><b>${safeText(c.trigger)}</b><p>${safeText(c.description)}</p></article>`).join('');
  $('pet-guide').innerHTML=`<h3>召唤宠物</h3><p>升级时选择，不占自动技能槽。死亡后30秒自动复活，暂停时停止倒计时。</p>`+(catalog.petBranches||[]).map(p=>`<article><b>${safeText(p.icon)} ${safeText(p.name)}</b><p>${safeText(p.description)}</p></article>`).join('');
  const owned=me()?.skills||[];
  $('skill-guide-grid').innerHTML=catalog.skills.length?catalog.skills.map(skill=>{
    const current=owned.find(s=>s.id===skill.id);
    return `<article class="guide-skill${current?' equipped':''}"><div class="guide-skill-heading"><span class="guide-skill-icon">${safeText(skill.icon||skillIcons[skill.id])}</span><div><h3>${safeText(skill.name)}</h3><small>${current?`已装备 · Lv.${current.level}`:'升级时可学习'}</small></div></div><p>${safeText(skill.description)}</p><div class="skill-branches">${(skill.branches||[]).map(branch=>`<div class="skill-branch${current?.branch===branch.id?' chosen':''}"><b>${safeText(branch.name)}${current?.branch===branch.id?' · 已选择':''}</b><span>${safeText(branch.description)}</span></div>`).join('')}</div></article>`;
  }).join(''):'<p class="modal-subtitle">正在连接营地，稍后即可查看技能。</p>';
}
function renderBestiary(){
 $('bestiary-filters').innerHTML=REGIONS.map(r=>`<button data-bestiary-season="${r.id}" class="${r.id===bestiarySeason?'active':''}" aria-pressed="${r.id===bestiarySeason}">${r.name}区 · ${r.element}克制</button>`).join('');
 const entries=(catalog.bestiary||[]).filter(e=>e.season===bestiarySeason);
 $('bestiary-grid').innerHTML=entries.map(e=>`<article class="bestiary-entry"><canvas width="176" height="140" aria-label="${safeText(e.name)}外观"></canvas><div><small>${safeText(e.category)}</small><h3>${safeText(e.name)}</h3><p>${safeText(e.description)}</p><p class="bestiary-stats">生命 ${Math.round(e.hp)} · 接触伤害 ${e.damage}<br>移速 ${Math.round(e.speed)} · ${REGIONS.find(r=>r.id===e.season).element}克制</p></div></article>`).join('');
 const main=ctx;try{$('bestiary-grid').querySelectorAll('canvas').forEach((canvas,i)=>{ctx=canvas.getContext('2d');ctx.translate(88,83);const scale=Math.min(2.4,40/entries[i].radius);ctx.scale(scale,scale);drawEnemy({...entries[i],x:0,y:0,hp:entries[i].hp,maxHp:entries[i].hp},0,0,true);});}finally{ctx=main;}
}
function openBestiary(){if(state?.status==='playing')openRest();renderBestiary();show('bestiary-modal');}
function openSkillGuide(){clearBufferedAction();renderSkillGuide();show('skill-guide-modal');}
function clearControls(){keys.clear();inputDash=false;gamepadMove={x:0,y:0};clearBufferedAction();clearJoystick();sendInput(true);}
function openRest(){
  if(state?.status!=='playing'||room?.status!=='playing'||pauseIntent!==null||ending)return;
  lecturePause=false;show('game-menu-modal');clearControls();
  if(online&&send({type:'pause',paused:true}))pauseIntent=true;
  renderRest();
}
function closeRest(){
  if(!online){show('game-menu-modal',false);return;}
  if(pauseIntent!==null||ending)return;
  pauseIntent=false;
  if(send({type:'pause',paused:false})){show('game-menu-modal',false);clearControls();}
  else pauseIntent=null;
}
function closeDialog(id){
  if(id==='shop-modal'&&state?.status==='playing'){send({type:'campVisit',open:false});}
  if(id==='controls-modal')listeningFor=null;if(id==='game-menu-modal')closeRest();else show(id,false);
}
function syncRest(){
  const held=!!state?.pausedBy?.some(p=>p.id===playerId);
  if(pauseIntent!==null&&held===pauseIntent)pauseIntent=null;
  if(lecturePause&&(!canHoldStage()||(!held&&pauseIntent!==true)))lecturePause=false;
  if(held&&!lecturePause&&pauseIntent!==false&&!me()?.choices?.length&&room?.status==='playing')show('game-menu-modal');
  if(!$('game-menu-modal').classList.contains('hidden'))renderRest();
}
function renderRest(){
  const current=me(),path=pathDefinition(current);$('rest-ability').innerHTML=characterAbilities(current?.character).map(ability=>`<span><b>${safeText(keyLabel(bindings[abilityBindings[ability.slot]]))} · ${safeText(ability.name)}</b>：${safeText(ability.description)}</span>`).join('')+`<strong class="rest-path">${path?`${safeText(path.icon||'✧')} ${safeText(path.name)} · 强化 ${current.pathLevel} / 3`:'角色路线待选择 · 升级时决定技能强化方向'}</strong>`;
  if(!state)return;
  const own=me(), held=state.pausedBy||[], others=held.filter(p=>p.id!==playerId);
  $('rest-status').textContent=connectionHint()||(held.some(p=>p.id===playerId)?'战斗与计时已暂停，可以整理装备和技能。':'正在与队友同步休整…');
  $('resume-run').disabled=!online||pauseIntent!==null||ending;
  $('quit-run').disabled=!online||ending;
  const quitLabel=!online?'重连后可结算':ending?'正在结算…':'结束本局并结算';
  if($('quit-run').textContent!==quitLabel)$('quit-run').textContent=quitLabel;
  $('resume-run').innerHTML=others.length?'我准备好了 <span>→</span>':'继续游戏 <span>→</span>';
  const signature=JSON.stringify([state.stage,Math.floor(state.time),own?.level,own?.skills,own?.characterPath,own?.pathLevel,others.map(p=>p.name)]);
  if(signature===restSignature)return;restSignature=signature;
  const totalDur=state.rules?.duration||720;
  $('rest-summary').innerHTML=`<span>${safeText(stageDef(state.stage).name)}</span><b>${formatTime(state.time)} <small>/ ${formatTime(totalDur)}</small></b><span>Lv.${own?.level||1}</span>`;
  $('rest-loadout').innerHTML=(own?.skills||[]).map(current=>{
    const skill=catalog.skills.find(s=>s.id===current.id),branch=skill?.branches?.find(b=>b.id===current.branch);
    return `<article class="loadout-skill"><span>${safeText(skill?.icon||skillIcons[current.id]||'✦')}</span><div><strong>${safeText(skill?.name||current.id)} <small>Lv.${current.level}</small></strong><p>${branch?`${safeText(branch.name)} · ${safeText(branch.description)}`:safeText(skill?.description||'')} </p></div></article>`;
  }).join('');
}
/* ---------------- 中央主信息槽 ----------------
   季节横幅 / 双人协作引爆 / 首领公告 三者共用 Boss 血条下方同一个槽位：
   · 同一时刻只显示一条，绝不纵向叠成一堵墙；
   · 优先级 首领公告 > 双人协作引爆 > 季节横幅，最低优先级的季节横幅永远不抢占别人；
   · 位置由 CSS 的 `top:calc(100% + 16px)` 绑定在顶部中列末尾，不会压到主角头顶。 */
function mainSlotElement(kind){
  return kind==='boss'?$('game-notice'):kind==='coop'?$('combo-banner'):$('season-banner');
}
function publishMainSlot(kind,html,ms){
  const now=performance.now(),priority=MAIN_SLOT_PRIORITY[kind]||0;
  mainSlot.kind=kind;mainSlot.priority=priority;mainSlot.publishedAt=now;mainSlot.until=now+ms;
  const element=mainSlotElement(kind);
  if(!element)return false;
  if(kind==='boss')element.textContent=html;else element.innerHTML=html;
  syncMainSlot();
  return true;
}
const seasonTime=createVisibleTimer();
let pendingSeason='';
function syncMainSlot(){
  const now=performance.now();
  if(mainSlot.until<=now){mainSlot.kind='';mainSlot.priority=0;}
  const kind=mainSlot.kind;
  const allowed=pendingSeason && !kind && !document.hidden && online && state?.status==='playing' &&
    !state.paused && !me()?.choices?.length && !anyGameplayBlockingModalOpen() &&
    $('choice-modal').classList.contains('hidden') && $('result-modal').classList.contains('hidden');
  const visible=seasonTime(pendingSeason,now/1000,allowed);
  $('season-banner')?.classList.toggle('hidden',!visible);
  $('combo-banner')?.classList.toggle('hidden',kind!=='coop');
  $('game-notice')?.classList.toggle('visible',kind==='boss');
  if(kind)noticeUntil=mainSlot.until;
}
document.addEventListener('visibilitychange',syncMainSlot);
document.addEventListener('visibilitychange',()=>{if(document.hidden){clearPointerAim();clearControls();}});
function resetMainSlot(){
  pendingSeason='';
  seasonTime('',performance.now()/1000,false);
  mainSlot.kind='';mainSlot.priority=0;mainSlot.until=0;
  $('season-banner')?.classList.add('hidden');
  $('combo-banner')?.classList.add('hidden');
  $('game-notice')?.classList.remove('visible');
  noticeUntil=0;
}
/* 局内 Toast 安全高度：始终高出整块技能列（.skill-area / #ability-bar 里更靠上的那条顶边）
   至少 16px，既不压住 Q/E/R/空格 图标，也不遮住技能列上方的营地与成长提示。 */
function syncToastSafeArea(){
  const bar=$('ability-bar'),area=document.querySelector('.skill-area');
  const tops=[bar,area].map(node=>node?.getBoundingClientRect()).filter(rect=>rect&&rect.height>0).map(rect=>rect.top);
  if(!tops.length)return;
  const top=Math.min(...tops);
  const bottom=Math.max(120,Math.round(window.innerHeight-top+16));
  if(Math.abs(bottom-toastSafeBottom)<1)return;
  toastSafeBottom=bottom;
  document.documentElement.style.setProperty('--toast-safe-bottom',`${bottom}px`);
}
function syncToastLayer(){
  const container=$('toast-container');
  if(!container)return;
  const inGame=!$('game-screen').classList.contains('hidden');
  const modalOpen=[...document.querySelectorAll('.modal')].some(item=>!item.classList.contains('hidden'));
  container.classList.toggle('in-run',inGame&&!modalOpen);
  if(inGame&&!modalOpen)syncToastSafeArea();
}
function clearSummonHint(){
  document.querySelector('#toast-container [data-hint="summon"]')?.remove();
}
function clearBattleView(){
  clearPointerAim();
  bindings=configuredBindings;
  timerLabel=null;
  clearSummonHint();
  resetFrames();resetRequests();show('pause-banner',false);hudText('pause-banner','');
  state=null;pauseIntent=null;lecturePause=false;restSignature='';lastResult=null;continuing=false;listeningFor=null;
  heroAnimationState.reset();heroDashAnimationState.reset();
  clearTimeout(choiceUnlockTimer);
  seasonHint=createSeasonHint();weaponKey='';shopSignature='';shopBusy=false;
  $('boss-ledger').parentElement.open=false;
  hudText('affinity-tip','');updateWeaponHud(null,REGIONS[0]);
  lastTpSeq=0;lastBannerSeason='';lastTimelineKey='';seenComboBeams.clear();heroCastPulses.clear();
  bufferedAction=null;userZoom=1;targetZoom=1;directorPanelOpen=false;directorGodMode=false;devDebugOpen=false;devOverlay=false;
  document.querySelector('.shop-card')?.classList.remove('camp-shop-mode');
  resetMainSlot();$('camp-prompt-pill')?.classList.add('hidden');
  syncDirectorUI();
  interpolated.clear();motion.clear();particles.length=0;floatingTexts.length=0;damageNumbers.clear();hitReactions.clear();bursts.clear();cameraShake.clear();enemyBorn.clear();deathGhosts.length=0;stepPhase.clear();choiceSignature='';choosing=false;lastNotice='';noticeUntil=0;lastInput='';
  clearControls();for(const id of ['game-screen','choice-modal','result-modal','game-menu-modal','skill-guide-modal','bestiary-modal','controls-modal','shop-modal'])show(id,false);show('menu');
}
function renderResultActions(){
  if(!lastResult)return;
  const host=room?.hostId===playerId, hasNext=lastResult.victory&&lastResult.stage<catalog.stages.length-1;
  show('result-next',host&&hasNext);show('result-retry',host);
  $('result-next').disabled=continuing||!online;
  $('result-retry').disabled=continuing||!online;
  $('result-back').disabled=!online||leaving||continuing;
  $('result-party-hint').textContent=connectionHint()||(host?'再来一局会返回房间，准备好后点出发。':'等待房主重开，或返回主菜单。');
}
function continueJourney(next){
  if(continuing||!lastResult||room?.hostId!==playerId)return;
  continuing=send({type:'continue',next});renderResultActions();
}

function show(id,visible=true){
  const node=$(id);
  if(node.classList.contains('hidden')===!visible)return;
  node.classList.toggle('hidden',!visible);
  if(id==='game-screen'){
    clearTimeout(arrivalTimer);
    sceneReady=false;
    arrival.hidden=!visible;
    if(visible){
      // Let the existing rig stand in for a stalled download. A failed render
      // must not cover the menu forever, or enable blind movement on timeout.
      actorDeadline=performance.now()+2000;
      arrivalTimer=setTimeout(()=>{arrival.hidden=true;},5000);
    }
  }
  if(gamepadModalIds.includes(id)){
    if(visible)queueMicrotask(()=>focusModalInitial(node));
    else{gamepadModalOwner=null;previousModalNavigation={};node.querySelectorAll('.gamepad-focused').forEach(item=>item.classList.remove('gamepad-focused'));}
  }
  if(id==='game-screen'||node.classList.contains('modal'))syncToastLayer();
}
function toast(message,error=false){for(const old of $('toast-container').children)if(old.textContent===message)old.remove();while($('toast-container').children.length>=2)$('toast-container').firstElementChild.remove();const element=document.createElement('div');element.className=`toast${error?' error':''}`;element.textContent=message;
  if(message && message===petRequirement(me(),'secondary'))element.dataset.hint='summon';
  $('toast-container').append(element);
  setTimeout(()=>element.remove(),error?6500:3800);
}
function formatTime(time=0){const n=Math.max(0,Math.floor(time));return `${String(Math.floor(n/60)).padStart(2,'0')}:${String(n%60).padStart(2,'0')}`;}
function me(){return state?.players.find(p=>p.id===playerId);}
function stageDef(id=selectedStage){return catalog.stages.find(s=>s.id===id)||catalog.stages[0];}
function seasonFor(){return seasons[state?regionAt(camera.x,camera.y).id:selectedSeason]||seasons.spring;}
function themeAt(x,y){return Object.fromEntries(['ground','grass','light','path','shadow','accent'].map(k=>[k,mixColor(x,y,REGIONS.map(r=>seasons[r.id][k]))]));}
function nearbyBoss(){
  const p=me();if(!p||!state)return null;
  let nearest=null,limit=850**2;
  for(const e of state.enemies){
    if(e.hp<=0||(e.kind!=='boss'&&e.kind!=='mini'))continue;
    const d=(e.x-p.x)**2+(e.y-p.y)**2;
    if(d>=850**2)continue;
    if(e.isShowcaseBoss){nearest=e;break;}
    if(d<limit){nearest=e;limit=d;}
  }
  return nearest?{...nearest,name:nearest.bossName}:null;
}
function musicSeason(){const p=me();if(!p)return selectedSeason;const current=seasons[lastMusicSeason]?lastMusicSeason:regionAt(p.x,p.y).id,w=seasonWeights(p.x,p.y);if(w[REGIONS.findIndex(r=>r.id===current)]<.35)lastMusicSeason=regionAt(p.x,p.y).id;return lastMusicSeason||current;}
let lastMusicSeason='spring';
function send(message){if(socket?.readyState!==WebSocket.OPEN||!online){if(!['input','ping'].includes(message.type))toast('还没连上服务器，稍等。',true);return false;}socket.send(JSON.stringify(message));return true;}
function setOnline(value){
  online=value;
  $('connection').className=`connection ${value?'online':'offline'}`;
  $('connection').innerHTML=`<i></i>${value?'营地已连接':superseded?'已在另一窗口登录':connectionAttempt?'正在重新连接':'正在连接'}`;
  if(!value){pendingRename=null;shopBusy=false;networkRtt=null;networkKbps=0;}
  renderNetwork();renderProfile();renderResultActions();
  if(room?.status==='lobby')renderLobby();
  if(state){
    renderPauseBanner();
    if(!$('game-menu-modal').classList.contains('hidden'))renderRest();
  }
}
function renderNetwork(){const label=$('ping-label');label.textContent=!online?(superseded?'已在另一窗口登录':'正在重新连接…'):networkRtt===null?'检测网络…':`${Math.round(networkRtt)} ms · ${networkRtt>200?'延迟偏高':networkRtt>100?'连接正常':'连接流畅'}`;label.classList.toggle('slow',!online||networkRtt>200);$('network-detail').textContent=online&&networkKbps?`接收 ${networkKbps.toFixed(1)} KB/s`:superseded?'此窗口已停止连接':'网络数据同步中';}
async function connect(){
  const myNonce=++connectNonce;
  superseded=false;lastDelivery=0;resetFrames(); // deliveryId is per socket, seq is per round.
  clearTimeout(reconnectTimer);clearBufferedAction();setOnline(false);
  if(!directorTokenValue&&window.seasonsDesktop?.getDirectorToken){
    try{directorTokenValue=await window.seasonsDesktop.getDirectorToken();}catch{}
  }
  if(myNonce!==connectNonce)return;
  const current = new WebSocket(`${location.protocol==='https:'?'wss':'ws'}://${location.host}/ws`);socket=current;
  current.addEventListener('open',()=>{if(current!==socket)return;current.send(JSON.stringify({type:'hello',stateProtocol:'delta-v2',token:token||undefined,name:identityStore.get('seasons-name')||(isDemoBuild()?DEMO_DEFAULT_NAME:undefined),directorToken:directorTokenValue||undefined}));});
  current.addEventListener('message',event=>{if(current!==socket)return;networkBytes+=textEncoder.encode(event.data).byteLength;const now=performance.now();if(now-networkBytesAt>=1000){networkKbps=networkBytes/(now-networkBytesAt)*1000/1024;networkBytes=0;networkBytesAt=now;renderNetwork();}let data;try{data=JSON.parse(event.data);}catch{if(room?.status==='playing')requestFullState();return;}if(data&&typeof data==='object')receive(data);});
  current.addEventListener('error',()=>{});
  current.addEventListener('close',event=>{
    if(current!==socket)return;
    superseded=event.code===4000;
    clearTimeout(reconnectTimer);clearTimeout(repairTimer);repairTimer=0;
    pendingAction=false;pendingSolo=false;resetRequests();
    if(!superseded)connectionAttempt++;
    setOnline(false);clearControls();
    if(superseded){toast(otherWindow,true);return;}
    reconnectTimer=setTimeout(connect,Math.min(6000,800+connectionAttempt*650));
  });
}
// keepIntent=true 时保留 ?intent=，等真正进入 playing 再一起清掉；
// 否则断线重连后 URL 已经干净、内存里的 intent 也丢了，就会卡在 lobby。
function consumeStartupQuery(keepIntent=false){
  const p=new URLSearchParams(location.search);
  let changed=false;
  for(const k of ['intent','directorToken','mode','companion','preset']){
    if(keepIntent&&k==='intent')continue;
    if(p.has(k)){p.delete(k);changed=true;}
  }
  if(changed){
    const q=p.toString();
    history.replaceState(null,'',location.pathname+(q?`?${q}`:''));
  }
}
function markIntentConsumed(){
  if(!pendingIntent)return;
  pendingIntent='';
  consumeStartupQuery(false);
}
function switchIdentity(nextToken){token=nextToken;nextToken?identityStore.set('seasons-token',nextToken):identityStore.remove('seasons-token');clearTimeout(reconnectTimer);const old=socket;socket=null;old?.close();resetToMenu();connect();show('settings-modal',false);}
// Keep the decoded state immutable: delta frames reuse their predecessors.
// The packaged server runs on this machine. On another host use arrival
// time rather than assuming synchronised wall clocks.
const localClock = ['127.0.0.1','localhost','[::1]'].includes(location.hostname);
let warningAgeAtArrival = 0;
function warningAgeMs(now) {
  if (state.paused) return 0;
  return warningAgeAtArrival + Math.max(0, now - lastSnapshotAt);
}
function receive(message){
  if(message.type==='stateFrame'){
    // Late snapshots must not reopen play after returning to the lobby or leaving.
    if(!room||room.status==='lobby')return;
    const decoded=decodeState(message);
    if(!decoded)return;
    message={type:'state',state:decoded};
  }
  if(message.renameId!==undefined){
    if(message.renameId!==pendingRename?.renameId)return;
    const {name}=pendingRename;pendingRename=null;
    if(message.type==='error')return toast(message.message,true);
    profile.name=message.profile.name;
    identityStore.set('seasons-name',profile.name);
    if($('player-name').value.trim()===name)$('player-name').value=profile.name;
    return toast(isDemoBuild()?'已更新本次试玩的名字。':'名字已保存。');
  }
  if(message.type==='welcome'){
    const editingName=playerId===message.playerId&&!$('settings-modal').classList.contains('hidden')&&$('player-name').value!==profile.name;
    if(message.buildMode==='demo'&&identityStore!==sessionStore){
      // 浏览器直开演示版时首帧才知道 buildMode：切到 sessionStorage，之后的写入不再落到共享 localStorage。
      const carried=token||identityStore.get('seasons-token')||'';
      identityStore=sessionStore;
      if(carried&&!identityStore.get('seasons-token'))identityStore.set('seasons-token',carried);
    }
    token=message.token;identityStore.set('seasons-token',token);playerId=message.playerId;profile=message.profile;catalog=message.catalog||catalog;connectionAttempt=0;inputSeq=0;lastInput='';lastInputAt=0;congestionSince=0;motion.clear();
    buildMode=message.buildMode==='demo'?'demo':'dev';
    $('profile-local').classList.toggle('hidden',isDemoBuild());
    $('profile-temporary').classList.toggle('hidden',!isDemoBuild());
    directorAllowed=!!message.directorAllowed;
    if(!directorAllowed&&directorTokenValue)send({type:'authDirector',token:directorTokenValue});
    // 启动器点名的节奏优先（standard/stage）；没有点名才回落版本默认：演示版舞台局、开发版标准局。
    if(startupPreset&&!presetInitialized){selectedPreset=startupPreset;presetInitialized=true;}
    if(!presetInitialized){selectedPreset=buildMode==='demo'?'stage':'standard';presetInitialized=true;}
    if(startupCompanion!==null)aiCompanion=startupCompanion!=='0'&&startupCompanion!=='false';
    updateBuildBadge();
    setOnline(true);send({type:'ping',sent:Date.now()});renderMenu();if(!editingName)$('player-name').value=profile.name||'';syncDirectorUI();
    if(pendingHashPanel){
      const panel=pendingHashPanel;pendingHashPanel='';
      if(panel==='profile'){show('settings-modal');$('player-name').value=profile.name||'';}
      else if(panel==='bestiary'){openBestiary();}
      else if(panel==='forge'){renderShop();show('shop-modal');}
    }
    // 启动参数里的临时键（directorToken/mode/companion）立刻从地址栏抹掉，
    // 但 ?intent= 要留到真正进入 playing 再消费，否则断线重连会卡在 lobby。
    consumeStartupQuery(true);
    if(!intentApplied&&pendingIntent){
      intentApplied=true;
      const intent=pendingIntent;
      if(intent==='stage'){
        if(!message.activeRoomCode){
          character='shade';storage.set('seasons-character','shade');
          selectedPreset='stage';aiCompanion=true;companionCharacter='bloom';
          setPrepMode('solo');renderCharacters();renderPresetAndCompanion();
          pendingAction=true;pendingSolo=true;
          if(!send({type:'create',stage:0,difficulty:'normal',character:'shade',preset:'stage',aiCompanion:true,companionCharacter:'bloom'})){pendingAction=false;pendingSolo=false;}
        }
      }else if(intent==='solo'){
        setPrepMode('solo');
        aiCompanion=startupCompanion==='0'||startupCompanion==='false'?false:true;
        renderPresetAndCompanion();
        // 启动器点名了节奏（如“自由试玩（标准局）”）就直接落一局，不用再回菜单点出发。
        if(startupPreset&&!message.activeRoomCode)createJourney(true);
      }else if(intent==='online'){
        setPrepMode('online');
      }else if(intent==='continue'){
        if(message.activeRoomCode){
          const targetCode=message.activeRoomCode;
          setTimeout(()=>{if(!room&&online)send({type:'join',code:targetCode,character});},80);
        }else{
          const savedChar=storage.get('seasons-character'),savedDiff=storage.get('seasons-difficulty');
          if(['shade','bloom','gale','blade'].includes(savedChar))character=savedChar;
          if(catalog.difficulties?.some(d=>d.id===savedDiff))difficulty=savedDiff;
          if(!companionManuallyChosen||companionCharacter===character)companionCharacter=defaultCompanionFor(character);
          renderCharacters();renderDifficulties();renderPresetAndCompanion();
        }
      }else if(startupMode==='solo'||startupMode==='online'){
        setPrepMode(startupMode);
      }
    }
  } else if(message.type==='directorAuth'){
    directorAllowed=!!message.allowed;
    syncDirectorUI();
  } else if(message.type==='directorResult'){
    if(message.ok&&message.action==='toggleGod'){directorGodMode=!!message.godMode;syncDirectorUI();}
  } else if(message.type==='profile'){if(shopBusy)toast(shopBusy.type==='starUpgrade'?'角色升星已保存':'永久培养已保存');shopBusy=false;profile=message.profile;renderProfile();renderStages();
  } else if(message.type==='campEjected'){show('shop-modal',false);shopBusy=false;clearControls();toast(message.message,true);
  } else if(message.type==='campResult'){shopBusy=false;toast(message.message);shopSignature='';
  } else if(message.type==='room'){
    room=message.room;pendingAction=false;syncBindings();
    if(room.status!=='lobby'){starting=false;pendingReady=null;}
    else if(room.players.find(p=>p.id===playerId)?.ready===pendingReady)pendingReady=null;
    if(room.status==='lobby'&&(state||lastResult)){clearBattleView();selectedStage=room.stage;selectedSeason='spring';difficulty=room.difficulty;renderMenu();}
    renderLobby();renderResultActions();
    if(room.status==='playing'){show('menu',false);show('lobby-modal',false);show('game-screen');resize();syncDirectorUI();markIntentConsumed();}
    if(pendingSolo&&room.status==='lobby'){pendingSolo=false;send({type:'start',preset:selectedPreset,aiCompanion,companionCharacter});}
  } else if(message.type==='state'){
    const next=message.state, oldMe=me();
    let downChanged=false,rescueChanged=false;
    const pauseChanged=next.pauseReason!==state?.pauseReason||next.paused!==state?.paused;
    if(state&&!next.paused&&oldMe){for(const p of next.players){const prior=state.players.find(a=>a.id===p.id);if(prior&&p.attackSerial>prior.attackSerial&&Math.hypot(p.x-oldMe.x,p.y-oldMe.y)<850)combatAudio?.play(p.attackSound,p.id===playerId?1:.45);}}

    if(next.players){
      // 收快照时推进动作/冲刺边沿，和绘制帧共用 performance.now() 单调时钟。
      const animNow=performance.now()/1000, aliveIds=[];
      for(const p of next.players)if(!p.dead){aliveIds.push(p.id);heroAnimationState.ingest(p,animNow);heroDashAnimationState.ingest(p,animNow);}
      heroAnimationState.retain(aliveIds);heroDashAnimationState.retain(aliveIds);
      const nextMe=next.players.find(p=>p.id===playerId);
      for(const p of next.players){
        const prior=state?.players?.find(a=>a.id===p.id);
        if(prior){
          if(p.dead!==prior.dead)downChanged=true;
          else if(p.dead&&(p.reviveProgress!==prior.reviveProgress||p.reviveRequired!==prior.reviveRequired))rescueChanged=true;
          for(const slot of ['primary','secondary','utility']){
            if((p.abilityCooldowns?.[slot]||0)>(prior.abilityCooldowns?.[slot]||0)+.4){
              heroCastPulses.set(p.id,{until:performance.now()+900,slot,character:p.character});
            }
          }
          if(p.attackSerial>prior.attackSerial&&(p.character==='bloom'||p.character==='gale')){
            heroCastPulses.set(p.id,{until:performance.now()+650,slot:'auto',character:p.character});
          }
        }
      }
      if(oldMe&&nextMe&&nextMe.hp<oldMe.hp-1){const lost=oldMe.hp-nextMe.hp,big=lost>=(nextMe.maxHp||100)*.18;damageFlash=big?.34:.25;cameraShake.kick(big?5:3);damageNumbers.add({x:nextMe.x,y:nextMe.y-52,amount:lost,kind:'hurt'});spawnParticles(nextMe.x,nextMe.y,'#cf7a66',7);tone(95,.055,'triangle',.035);}
      if(state&&next.kills>state.kills){const survivingIds=new Set(next.enemies.map(e=>e.id)),gone=state.enemies.filter(e=>!survivingIds.has(e.id));for(const e of gone.slice(0,12)){const bigKill=e.kind==='boss'||e.kind==='mini'||e.fieldBoss,seasonColor={spring:'#a3b877',summer:'#d79a5a',autumn:'#bd8848',winter:'#b5d3ca'}[e.season||stageDef(next.stage).season]||'#8a7a5c';spawnParticles(e.x,e.y,seasonFor(next.stage).accent,7);spawnInkMotes(particles,e.x,e.y-((e.radius||15)*.3),performanceMode?4:9);spawnShards(e.x,e.y,e.radius||15,seasonColor,bigKill?14:9,performance.now(),bigKill);addInkStain(e.x,e.y,e.radius||15,e.season||stageDef(next.stage).season,performance.now(),bigKill);if(deathGhosts.length<16&&inView(e.x,e.y,80))deathGhosts.push({enemy:{...e,hp:0,attacking:false,charging:false,fuse:false,casting:false,frozen:true},at:performance.now()});if(bigKill){const tier=HIT_TIERS.finisher;bursts.add('ring',e.x,e.y,(e.radius||30)*1.3);spawnSparks(e.x,e.y,0,0,'#ffe2a0',tier.sparks);spawnInkMotes(particles,e.x,e.y,14);addAfterglow(e.x,e.y,(e.radius||30)*1.15,e.kind==='boss'?'#ffd9a0':'#f0d8b0',performance.now());ambientFlash=Math.max(ambientFlash,.5);damageFlash=Math.max(damageFlash,.22);if(oldMe&&Math.hypot(e.x-oldMe.x,e.y-oldMe.y)<900)cameraShake.kick(tier.shake);}else if(!performanceMode)bursts.add('ring',e.x,e.y,(e.radius||15)*.8);}if(performance.now()-lastTone>150){tone(240+Math.random()*170,.025,'sine',.015);lastTone=performance.now();}}
      if(oldMe&&nextMe&&nextMe.level>oldMe.level)tone(660,.22,'sine',.06);
    }
    if(state&&!next.paused)enemyHitFeedback(state.enemies,next);for(const effect of next.effects||[]){
      if(seenEffects.has(effect.id))continue;seenEffects.add(effect.id);
      if(state&&!next.paused&&oldMe&&Math.hypot(effect.x-oldMe.x,effect.y-oldMe.y)<650){
        const sampleCue=sampledCombatCue(effect);
        if(sampleCue)combatAudio?.play(sampleCue,sampleCue==='enemyDeath' ? .24 : .32);
        else if(['hit','petFlame','petBite','petWind'].includes(effect.kind))combatAudio?.play(effect.kind,.35);
      }
      if(effect.amount&&inView(effect.x,effect.y))damageNumbers.add({x:effect.x,y:effect.y-15,amount:effect.amount,critical:!!effect.critical,kind:effect.kind==='heal'?'heal':'normal'},{limit:reducedMotion?4:performanceMode?6:10});
      if(state&&!next.paused&&effect.kind==='hit'&&effect.critical)critFeedback(effect,next);
      if(['guardBreak','signal'].includes(effect.kind))spawnParticles(effect.x,effect.y,'#e9dca3',6);
      if(effect.kind==='combo'){if(!reducedMotion)cameraShake.kick(HIT_TIERS.skill.shake);tone(620,.14,'sine',.035);}
      if(effect.kind==='explore'){spawnParticles(effect.x,effect.y,effect.color||'#e9dca3',18);tone(740,.28,'sine',.055);}
    }
    const activeEffects=new Set((next.effects||[]).map(e=>e.id));for(const id of seenEffects)if(!activeEffects.has(id))seenEffects.delete(id);
    for(const beam of next.comboBeams||[]){
      if(seenComboBeams.has(beam.id))continue;seenComboBeams.add(beam.id);
      // 协作技只刷 DOM 横幅 + 世界光束连线：世界里的文字只在 beam 本体里，不再重复刷屏。
      publishMainSlot('coop',`✦ ${safeText(beam.title||'双人协作技')} · 协作 ✦`,2400);
    }
    const activeBeams=new Set((next.comboBeams||[]).map(b=>b.id));for(const id of seenComboBeams)if(!activeBeams.has(id))seenComboBeams.delete(id);
    motion.setBodies([...next.players,...next.enemies,...(next.pets||[])]);
    motion.ingest([...next.players,...next.enemies,...(next.pets||[]),...next.projectiles],performance.now(),{localId:playerId,paused:next.paused&&next.pauseReason!=='camp',net:next.net,arena:next.arena});
    const teleported=(next.tpSeq||0)!==lastTpSeq;
    if(teleported){
      lastTpSeq=next.tpSeq||0;
      const snapMe=next.players?.find(p=>p.id===playerId)||next.players?.[0];
      if(snapMe){camera.x=snapMe.x;camera.y=snapMe.y;}
      motion.clear();interpolated.clear();
    }
    const stamp=next.net?.serverTime;
    warningAgeAtArrival=localClock&&Number.isFinite(stamp)&&stamp>0 ? Math.max(0,Date.now()-stamp) : 0;
    state=next;lastSnapshotAt=performance.now();if(state.paused)clearBufferedAction();
    if((pauseChanged&&state.paused&&state.pauseReason!=='camp')||(!oldMe?.dead&&me()?.dead))clearControls();
    syncRest();syncDirectorUI();
    if(next.status==='playing'){markIntentConsumed();const visiting=next.shoppingBy?.includes(playerId);if(visiting!==!$('shop-modal').classList.contains('hidden')){show('shop-modal',!!visiting);clearControls();shopSignature='';if(visiting){
      forgeSeason=bossProgress(next,me(),REGIONS).region?.id||REGIONS[0].id;
      renderShop();
    }}}
    show('menu',false);show('lobby-modal',false);show('game-screen');
    const freshNotice=!next.paused&&next.notice!==lastNotice;
    // Pause state already has a dedicated cue. Spawn location and affinity can differ.
    if(next.paused){
      if(mainSlot.kind==='boss'){mainSlot.until=0;syncMainSlot();}
    }else if(freshNotice){
      lastNotice=next.notice;
      const latest=next.bossLog.at(-1);
      const notice=!directorAllowed&&next.notice?.includes('F1–F7') ?
          'WASD / 方向键移动 · 空格闪避 · Q E R 施放技能' :
          latest&&next.notice?.includes('只Boss '+latest.name)
        ? `第 ${latest.wave} 只流程 Boss · ${latest.name}${next.notice.includes('暂退')?'（支线首领暂退）':''}`
        : next.notice?.replace(/^(左上春|右上夏|右下秋|左下冬)区出现野外Boss/,(_,corner)=>corner.slice(-1)+'属性野外首领出现');
      if(notice&&!notice.startsWith('中央营地为安全区'))publishMainSlot('boss',notice,3200);
    }
    updateChoices();
    if(!oldMe||downChanged||pauseChanged||teleported||(freshNotice&&next.preset==='standard')||oldMe.inCamp!==me()?.inCamp||performance.now()-lastHud>120){updateHud();lastHud=performance.now();}
    // Keep the card in step with the world label without refreshing the whole HUD on every hit.
    else if(rescueChanged)playerHud?.(state.players,playerId);
  } else if(message.type==='result'){
    if(message.profile)profile=message.profile;renderProfile();showResult(message.result);
  } else if(message.type==='error'){
    shopBusy=false;toast(message.message||'操作未完成，请重试。',true);pendingAction=false;pendingSolo=false;choosing=false;choiceSignature='';resetRequests();if(room?.status==='lobby')renderLobby();renderResultActions();renderProfile();if(state){updateChoices();syncRest();}
    if(!online){show('settings-modal');const details=$('settings-modal').querySelector('details');details.open=true;}
  } else if(message.type==='left'){markIntentConsumed();resetToMenu();
  } else if(message.type==='pong'){const rtt=Math.max(0,Date.now()-message.sent);networkRtt=networkRtt===null?rtt:networkRtt*.6+rtt*.4;motion.setLatency(rtt);renderNetwork();}
}
function resetToMenu(){clearBattleView();room=null;state=null;interpolated.clear();motion.clear();particles.length=0;floatingTexts.length=0;damageNumbers.clear();hitReactions.clear();bursts.clear();cameraShake.clear();enemyBorn.clear();deathGhosts.length=0;stepPhase.clear();pendingAction=false;pendingSolo=false;choosing=false;choiceSignature='';lastNotice='';keys.clear();inputDash=false;homePadPhase='character';homePadCharacterIndex=Math.max(0,['shade','bloom','gale','blade'].indexOf(character));homePadNavigation={};homePadInitialized=false;$('home-settings-menu').open=false;for(const id of ['game-screen','lobby-modal','choice-modal','result-modal','game-menu-modal'])show(id,false);show('menu');renderMenu();}
function renderMenu(){renderSeasons();renderStages();renderProfile();renderCharacters();renderDifficulties();renderPresetAndCompanion();syncMenuGamepadHint();updateBuildBadge();if(!$('skill-guide-modal').classList.contains('hidden'))renderSkillGuide();}
function renderSeasons(){$('season-tabs').innerHTML='';}
function renderStages(){
 selectedStage=0;$('season-description').textContent='一张四季相连的大地图 · 每局从中央营地出发';
 $('progress-label').textContent='1 张大地图 · 4 个生态区';
 $('stage-list').innerHTML=`<div class="world-overview" aria-label="四季大地图：左上春、右上夏、左下冬、右下秋，中央营地"><div class="map-region spring"><strong>春</strong><small>花草</small></div><div class="map-region summer"><strong>夏</strong><small>火热</small></div><div class="map-region winter"><strong>冬</strong><small>冰霜</small></div><div class="map-region autumn"><strong>秋</strong><small>丰收</small></div><b>⌂ 中央营地 · 全队共同出发</b></div><p class="fine-print">四季区域无缝相连 · 每局从地图中央营地开始</p>`;renderStageBrief();renderProfile();
}
function renderDifficulties(){$('difficulty-options').innerHTML=catalog.difficulties.map(d=>`<button data-difficulty="${d.id}" class="${d.id===difficulty?'active':''}" title="${safeText(d.description)}">${safeText(d.name)}</button>`).join('');$('difficulty-hint').textContent=catalog.difficulties.find(d=>d.id===difficulty)?.description||'';}
function renderCharacters(){const definition=characterDefinition(character);const playstyle={shade:'远程',bloom:'辅助',gale:'召唤',blade:'近战'}[character]||'玩家';if(definition)$('character-detail').innerHTML=`<strong>${playstyle}</strong><div class="character-ability-preview">${characterAbilities(character).map(ability=>`<span title="${safeText(ability.description)}"><kbd>${safeText(keyLabel(bindings[abilityBindings[ability.slot]]))}</kbd> ${safeText(ability.name)}</span>`).join('')}</div><p>${(definition.paths||[]).map(path=>safeText(path.name)).join(' / ')} · 升级时三选一路线 <button class="text-button" data-open-character-guide>查看技能与路线 ↗</button></p>`;document.querySelectorAll('[data-character]').forEach(button=>{const selected=button.dataset.character===character;button.classList.toggle('active',selected);button.setAttribute('aria-pressed',String(selected));document.querySelector(`.portrait-${button.dataset.character}`)?.classList.toggle('selected',selected);});}
let shopBusy=false,shopFilter='stars',metaSeason='spring';
let forgeSeason='spring',shopSignature='';
function formatGold(value){
 const cents=Math.round(Number(value)*100);
 return Number.isFinite(cents)&&cents>0?String(cents/100):'0';
}
function passiveValue(slot,scale){return ((slot[slot.passiveStat]||0)*scale*(slot.passiveUnit==='%'?100:1)).toFixed(1)+slot.passiveUnit;}
function gearCore(slot,scale=1){return `攻击 +${(slot.power*scale*100).toFixed(1)}% · 防御 +${((slot.armor||0)*scale*100).toFixed(1)}% · 移速 +${(slot.speed*scale).toFixed(1)}`;}
function gearBias(slot){const [attack=0,defense=0,speed=0]=slot.bias||[];return `倾向 攻${Math.round(attack*100)} / 防${Math.round(defense*100)} / 速${Math.round(speed*100)}`;}
function campSignature(p){
 return JSON.stringify([p.gold,p.runGear,state.shopReady,state.shoppingBy,p.hp>=p.maxHp,shopBusy]);
}
function updateCampStatus(){
 const progress=bossProgress(state,me(),REGIONS),target=progress.region;
 const objective=target?`${progress.scheduled?'在场':'下一只'}流程 Boss · ${target.name}属性，推荐${target.element}`:'按目标属性选择装备';
 const clock=state.shopUnlimited?'战斗暂停':`${state.shopIdleLeft?.[playerId]??30} 秒内未交易将自动退出，冷却 20 秒`;
 const close=gamepadConnected?'手柄 B 返回':`${tradeKey()} / Esc 返回`;
 hudText('shop-status',shopBusy?'正在交易…':!state.shopReady?'等队友回到营地':`${objective}　·　补齐只买空位，重铸保留等级　·　${clock}　·　${close}`);
}
function renderShop(){
 const previousFocus=captureModalFocus($('shop-modal'));
 try {
 const p=me(),campMode=state?.status==='playing'&&!!p;
 const shopCard=$('shop-modal').querySelector('.shop-card');
 shopCard?.classList.toggle('camp-shop-mode',campMode);
 const shopSvg='<svg class="shop-title-svg" viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" style="vertical-align:-4px;margin-right:6px;color:var(--gold)"><path d="M3 9l2-4h14l2 4"/><path d="M4 9v10a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1V9"/><path d="M9 20v-6h6v6"/><path d="M3 9a3 3 0 0 0 6 0 3 3 0 0 0 6 0 3 3 0 0 0 6 0"/></svg>';
 const forgeSvg='<svg class="shop-title-svg" viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" style="vertical-align:-4px;margin-left:6px;color:var(--gold)"><path d="M14.5 4.5l5 5-9.5 9.5H5v-5l9.5-9.5Z"/><path d="M12 7l5 5"/><path d="M3 20h18"/></svg>';
 $('shop-title').innerHTML=campMode?`${shopSvg}中央营地 · 商店与锻造${forgeSvg}`:'永久商店 · 长期成长';
 $('shop-intro').textContent=campMode?'两人都回中央营地才能交易。交易期间战斗、计时和冷却暂停；都关商店后继续。':'本局赚到没花的金币会存起来。永久装备按局内原价10倍解锁，之后每局从Lv.1出发。';
 $('shop-coins').textContent=campMode?`◈ ${formatGold(p.gold)} 本局金币`:`◈ ${formatGold(profile.coins)} 存档金币 · ✧ ${profile.runes||0} 铭文`;
 $('shop-career').textContent=campMode?'':`永久装备 ${Object.keys(profile.permanentGear||{}).length}/6 · 恢复训练 ${profile.recoveryTraining||0}/3`;
 if(campMode){
  updateCampStatus();shopSignature=campSignature(p);
  if(shopBusy)return;
 }else $('shop-status').textContent=shopBusy?'正在保存…':'存档金币买装备和恢复训练，铭文用来给角色升星。';
 if(!campMode){
  $('shop-filters').innerHTML=[['stars','角色升星'],['gear','永久装备'],['recovery','恢复训练']].map(([id,label])=>`<button class="${shopFilter===id?'active':''}" data-meta-shop="${id}">${label}</button>`).join('');
  if(shopFilter==='stars'){
   $('equipped-slots').innerHTML='';$('shop-items').innerHTML=(catalog.characters||[]).map(c=>{const stars=profile.stars?.[c.id]||0,cost=catalog.starCosts?.[stars];return `<article class="shop-item"><span class="item-icon">${'★'.repeat(stars)||'☆'}</span><h3>${c.name}</h3><p>${stars}/5 星 · 生命 +${stars*20} · 伤害 +${stars*8}%</p><button class="primary-button" data-star="${c.id}" ${stars>=5||shopBusy||room||!online||(profile.runes||0)<cost?'disabled':''}>${stars>=5?'已达五星':`升至${stars+1}星 · ${cost}铭文`}</button></article>`;}).join('');return;
  }
  if(shopFilter==='gear'){
   $('equipped-slots').innerHTML=`<div class="affinity-summary">选择永久装备的四季属性。已解锁部位可免费切换属性，新属性会在下一局生效。</div><div class="segmented">${REGIONS.map(r=>`<button class="${metaSeason===r.id?'active':''}" data-meta-season="${r.id}">${r.element} · ${r.name}</button>`).join('')}</div>`;
   $('shop-items').innerHTML=(catalog.slots||[]).map(slot=>{const owned=profile.permanentGear?.[slot.id],cost=slot.price*(catalog.permanentRules?.gearMultiplier||10),region=REGIONS.find(r=>r.id===metaSeason),poor=!owned&&(profile.coins||0)<cost;return `<article class="shop-item"><div class="shop-item-head">${gearIconSvg(slot.id,metaSeason,character,owned?1:0,36)}<div class="shop-item-head-meta"><small>${slot.name} · ${owned?`已永久解锁 · 当前${seasons[owned].name}属性`:'尚未解锁'}</small><h3>${gearDisplayName(slot.id,metaSeason,character,region?.element||'')}</h3></div></div><p>${gearBias(slot)}<br>每局 Lv.1：${gearCore(slot)} · 生命 +${slot.hp} · ${slot.passive} +${passiveValue(slot,1)}</p><button class="primary-button" ${owned?'data-permanent-season':'data-permanent-buy'} data-slot="${slot.id}" ${shopBusy||room||!online||poor||owned===metaSeason?'disabled':''}>${owned?(owned===metaSeason?'已拥有 · 正在使用此属性':'已拥有 · 免费切换属性'):poor?`金币不够 · 需要 ${cost}`:`永久解锁 · ${cost}金币`}</button></article>`;}).join('');return;
  }
  const level=profile.recoveryTraining||0,cost=catalog.permanentRules?.recoveryCosts?.[level],perLevel=catalog.permanentRules?.recoveryPerLevel||.35;
  const poor=level<3&&(profile.coins||0)<cost;$('equipped-slots').innerHTML='';$('shop-items').innerHTML=`<article class="shop-item"><span class="item-icon">✚</span><h3>野外恢复训练</h3><p>${level}/3 级 · 当前额外 +${(level*perLevel).toFixed(2)} 点/秒；${level<3?`下一级 +${((level+1)*perLevel).toFixed(2)} 点/秒。`:'已达到最高训练效果。'}</p><button class="primary-button" data-recovery-upgrade ${level>=3||shopBusy||room||!online||poor?'disabled':''}>${level>=3?'训练已满级':poor?`金币不够 · 需要 ${cost}`:`训练至 ${level+1} 级 · ${cost}金币`}</button></article>`;return;
 }
 const region=REGIONS.find(r=>r.id===forgeSeason),aff=p.affinities[forgeSeason];
 const blocked=!online||!state.shopReady||!state.shoppingBy?.includes(playerId)||p.dead;
 const {slots,campRules:rules}=catalog,gear=p.runGear;
 const missing=slots.filter(slot=>!gear[slot.id]),owned=Object.values(gear).filter(Boolean);
 const other=owned.filter(item=>item.season!==forgeSeason);
 const setPrice=missing.reduce((sum,slot)=>sum+slot.price,0),reforgePrice=other.length*rules.forgeCost;
 const priceText=cost=>p.gold<cost?`还差 ${formatGold(cost-p.gold)} 金`:`${formatGold(cost)} 金`;
 $('equipped-slots').innerHTML=`<div class="camp-toolbar">
  <div class="camp-toolbar-left"><span class="camp-toolbar-gold">◈ ${formatGold(p.gold)} 金</span>
   <div class="camp-toolbar-affinity"><span>${region.name}属性 <strong>${aff.count}/${slots.length}</strong></span>
    <span>常规 ×<strong>${multiplier(aff.attack)}</strong></span><span>Boss ×<strong>${multiplier(aff.bossAttack)}</strong></span><span>减伤 <strong>${mitigation(aff.mitigation)}</strong></span>
   </div>
  </div>
  <div class="camp-toolbar-actions">
   <button type="button" class="camp-batch-btn" data-camp-batch="buySeasonSet" ${blocked||!missing.length||p.gold<setPrice?'disabled':''}>${missing.length?`补齐 ${missing.length} 件 · ${priceText(setPrice)}`:'已穿满'}</button>
   <button type="button" class="camp-batch-btn" data-camp-batch="reforgeAllEquipment" ${blocked||!other.length||p.gold<reforgePrice?'disabled':''}>${other.length?`重铸 ${other.length} 件 · ${priceText(reforgePrice)}`:owned.length?'已穿装备均匹配':'暂无可重铸装备'}</button>
   <button type="button" class="camp-heal-btn" data-camp-action="heal" ${blocked||p.gold<rules.healPrice||p.hp>=p.maxHp?'disabled':''}>${p.hp>=p.maxHp?'生命已满':`回满生命 · ${priceText(rules.healPrice)}`}</button>
  </div>
 </div>`;
 $('shop-filters').innerHTML=REGIONS.map(r=>`<button class="${forgeSeason===r.id?'active':''}" aria-pressed="${forgeSeason===r.id}" data-forge-season="${r.id}">${r.name}区 · ${r.element}</button>`).join('');
 $('shop-items').innerHTML=slots.map(slot=>{
  const item=gear[slot.id],offer=catalog.merchantItems.find(i=>i.slot===slot.id&&i.season===forgeSeason);
  const price=item?rules.forgeCost:offer.price,scale=1+((item?.level||1)-1)*.3,season=(item||offer).season;
  const matched=item?.season===forgeSeason,upgrade=item&&item.level<rules.maxGearLevel,upgradeCost=rules.upgradeCosts[item?.level-1];
  const status=item?`Lv.${item.level} ${forgeTierLabel(item.level)} · ${matched?'已匹配':`当前${seasons[season].name}属性`}`:'空部位';
  const action=matched?'已匹配':`${item?'重铸为'+region.element:'购买穿戴'} · ${priceText(price)}`;
  const stats=factor=>`${gearCore(slot,factor)} · 生命 +${Number((slot.hp*factor).toFixed(1))}`;
  return `<article class="shop-item${matched?' worn':''}">
   <div class="shop-item-head">${gearIconSvg(slot.id,season,p.character,item?.level||0,36)}<div class="shop-item-head-meta"><small>${slot.name} · ${status}</small><h3>${gearDisplayName(slot.id,season,p.character)}</h3></div></div>
   <p class="gear-passive">${slot.passive} +${passiveValue(slot,scale)}${slot.id==='weapon'?'（暴击 ×1.6）':''}${upgrade?` → +${passiveValue(slot,scale+.3)}`:''}</p>
   <details class="gear-details"><summary data-gear-info="${slot.id}">${upgrade?'属性与强化对比':'查看属性'}</summary>
    <p>${item?'当前':'穿戴后'} · ${stats(scale)}</p>${upgrade?`<p class="upgrade-preview">下一级 · ${stats(scale+.3)} · 克制 +0.035，Boss 上限 ×2.00</p>`:''}
   </details>
   <div class="shop-item-actions">
    <button class="primary-button" data-camp-action="${item?'forge':'buy'}" data-slot="${slot.id}" data-item="${offer.id}" ${blocked||p.gold<price||matched?'disabled':''}>${action}</button>
    ${item?`<button class="secondary-button" data-camp-action="upgrade" data-slot="${slot.id}" ${blocked||!upgrade||p.gold<upgradeCost?'disabled':''}>${upgrade?`强化 Lv.${item.level+1} · ${priceText(upgradeCost)}`:'已满级'}</button>`:''}
   </div></article>`;
 }).join('');
 } finally {restoreModalFocus($('shop-modal'),previousFocus);}
}
function renderProfile(){
  $('coin-total').textContent=Number(formatGold(profile.coins)).toLocaleString();const gearCount=Object.keys(profile.permanentGear||{}).length;$('meta-level').textContent=`永久装备 ${gearCount}/6`;$('permanent-store-count').textContent=`已解锁装备 ${gearCount}/6`;$('upgrade-btn').disabled=!online||!!room;$('upgrade-btn').title='使用存档金币或铭文进行长期成长';
$('career-progress').textContent=`✧ 铭文 ${(profile.runes||0).toLocaleString()} · 当前角色 ${profile.stars?.[character]||0}/5 星 · 恢复训练 ${profile.recoveryTraining||0}/3`;
  renderShop();
  const locked=selectedStage>(profile.unlockedStage||0);$('create-btn').disabled=!online||locked||pendingAction;$('practice-btn').disabled=!online||locked||pendingAction;$('join-btn').disabled=!online||pendingAction;
  $('create-btn').innerHTML=locked?'先通关前一关 <span>⌑</span>':'创建双人房间 <span>↗</span>';
}
function renderLobby(){
  if(!room)return;
  const st=stageDef(room.stage),season=seasons[st.season],host=room.hostId===playerId,local=room.players.find(p=>p.id===playerId);
  if(room.status==='lobby')show('lobby-modal');
  const isStage=(room.preset||selectedPreset)==='stage';
  $('lobby-title').textContent=room.players.some(p=>!p.connected)?'等待队友重连':room.players.length===2?'两人已到齐，准备出发':'等一位朋友加入';$('lobby-code').textContent=room.code;$('lobby-stage').textContent=`${season.name} · ${st.name} / ${catalog.difficulties.find(d=>d.id===room.difficulty)?.name||'普通'} / ${isStage?'舞台演示 · 3分30秒 · 4只Boss':'标准征途 · 最长12分钟 · 1:15起每75秒出一只Boss'}`;
  const entries=room.players.map(p=>`<div class="lobby-player${p.ready?' ready':''}"><span class="character-dot ${p.character==='blade'?'blade-dot':p.character==='gale'?'gale-dot':p.character==='bloom'?'bloom-dot':'shade-dot'}">${characterIcon(p.character)}</span><strong>${safeText(p.name)}${p.id===playerId?' · 你':''}</strong><small>${!p.connected?'正在重连…':p.ready?'✓ 已准备':p.id===room.hostId?'房主 · 尚未准备':'尚未准备'}</small></div>`);
  if(room.players.length<2)entries.push('<div class="lobby-player empty"><span class="character-dot">＋</span><strong>等待好友</strong><small>把房间码分享给朋友</small></div>');$('lobby-players').innerHTML=entries.join('');
  const locked=!online||starting||leaving||pendingReady!==null;
  $('ready-btn').textContent=local?.ready?'取消准备':'我准备好了';$('ready-btn').disabled=locked;
  $('leave-lobby').disabled=!online||starting||leaving;
  $('lobby-modal').querySelector('.fine-print').textContent=isDemoBuild()
    ? '短暂断线会自动回房。演示版关闭标签页后身份失效，请保留本页。'
    : '短暂断线会自动回房。开局后请在 90 秒内使用原身份重新连接。';
  $('start-btn').classList.toggle('hidden',!host);$('start-btn').disabled=locked||(room.players.length===2&&!room.players.every(p=>p.ready&&p.connected));$('start-btn').innerHTML=room.players.length===1?'独自出发 <span>→</span>':'一起出发 <span>→</span>';
  $('lobby-help').textContent=!online?connectionHint():room.players.some(p=>!p.connected)?'等待队友重新连接…':host?room.players.length===2?'两人都准备好后，房主点开始。':'也可以一个人先练练手。开始后不能再加人。':'准备好后，等房主开始。';
}
function choiceWaitMs(){const deadline=state?.choiceDeadlines?.[playerId]||0,serverTime=state?.net?.serverTime||Date.now();return Math.max(0,deadline-(serverTime+Math.max(0,performance.now()-lastSnapshotAt)));}
function refreshChoiceGate(){
 const own=me();if(!own?.choices?.length)return;
 const left=choiceWaitMs(),locked=left>0||choosing;
 if(left>0&&!choiceUnlockTimer)choiceUnlockTimer=setTimeout(()=>{choiceUnlockTimer=0;refreshChoiceGate();},left+12);
 const cards=$('choice-cards').children;
 for(let i=0;i<cards.length;i++){
  const button=cards[i],selected=i===choiceGamepadIndex;
  setDisabled(button,locked);
  if(button.getAttribute('aria-pressed')!==String(selected))button.setAttribute('aria-pressed',String(selected));
  button.classList.toggle('gamepad-focused',selected&&gamepadConnected);
 }
 setDisabled($('reroll-choice'),locked||own.gold<25);
 const route=own.choices.some(c=>c.kind==='characterPath')&&!own.characterPath;
 hudText('choice-subtitle',`等级 ${own.level} · ${choosing?'正在确认…':left>0?'即将可选':route?'路线一经选定，本局固定。也可先选其他卡。':'选一张强化，继续战斗'}`);
 if(!locked&&!$('choice-modal').contains(document.activeElement))cards[choiceGamepadIndex]?.focus({preventScroll:true});
}
function updateChoices(){
 const own=me(),choices=own?.choices||[],signature=choiceSessionSignature(own,state?.choiceDeadlines?.[playerId]??0);
 if(!choices.length){if(!choiceSignature&&$('choice-modal').classList.contains('hidden'))return;clearTimeout(choiceUnlockTimer);choiceUnlockTimer=0;show('choice-modal',false);choosing=false;choiceSignature='';choiceGamepadIndex=0;previousChoiceNavigation={};return;}
 show('choice-modal');if(signature===choiceSignature){refreshChoiceGate();return;}clearTimeout(choiceUnlockTimer);choiceUnlockTimer=0;choosing=false;choiceSignature=signature;
 choiceGamepadIndex=0;previousChoiceNavigation={};
 const routeChoice=choices.some(choice=>choice.kind==='characterPath'||choice.id.startsWith('path:'));
 $('choice-title').textContent=routeChoice&&!own.characterPath?'选择路线或强化':'升级 · 三选一';
 $('reroll-choice').textContent=own.gold<25?`刷新还差 ${formatGold(25-own.gold)} 金`:`刷新 · 25 金（持有 ${formatGold(own.gold)}）`;
 $('choice-cards').innerHTML=choices.map((c,i)=>{
  const source=c.skillId||c.skill||c.id.split(/[:_\-]/)[1]||c.id,icon=c.icon||skillIcons[source]||'✧',isPath=c.kind==='characterPath'||c.id.startsWith('path:');
  const tag=isPath?(c.pathLevel>1?'路线强化':'本局路线'):({learn:'新技能',branch:'技能分支',level:'技能升级',pet:'召唤伙伴',perk:'属性强化'})[c.kind]||'强化';
  return `<button class="choice-card${isPath?' path-choice':''}" data-choice="${safeText(c.id)}"><span class="choice-number">0${i+1}</span>${iconMarkup(c,icon)}<span class="choice-tag">${tag}</span><h3>${safeText(c.name)}</h3><p>${safeText(c.description)}</p><span class="choice-pick"><span>${isPath&&c.pathLevel===1?'选定路线':'选择'}</span><kbd>${i+1}</kbd></span></button>`;
 }).join('');
 refreshChoiceGate();
}
function chooseCard(id){
 if(choosing||!id||choiceWaitMs()>0)return;
 if(send({type:'choose',choiceId:id})){choosing=true;refreshChoiceGate();}
}
function hudText(id,value){const node=$(id);if(node.textContent!==value)node.textContent=value;}
function hudWidth(id,value){const node=$(id);if(node.style.width!==value)node.style.width=value;}
function hudData(node,key,value){if(node.dataset[key]!==value)node.dataset[key]=value;}
function setDisabled(button,value){if(button.disabled!==!!value)button.disabled=!!value;}
function tradeKey(){return gamepadConnected?'View/Select':keyLabel(bindings.campTrade);}
let seasonHint=createSeasonHint(),weaponKey='';
function updateWeaponHud(own,region){
  const hud=$('weapon-hud'),weapon=own?.runGear?.weapon;
  const season=SEASON_PALETTES[weapon?.season]?weapon.season:'none';
  const match=season==='none'?'none':own.inCamp?'camp':season===region.id?'match':'mismatch';
  const key=`${own?.character}:${season}:${weapon?.level}:${match}:${region.id}`;
  if(weaponKey===key)return;
  weaponKey=key;
  hud.hidden=season==='none';
  hudData(hud,'season',season);hudData(hud,'match',match);
  if(hud.hidden){setHTML('weapon-hud','');return;}
  const label=match==='camp'?'营地整备':match==='match'?'本区匹配':`${region.name}区不匹配`;
  setHTML('weapon-hud',gearIconSvg('weapon',season,own.character,weapon.level,22)+
    `<span class="weapon-hud-text"><strong>${gearDisplayName('weapon',season,own.character)}</strong><small>${forgeTierLabel(weapon.level)}</small></span><b class="weapon-match">${label}</b>`);
}
function updateAffinity(own,region,quiet,sharedBoss){
  const panel=$('affinity-hud'),camp=own?.inCamp,aff=own?.affinities?.[region.id];
  const equipped=Object.values(own?.runGear||{}).filter(Boolean).length,slots=catalog.slots.length;
  const count=camp?equipped:aff?.count;
  const match=camp?'camp':!equipped?'none':count===equipped?'match':count?'partial':'mismatch';
  hudData(panel,'season',camp?'camp':region.id);hudData(panel,'match',match);
  hudText('affinity-title',camp?'中央营地 · 整备':sharedBoss?`本区装备匹配 ${count??'—'}/${slots}`:`${region.name}区 · ${region.element} ${count??'—'}/${slots}`);
  $('affinity-mult').classList.toggle('hidden',sharedBoss);
  hudText('affinity-mult',camp?`已穿戴 ${count}/${slots}`:`Boss ×${multiplier(aff?.bossAttack)}`);
  setHTML('affinity-pips',Array.from({length:slots},(_,i)=>`<i${i<count?' class="lit"':''}></i>`).join(''));
  hudText('affinity-sub',camp?'离开内圈后恢复计时':`常规 ×${multiplier(aff?.attack)} · 减伤 ${mitigation(aff?.mitigation)}`);
  const hint=seasonHint(state,own,region,quiet);
  hudText('affinity-tip',hint?`装备错季 · 回营按 ${tradeKey()} 重铸为${region.element}`:'');
  updateWeaponHud(own,region);
}
const guardianGoal='可选挑战 · 击败可获大量金币';
function objectiveFor(own,progress,activeBoss){
  const {scheduled,region,alive,blocked,wait,kills,total}=progress;
  if(!own)return '';
  if(own.dead)return state.players.some(p=>p.isBot&&!p.dead)&&state.preset==='standard'?'已倒地 · 等待搭档救援':'已倒地 · 等待队友攻击救援';
  if(canHoldStage()&&lecturePause&&state.pauseReason==='manual'){
    const local=regionAt(own.x,own.y);
    if(state.comboBeams?.length){
      const beam=state.comboBeams.find(b=>b.title==='花影回廊')||state.comboBeams.at(-1);
      return `讲解暂停 · ${beam.title||'双人配合'}`;
    }
    return own.affinities?.[local.id]?.count===catalog.slots.length?`讲解暂停 · ${local.element}六件套已匹配`:`讲解暂停 · F3 换上${local.element}套`;
  }
  if(canHoldStage()&&state.tpSeq>0&&!scheduled&&!alive.length&&!own.inCamp){
    const local=regionAt(own.x,own.y);
    return own.affinities?.[local.id]?.count===catalog.slots.length?'F4 展示本区首领 · F5 协作':`本区演示 · F3 换上${local.element}套`;
  }
  if(state.players.some(p=>p.dead&&!p.isBot))return '锁定倒地队友，持续攻击救援';
  if(kills>=total)return '流程 Boss 已全部击败';
  const setReady=region&&own.affinities?.[region.id]?.count===catalog.slots.length;
  if(own.inCamp){
    if(!state.shopReady)return '等队友一起回营交易，或走出内圈';
    if(!Object.keys(own.runGear).length&&region&&!(state.shopCooldowns?.[playerId]>0))return `按 ${tradeKey()} 选${region.element}装备，走出内圈开战`;
    if(setReady)return `${region.element}套装已穿齐 · 走出内圈开战`;
    return `走出内圈继续${region?' · 准备'+region.element+'装备':''}`;
  }
  if(state.pauseReason==='camp')return '队友在营地内圈 · 全员离开后继续';
  if(blocked)return scheduled?`先击败${scheduled.bossName}，腾出名额`:'先击败一只 Boss，腾出名额';
  if(scheduled)return `击败${scheduled.bossName} · 用${region.element}克制`;
  if(alive[0]?.isShowcaseBoss)return '迎战演示 Boss · 试用协作技';
  if(wait===null)return `击败剩余 ${total-kills} 只流程 Boss`;
  if(wait<=10)return `准备迎战${region.name}属性 Boss · 用${region.element}克制`;
  if(state.preset==='standard'&&activeBoss?.name?.endsWith('守卫')&&!activeBoss.fieldBoss)return guardianGoal;
  if(activeBoss)return activeBoss.fieldBoss?'可选 · 击败野外首领赚金币':'可选 · 击败古碑守卫赚金币';
  if(setReady)return `清怪升级 · 迎战${region.name}属性 Boss`;
  if(!Object.keys(own.runGear).length&&!isDemoBuild()&&state.preset==='standard')return `清怪升级 · 可回营按 ${tradeKey()} 买装备`;
  return `清怪升级 · 准备${region.element}装备`;
}
function updateHud(){
  if(!state)return;
  hudText('team-cue',state.teamCue||'');$('team-cue').classList.toggle('hidden',!state.teamCue);
  const own=me(),region=own&&!own.inCamp?regionAt(own.x,own.y):REGIONS[0];
  (playerHud||=createPlayerHud($('player-hud')))(state.players,playerId);$('game-screen').classList.toggle('low-hp',!!own&&hpState(own)==='critical');
  $('game-screen').classList.toggle('aid',state.players.some(p=>p.dead));
  const progress=bossProgress(state,own,REGIONS);
  const {total,first,spawned,kills,wait,cap,alive,next,blocked,remaining}=progress;
  bossSlotsFull=alive.length>=cap;
  const {duration,bossInterval}=state.rules;
  const clockEl=(clockHud||=document.querySelector('.clock-hud'));
  hudData(clockEl,'season',own?.inCamp?'camp':region.id);
  hudText('stage-hud',own?.inCamp?'四季交汇 · 中央营地':`${region.corner}${region.name}区 · ${region.element}克制`);
  setHTML('run-clock',`${formatTime(state.time)} <span>/ ${formatTime(duration)}${state.paused?' · 暂停':''}</span>`);
  hudWidth('timeline-fill',`${Math.min(100,state.time/duration*100).toFixed(2)}%`);
  const timelineKey=`${duration}:${total}:${first}:${bossInterval}`;
  const timeline=$('run-timeline');
  if(timelineKey!==lastTimelineKey){
    lastTimelineKey=timelineKey;
    timeline.querySelectorAll('.boss-mark').forEach(n=>n.remove());
    for(let i=0;i<total;i++){
      const at=first+i*bossInterval;
      if(at>duration)break;
      const mark=document.createElement('span');mark.className='boss-mark';
      mark.style.left=`${(at/duration*100).toFixed(2)}%`;timeline.append(mark);
    }
  }
  for(const entry of state.bossLog){
    const mark=timeline.children[entry.wave];
    if(mark)hudData(mark,'status',entry.defeated?'defeated':'alive');
  }
  const timing=blocked?'在场已满 · 等待空位':wait===null?`剩余 ${formatTime(remaining)}`:
    wait===0?'等待登场':`${formatTime(Math.ceil(wait))} 后登场（${next.name}）`;
  hudText('next-boss-label',`流程 Boss ${kills}/${total} · ${timing}`);
  const activeBoss=nearbyBoss();
  const standard=state.preset==='standard';
  $('game-screen').classList.toggle('standard-hud',standard);
  const goal=objectiveFor(own,progress,activeBoss),notice=$('game-notice');
  // 仅在目标和血条均指向本次探索时合并。异地、预警、救援和后续公告保留原显示。
  const actor=goal===guardianGoal&&mainSlot.kind==='boss'&&state.players.find(p=>
    notice.textContent===`${p.name} 触发了${activeBoss.name.slice(0,-2)} · 击败守卫掉大量金币`);
  hudText('run-objective',actor?`${actor.name}触发 · ${goal}`:goal);
  notice.classList.toggle('hidden',!!actor);
  clockEl.classList.toggle('boss-soon',!state.paused&&(remaining<=30||wait!==null&&wait<=10&&!blocked));
  hudText('kill-count',state.kills.toLocaleString());hudText('run-coins',formatGold(own?.gold));
  const cooldown=state.shopCooldowns?.[playerId]||0,key=safeText(tradeKey());
  const shortKey=gamepadConnected?'View':key;
  const campLabel=cooldown?`商店冷却 ${cooldown}s`:own?.inCamp?(state.shopReady?`${shortKey} 商店与锻造`:'等待队友回营'):`回营按 ${shortKey} 锻造`;
  setHTML('camp-btn',`<i class="ui-icon ui-camp" aria-hidden="true"></i> ${campLabel}`);
  setDisabled($('camp-btn'),!state.shopReady||own?.dead||cooldown>0);
  fightingBoss=!!activeBoss;
  const quiet=!!own&&online&&!document.hidden&&!anyGameplayBlockingModalOpen()&&!isDemoBuild()&&!activeBoss&&!state.teamCue&&hpState(own)==='healthy'&&
    (wait===null||wait>10)&&!state.enemies.some(e=>e.hp>0&&Math.hypot(e.x-own.x,e.y-own.y)<180);
  updateAffinity(own,region,quiet,standard&&!own?.inCamp&&activeBoss?.season===region.id);
  if(own?.inCamp){
    lastBannerSeason='';
    pendingSeason='';
    seasonTime('',performance.now()/1000,false);
  }else if(own){
    if(lastBannerSeason&&region.id!==lastBannerSeason){
      $('season-banner').dataset.season=region.id;
      pendingSeason=region.id;
      setHTML('season-banner',`${seasons[region.id].symbol} ${region.name} · ${safeText(seasons[region.id].names[0])} <small>推荐${region.element}装备</small>`);
    }
    lastBannerSeason=region.id;
  }
  const showCampPill=state.status==='playing'&&own?.inCamp&&!own.dead&&!own.choices?.length&&$('shop-modal').classList.contains('hidden')&&state.shopReady&&!cooldown;
  $('camp-prompt-pill').classList.toggle('hidden',!showCampPill);
  if(showCampPill)setHTML('camp-prompt-pill',`<kbd>${key}</kbd> 打开商店与锻造`);
  setHTML('boss-ledger',`<b>流程 ${kills}/${total} · 在场 ${alive.length}/${cap}</b>`+
    state.bossLog.map(b=>`<span class="${b.defeated?'defeated':''}">${b.defeated?'✓':'◆'} ${b.wave}. ${seasons[b.season].name} · ${safeText(b.name)}</span>`).join('')+
    (next?`<span>第 ${spawned+1} 只 · 预计 ${formatTime(first+spawned*bossInterval)}</span>`:'')+
    `<small>野外首领与守卫不计通关。${state.preset==='standard'?'满员时可暂退让位。':''}</small>`);
  if(!$('shop-modal').classList.contains('hidden')){
    const sig=campSignature(own);
    if(sig!==shopSignature)renderShop();
    else updateCampStatus();
  }
  show('boss-hud',!!activeBoss);
  if(activeBoss){
    const entry=state.bossLog.find(b=>b.id===activeBoss.id),element=REGIONS.find(r=>r.id===activeBoss.season)?.element;
    const type=entry?`流程 ${entry.wave}`:activeBoss.isShowcaseBoss?'演示':activeBoss.fieldBoss?'野外':'守卫';
    const title=standard&&type==='守卫'&&activeBoss.name.endsWith('守卫')?activeBoss.name:`${type} · ${activeBoss.name.replace(/^野外首领 · /,'')}`;
    hudText('boss-name',`${title} · ${element} ×${multiplier(own.affinities?.[activeBoss.season]?.bossAttack)}`);
    const width=`${clamp(activeBoss.hp/activeBoss.maxHp*100,0,100)}%`;
    hudWidth('boss-health-fill',width);hudWidth('boss-health-ghost',width);
    hudText('boss-health-label',healthLabel(activeBoss));
  }
  if(own){
    const ownPets=(state.pets||[]).filter(p=>p.ownerId===own.id),spirits=ownPets.filter(p=>p.kind==='spirit'),downSpirits=spirits.filter(p=>p.reviveLeft>0);
    if(ownPets.length||own.dead)clearSummonHint();
    const canRevive=own.character==='gale'&&!own.dead&&downSpirits.length&&abilityCooldown(own,'secondary')<=.05;
    const reviveHint=canRevive?' · '+safeText(abilityInputLabel('secondary',gamepadConnected,keyLabel(bindings[abilityBindings.secondary])))+' 立即复活':'';
    let petHtml=ownPets.filter(p=>p.kind!=='spirit').map(p=>`<span class="pet-chip ${p.reviveLeft?'pet-down':''}">${p.kind==='dragon'?'<i class="pet-icon dragon-icon" aria-hidden="true"></i> 小火龙':p.kind==='dog'?'<i class="pet-icon dog-icon" aria-hidden="true"></i> 大狗':'<i class="pet-icon spirit-icon" aria-hidden="true"></i> 风灵'} ${p.kind==='dog'?p.index+1:`Lv.${p.level}`} · ${p.reviveLeft?`复活 ${p.reviveLeft}s`:healthLabel(p,'/')}${p.boosted?' ↑':''}</span>`).join('');
    if(spirits.length)petHtml+=`<span class="pet-chip ${downSpirits.length===spirits.length?'pet-down':''}"><i class="pet-icon spirit-icon" aria-hidden="true"></i> 风灵 ×${spirits.length} · 存活 ${spirits.length-downSpirits.length}${downSpirits.length?` · 复活中 ${downSpirits.length}（最快${Math.min(...downSpirits.map(p=>p.reviveLeft))}s）${reviveHint}`:''}${spirits.some(p=>p.boosted)?' ↑':''}</span>`;
    setHTML('pet-hud',petHtml);
    setHTML('skill-bar',[...own.skills.map(s=>`<button class="skill-slot${s.branch?' branched':''}" data-skill="${safeText(s.id)}" aria-label="查看${safeText(catalog.skills.find(k=>k.id===s.id)?.name||s.id)}" title="${safeText(catalog.skills.find(k=>k.id===s.id)?.name||s.id)} Lv.${s.level}${s.branch?' · 已分支':''}">${skillIcons[s.id]||'✦'}<small>${s.level}</small></button>`),...Array(Math.max(0,6-own.skills.length)).fill('<div class="skill-slot empty">·</div>')].join(''));
    const abilities=characterAbilities(own.character),blocked=state.paused||own.dead||!online;
    (abilityBar||=createAbilityBar($('ability-bar')))([...abilities.map(ability=>({key:ability.slot,character:own.character,name:ability.name,icon:ability.icon||'✦',title:petRequirement(own,ability.slot)||ability.description,prerequisite:petRequirement(own,ability.slot),cd:abilityCooldown(own,ability.slot),blocked,label:abilityInputLabel(ability.slot,gamepadConnected,keyLabel(bindings[abilityBindings[ability.slot]]))})),{key:'dash',character:own.character,dash:true,name:'闪避',icon:'➶',cd:own.dashCd||0,blocked,label:gamepadConnected?'RB':keyLabel(bindings.dash)}]);
    for(const ability of abilities){
      const button=$(abilityTouchIds[ability.slot]),cd=abilityCooldown(own,ability.slot);
      const needPet=petRequirement(own,ability.slot),hint=needPet?'先召唤':cd>.05?`${Math.ceil(cd)} 秒`:'就绪';
      setHTML(abilityTouchIds[ability.slot],`<b>${safeText(ability.name)}</b><small>${hint}</small>`);
      setDisabled(button,blocked||cd>.05||!!needPet);
      const label=`${ability.name}，${needPet?'先召唤风灵':hint}`;
      if(button.getAttribute('aria-label')!==label)button.setAttribute('aria-label',label);
    }
    setDisabled($('touch-dash'),blocked||own.dashCd>.05);
    const path=pathDefinition(own);hudText('path-status',path?`${path.icon||'✧'} ${path.name} · 已强化 ${own.pathLevel}/3 ↗`:'✧ 升级时选一条角色路线 ↗');
    hudText('xp-label',own.dead?'已倒地 · 等待队友救援':`等级 ${own.level} · ${Math.floor(own.xp)} / ${own.nextXp} 经验${own.shield>0?` · 护盾 ${Math.ceil(own.shield)}`:''}`);hudWidth('xp-fill',`${clamp(own.xp/own.nextXp*100,0,100)}%`);
  }
  renderPauseBanner();
}
function renderPauseBanner(){
  const own=me(), link=connectionHint();
  let pauseText=link;
  if(!link && state?.pauseReason==='shop'&&!state.shoppingBy?.includes(playerId))pauseText='队友正在交易，关店后继续';
  else if(!link && state?.pauseReason==='manual')pauseText=lecturePause?'':(state.pausedBy||[]).some(p=>p.id===playerId)?'暂停中 · 点菜单继续':`队友暂停了游戏。${(state.pausedBy||[]).map(p=>p.name).join('、')}`;
  else if(!link && state?.pauseReason==='choices'&&!own?.choices?.length)pauseText='队友正在选升级卡，稍等。';
  show('pause-banner',!!pauseText&&(!own?.choices?.length||!!link));
  hudText('pause-banner',pauseText);
}
function showResult(result){
  clearSummonHint();
  hudText('affinity-tip','');
  lastResult=result;resetRequests();clearControls();resetMainSlot();
  show('pause-banner',false);hudText('pause-banner','');
  show('skill-guide-modal',false);show('bestiary-modal',false);show('controls-modal',false);listeningFor=null;
  renderResultActions();show('shop-modal',false);show('choice-modal',false);show('game-menu-modal',false);show('result-modal');
  const bossTotal=state?.rules?.bossCount||8,duration=state?.rules?.duration||720;
  const bossKills=result.bossKills||0,timeText=formatTime(result.time),killText=(result.kills||0).toLocaleString();
  const sandbox=!!result.sandboxRun,stageComplete=!!result.stageComplete,victory=!!result.victory;
  // runCoins = gold earned inside this run, bankedCoins = what actually reached the save.
  const runCoins=result.runCoins??result.coins??0,bankedCoins=result.bankedCoins??0;
  const abandoned=result.settlement==='abandoned',timeout=result.time>=duration;
  const recap=stageComplete&&result.showcase;
  const stops=recap?recap.stops.map(id=>REGIONS.find(r=>r.id===id)?.name).filter(Boolean):[];
  $('result-modal').classList.toggle('showcase-end',stageComplete);
  $('result-title').textContent=stageComplete?'四季同行 · 演示完成':victory?'四季贯通':abandoned?'已结束本局':timeout?'时间已到':'队伍倒下了';
  $('result-emblem').textContent=stageComplete?'❋':victory?'✧':'☾';
  let advice='';
  if(stageComplete)advice=stops.length?'巡游落点　'+stops.join('　→　'):'本次舞台展示已结束。';
  else if(victory)advice=`已击败全部 ${bossTotal} 只流程 Boss。`;
  else if(abandoned)advice='下次可从营地重新出发。';
  else if(timeout)advice=`还差 ${bossTotal-bossKills} 只流程 Boss。优先追击标有「流程」的目标，在场已满时先清掉一只。`;
  else{
    const own=me(),target=state&&bossProgress(state,own,REGIONS).region;
    if(own&&!Object.keys(own.runGear).length)advice=`下局先在中央营地按 ${tradeKey()} 买装备，再走出内圈。`;
    else if(target&&own?.affinities?.[target.id]?.bossAttack<1)advice=`对${target.name}属性 Boss 伤害 ×${multiplier(own.affinities[target.id].bossAttack)}。下局可回营重铸为${target.element}，保留强化等级。`;
    else advice=`下局看到红圈，按 ${gamepadConnected?'RB':keyLabel(bindings.dash)} 闪避。生命偏低时回营买药。`;
  }
  $('result-description').textContent=advice;
  $('result-time').textContent=timeText;
  $('result-kills-label').textContent=recap?'展示首领种类':'击败敌人';
  $('result-progress-label').textContent=recap?'协作演示次数':'流程 Boss';
  $('result-kills').textContent=recap?String(recap.bosses.length):killText;
  $('result-coins').textContent=recap?String(recap.combos):`${bossKills} / ${bossTotal}`;
  $('result-experience').innerHTML=`本局金币 <b>${runCoins}</b> · 入账金币 <b>${bankedCoins}</b> · 结算铭文 +${result.runes||0}`;
  $('result-sandbox-badge').textContent=sandbox?'舞台/调试局 · 不改动正式存档':result.sessionOnly?'临时试玩 · 退出演示版后重置':'';
  show('result-sandbox-badge',sandbox||result.sessionOnly);
  $('result-unlock').textContent=recap?`实际击败敌人 ${killText} · 主线首领 ${bossKills} / ${bossTotal}`:sandbox||result.sessionOnly?'':abandoned?'中途退出，未花完的收益按 50% 入账。起始金币不入账。':'未花完的收益已入账，起始金币不入账。';
  tone(stageComplete?720:victory?660:220,.5,'sine',.07);
}
async function copyText(text,message){try{await navigator.clipboard.writeText(text);toast(message);}catch{const area=document.createElement('textarea');area.value=text;area.style.cssText='position:fixed;opacity:0';document.body.append(area);area.select();const ok=document.execCommand('copy');area.remove();toast(ok?message:'未能复制，请手动选取页面上的内容。',!ok);}}
function createJourney(solo){if(pendingAction||selectedStage>(profile.unlockedStage||0))return;pendingAction=true;pendingSolo=solo;if(!send({type:'create',stage:selectedStage,difficulty,character,preset:selectedPreset,aiCompanion,companionCharacter})){pendingAction=false;pendingSolo=false;}renderProfile();}

 $('stage-list').addEventListener('click',event=>{const button=event.target.closest('[data-stage]');if(!button)return;selectedStage=Number(button.dataset.stage);renderStages();if(selectedStage>(profile.unlockedStage||0))toast('先通关前一关才能解锁这一关。');});
$('difficulty-options').addEventListener('click',event=>{const button=event.target.closest('[data-difficulty]');if(button){difficulty=button.dataset.difficulty;renderDifficulties();}});
document.querySelectorAll('[data-character]').forEach(button=>{button.addEventListener('click',()=>{character=button.dataset.character;storage.set('seasons-character',character);if(companionCharacter===character)companionCharacter=defaultCompanionFor(character);renderCharacters();renderProfile();renderPresetAndCompanion();});if(button.matches('.portrait-wrap'))button.addEventListener('keydown',event=>{if(event.key==='Enter'||event.key===' '){event.preventDefault();button.click();}});});
$('create-btn').onclick=()=>createJourney(false);$('practice-btn').onclick=()=>createJourney(true);
/* ==== 出发准备：局内节奏 / AI 同伴 / 单人-联机模式 / 营地商店提示 ==== */
function sendRoomConfig(){if(!room||room.status!=='lobby'||room.hostId!==playerId)return false;return send({type:'roomConfig',preset:selectedPreset,aiCompanion,companionCharacter});}
$('preset-options')?.addEventListener('click',event=>{const button=event.target.closest('[data-preset]');if(!button)return;const next=button.dataset.preset==='stage'?'stage':'standard';if(next===selectedPreset)return;selectedPreset=next;presetInitialized=true;renderPresetAndCompanion();sendRoomConfig();});
$('companion-toggle')?.addEventListener('change',event=>{aiCompanion=!!event.target.checked;if(aiCompanion&&companionCharacter===character)companionCharacter=defaultCompanionFor(character);renderPresetAndCompanion();sendRoomConfig();});
$('companion-pills')?.addEventListener('click',event=>{const button=event.target.closest('[data-companion]');if(!button||button.disabled)return;const want=button.dataset.companion;companionCharacter=want===character?defaultCompanionFor(character):want;companionManuallyChosen=true;renderPresetAndCompanion();sendRoomConfig();});
document.querySelectorAll('.mode-card').forEach(card=>card.addEventListener('click',()=>setPrepMode(card.dataset.mode)));
$('camp-prompt-pill')?.addEventListener('click',()=>{toggleCampShop();});
setPrepMode(currentPrepMode);
$('join-btn').onclick=()=>{if(pendingAction)return;const code=$('room-code').value.trim().toUpperCase();if(!code)return toast('先输入房间码。');pendingAction=send({type:'join',code,character});renderProfile();};$('room-code').addEventListener('keydown',event=>{if(event.key==='Enter')$('join-btn').click();});
$('upgrade-btn').onclick=()=>{renderShop();show('shop-modal');};
$('camp-btn').onclick=()=>{toggleCampShop();};
$('shop-modal').addEventListener('click',event=>{
 const batch=event.target.closest('[data-camp-batch]');if(batch){if(batch.disabled||shopBusy)return;const type=batch.dataset.campBatch;const message=type==='buySeasonSet'?{type:'buySeasonSet',season:forgeSeason}:type==='reforgeAllEquipment'?{type:'reforgeAllEquipment',season:forgeSeason}:null;if(message){shopBusy=send(message)?message:false;renderShop();}return;}
 const filter=event.target.closest('[data-forge-season]');if(filter){forgeSeason=filter.dataset.forgeSeason;renderShop();return;}
 const metaFilter=event.target.closest('[data-meta-shop]');if(metaFilter){shopFilter=metaFilter.dataset.metaShop;renderShop();return;}
 const metaTab=event.target.closest('[data-meta-season]');if(metaTab){metaSeason=metaTab.dataset.metaSeason;renderShop();return;}
 const button=event.target.closest('[data-camp-action],[data-star],[data-permanent-buy],[data-permanent-season],[data-recovery-upgrade]');if(!button||button.disabled||shopBusy)return;
 const action=button.dataset.star?{type:'starUpgrade',character:button.dataset.star}:button.hasAttribute('data-permanent-buy')?{type:'permanent',action:'buyGear',slot:button.dataset.slot,season:metaSeason}:button.hasAttribute('data-permanent-season')?{type:'permanent',action:'setSeason',slot:button.dataset.slot,season:metaSeason}:button.hasAttribute('data-recovery-upgrade')?{type:'permanent',action:'recoveryUpgrade'}:{type:'camp',action:button.dataset.campAction,slot:button.dataset.slot,itemId:button.dataset.item,season:forgeSeason};
 shopBusy=send(action)?action:false;renderShop();
});
$('director-toggle')?.addEventListener('click',()=>toggleDirectorPanel());
$('director-panel')?.addEventListener('click',event=>{const button=event.target.closest('[data-director]');if(button)sendDirector(button.dataset.director);});
$('dev-debug-close')?.addEventListener('click',()=>{devDebugOpen=false;syncDirectorUI();});
$('dev-overlay-btn')?.addEventListener('click',()=>{devOverlay=!devOverlay;syncDirectorUI();toast(devOverlay?'已开启碰撞体与性能叠加':'已关闭碰撞体与性能叠加');});
$('dev-debug-bar')?.addEventListener('click',event=>{const button=event.target.closest('[data-director]');if(button)sendDirector(button.dataset.director);});
$('ready-btn').onclick=()=>{
  if(pendingReady!==null||starting||leaving||room?.status!=='lobby')return;
  const ready=!room.players.find(p=>p.id===playerId)?.ready;
  if(send({type:'ready',ready})){pendingReady=ready;renderLobby();}
};
$('start-btn').onclick=()=>{
  if(starting||leaving||pendingReady!==null||room?.status!=='lobby')return;
  starting=send({type:'start',preset:selectedPreset,aiCompanion,companionCharacter});renderLobby();
};
function leaveRoom(){
  if(leaving||starting||continuing)return;
  leaving=send({type:'leave'});
  if(room?.status==='lobby')renderLobby();
  renderResultActions();
}
$('leave-lobby').onclick=leaveRoom;$('result-back').onclick=leaveRoom;
$('copy-code').onclick=()=>room&&copyText(room.code,'房间码已复制，发给你的朋友吧。');
$('copy-invite').onclick=async()=>{
  const code=room?.code;
  if(!code)return;
  let base=location.origin;
  if(/^127\./.test(location.hostname)||['localhost','[::1]','0.0.0.0'].includes(location.hostname)){
    // Only a currently valid address explicitly copied from the launcher may replace loopback.
    base='';
    try{base=await window.seasonsDesktop?.getInvitationLan?.()||'';}catch{}
    if(room?.code!==code)return;
  }
  const entry=base?`打开 ${base}/?room=${encodeURIComponent(code)}`:'请打开房主另发的游戏地址。';
  copyText(`一起玩《四季同行》！\n${entry}\n房间码：${code}\n选好角色进房，准备好就出发。`,
    base?'邀请已复制，发给朋友就行。':'已复制房间码和邀请说明，请另发游戏地址。');
};
$('settings-btn').onclick=()=>{$('player-name').value=pendingRename?.name||profile.name||'';show('settings-modal');};$('help-btn').onclick=()=>show('help-modal');$('game-menu-btn').onclick=openRest;
$('quit-run').onclick=()=>{
  if(ending||!online||room?.status!=='playing')return;
  ending=send({type:'abandon'});renderRest();
};
$('home-settings-menu').addEventListener('click',event=>{if(event.target.closest('button')){$('home-settings-menu').open=false;if(homePadPhase==='settings'){homePadPhase='action';homePadActionIndex=3;}}});
for(const [slot,id] of Object.entries(abilityTouchIds))$(id).onclick=()=>useAbility(slot);$('signal-btn').onclick=()=>signalHere();
$('character-detail').onclick=event=>{if(event.target.closest('[data-open-character-guide]'))openSkillGuide();};
$('path-status').onclick=()=>{openRest();openSkillGuide();};
function clearPointerAim(){pointerTracking=false;mouseScreen=null;mouseWorld=null;}
// Moving over the HUD or a menu stays inside the document and keeps the last valid aim.
document.documentElement.addEventListener('mouseleave',clearPointerAim);
window.addEventListener('resize',()=>{
  if(pointerTracking&&(pointerScreenX>=innerWidth||pointerScreenY>=innerHeight))clearPointerAim();
});
// World aim is recomputed from the last pointer position every frame, so the
// reticle stays glued to the cursor while the camera pans.
function worldFromPointer(){if(!state)return null;const w=screenPointToWorld(pointerScreenX,pointerScreenY);return {x:clamp(w.x,0,state.world.width),y:clamp(w.y,0,state.world.height)};}
function trackPointer(event){pointerScreenX=event.clientX;pointerScreenY=event.clientY;pointerTracking=true;mouseScreen={x:event.clientX,y:event.clientY};if(!state)return;mouseWorld=worldFromPointer();gamepadAimVector=null;}
const screenToWorld=event=>screenPointToWorld(event.clientX,event.clientY);
canvas.addEventListener('contextmenu',event=>{event.preventDefault();const aim=screenPointToWorld(event.clientX,event.clientY);signalHere(aim.x,aim.y);});
canvas.addEventListener('mousemove',event=>trackPointer(event));
canvas.addEventListener('pointermove',event=>{if(event.pointerType!=='mouse')trackPointer(event);});
canvas.addEventListener('wheel',event=>{if(!state||state.status!=='playing')return;event.preventDefault();targetZoom=clamp(targetZoom+(event.deltaY<0?.07:-.07),.82,1.3);},{passive:false});
canvas.addEventListener('click',event=>{if(!state||state.status!=='playing')return;const w=screenToWorld(event);const enemy=[...state.enemies,...state.players.filter(p=>p.dead&&p.id!==playerId)].reverse().find(e=>(e.hp>0||e.dead)&&Math.hypot(e.x-w.x,e.y-w.y)<(e.radius||15)+8);send({type:'target',targetId:enemy?enemy.id:null});});
$('quality-mode').onchange=event=>{qualityMode=event.target.value;storage.set('seasons-quality',qualityMode);performanceMode=qualityMode==='performance';lowFrames=0;highFrames=0;adaptiveQuality.reset();resize();};
$('reduced-motion').checked=reducedMotion;$('screen-shake').checked=screenShake;document.documentElement.dataset.reducedMotion=String(reducedMotion);
$('reduced-motion').onchange=e=>{reducedMotion=e.target.checked;presentationOptions.reducedMotion=reducedMotion;postfx?.setPassthrough(performanceMode||reducedMotion);document.documentElement.dataset.reducedMotion=String(reducedMotion);storage.set('seasons-reduced-motion',reducedMotion?'on':'off');};
$('screen-shake').onchange=e=>{screenShake=e.target.checked;storage.set('seasons-screen-shake',screenShake?'on':'off');};
$('controls-btn').onclick=openControls;$('rest-controls-btn').onclick=openControls;
$('key-bindings').onclick=event=>{const button=event.target.closest('[data-bind]');if(button){listeningFor=button.dataset.bind;renderBindings();}};
$('binding-cancel').onclick=()=>{listeningFor=null;renderBindings();};$('binding-reset').onclick=()=>{configuredBindings={...defaultBindings};storage.set('seasons-bindings',JSON.stringify(configuredBindings));listeningFor=null;clearControls();renderBindings();toast('已恢复默认按键。');};
$('music-toggle').onclick=()=>{musicOn=!musicOn;storage.set('seasons-music',musicOn?'on':'off');unlockAudio();music?.update();renderMusicSettings();};
$('music-volume').oninput=event=>{musicVolume=Number(event.target.value)/100;storage.set('seasons-music-volume',String(Math.round(musicVolume*100)));unlockAudio();music?.update();renderMusicSettings();};
$('bestiary-btn').onclick=openBestiary;$('rest-bestiary-btn').onclick=openBestiary;$('bestiary-filters').onclick=event=>{const b=event.target.closest('[data-bestiary-season]');if(b){bestiarySeason=b.dataset.bestiarySeason;renderBestiary();}};
$('skill-guide-btn').onclick=openSkillGuide;$('rest-guide-btn').onclick=openSkillGuide;
$('result-next').onclick=()=>continueJourney(true);$('result-retry').onclick=()=>continueJourney(false);
$('skill-bar').addEventListener('click',event=>{if(event.target.closest('[data-skill]')){openRest();openSkillGuide();}});
$('ability-bar').addEventListener('click',event=>{const ability=event.target.closest('[data-ability]');if(ability){useAbility(ability.dataset.ability);return;}if(event.target.closest('[data-dash]')){inputDash=true;sendInput(true);}});
let renameSeq=0,pendingRename=null;
$('save-name').onclick=()=>{
  const name=$('player-name').value.trim();if(!name)return toast('先起个名字。');
  const renameId=++renameSeq;
  if(send({type:'rename',name,renameId}))pendingRename={name,renameId};
};
$('export-token').onclick=()=>token?copyText(token,'恢复口令已复制，自己保存好。'):toast('连上服务器后才能保存口令。',true);
$('import-token').onclick=()=>{const value=$('recovery-token').value.trim();if(value.length<16||value.length>256)return toast('口令不完整，重新粘贴。',true);switchIdentity(value);};$('new-profile').onclick=()=>switchIdentity(null);

$('choice-cards').addEventListener('click',event=>{const button=event.target.closest('[data-choice]');if(button)chooseCard(button.dataset.choice);});
$('reroll-choice').onclick=()=>{if(!$('reroll-choice').disabled&&choiceWaitMs()===0){choiceSignature='';send({type:'rerollChoice'});}};
document.querySelectorAll('[data-close]').forEach(button=>button.onclick=()=>closeDialog(button.dataset.close));
document.querySelector('.brand-large').onclick=event=>{event.preventDefault();scrollTo({top:0,behavior:'smooth'});};
document.querySelectorAll('.modal').forEach(modal=>modal.addEventListener('click',event=>{if(event.target===modal&&['settings-modal','help-modal','game-menu-modal','skill-guide-modal','bestiary-modal','controls-modal','shop-modal'].includes(modal.id))closeDialog(modal.id);}));
function unlockAudio(){if(!audioContext){const Audio=window.AudioContext||window.webkitAudioContext;if(Audio)audioContext=new Audio();}if(audioContext&&!combatAudio)combatAudio=new CombatAudio(audioContext,()=>({enabled:soundOn,volume:soundVolume,hidden:document.hidden,paused:!!state?.paused}));if(audioContext&&!music)music=createMusic(audioContext,()=>({season:musicSeason(),enabled:musicOn,volume:musicVolume,hidden:document.hidden,playing:state?.status==='playing',rest:!!state?.paused,camp:!!me()?.inCamp,stage:state?.stage??selectedStage,boss:state?.status==='playing'?nearbyBoss():null}));if(audioContext?.state==='suspended')audioContext.resume().then(()=>music?.update()).catch(()=>{});}
function tone(frequency,duration,type='sine',volume=.04){if(!soundOn||!audioContext||audioContext.state!=='running')return;const osc=audioContext.createOscillator(),gain=audioContext.createGain(),now=audioContext.currentTime;osc.type=type;osc.frequency.setValueAtTime(frequency,now);osc.frequency.exponentialRampToValueAtTime(Math.max(40,frequency*.6),now+duration);gain.gain.setValueAtTime(Math.max(.0001,volume*soundVolume),now);gain.gain.exponentialRampToValueAtTime(.001,now+duration);osc.connect(gain);gain.connect(audioContext.destination);osc.start(now);osc.stop(now+duration);}
$('sound-btn').onclick=()=>{soundOn=!soundOn;storage.set('seasons-sound',soundOn?'on':'off');$('sound-btn').textContent=soundOn?'♫':'♪';$('sound-btn').style.opacity=soundOn?'1':'.4';renderSoundSettings();toast(soundOn?'音效已开启':'音效已关闭');};document.addEventListener('pointerdown',unlockAudio);document.addEventListener('keydown',unlockAudio);
function renderSoundSettings(){$('combat-sound-toggle').textContent=soundOn?'攻击音效：开':'攻击音效：关';$('combat-sound-toggle').setAttribute('aria-pressed',String(soundOn));$('combat-volume').value=Math.round(soundVolume*100);$('combat-volume-label').textContent=Math.round(soundVolume*100)+'%';}
 $('combat-sound-toggle').onclick=()=>{$('sound-btn').click();unlockAudio();};$('combat-volume').oninput=e=>{soundVolume=Number(e.target.value)/100;storage.set('seasons-sound-volume',String(Math.round(soundVolume*100)));renderSoundSettings();};renderSoundSettings();
function isTyping(target){return (target?.isContentEditable||/^(INPUT|TEXTAREA|SELECT)$/.test(target?.tagName||''))&&!target.closest?.('.hidden');}
document.addEventListener('focusin',event=>{if(isTyping(event.target))clearControls();});
const gamepadModalIds=['result-modal','shop-modal','controls-modal','skill-guide-modal','bestiary-modal','settings-modal','help-modal','game-menu-modal','lobby-modal'];
function activeGamepadModal(){return gamepadModalIds.map($).find(modal=>!modal.classList.contains('hidden'))||null;}
function visibleGamepadFocusables(scope=activeGamepadModal()){const root=scope||document;return [...root.querySelectorAll('button:not(:disabled),summary[data-gear-info],a[href],select:not(:disabled),input:not(:disabled),[tabindex="0"]')].filter(el=>el.getClientRects().length&&!el.closest('.hidden'));}
function gamepadFocusTarget(node){document.querySelectorAll('.gamepad-focused').forEach(item=>item.classList.remove('gamepad-focused'));if(!node)return;node.classList.add('gamepad-focused');node.focus();}
function focusModalInitial(modal){
  if(!modal||modal.classList.contains('hidden'))return;
  if(!gamepadConnected&&!['shop-modal','result-modal'].includes(modal.id))return;
  const items=visibleGamepadFocusables(modal);
  const preferred=items.find(el=>el.matches('[data-forge-season].active,#result-retry,#start-btn,#ready-btn'))||items.find(el=>!el.matches('.close-button'))||items[0];
  if(gamepadConnected)gamepadFocusTarget(preferred);else preferred?.focus();
}
function captureModalFocus(modal){const items=visibleGamepadFocusables(modal),index=items.indexOf(document.activeElement),node=index>=0?document.activeElement:null;return{active:index>=0,index:Math.max(0,index),key:node?Object.entries(node.dataset).sort(([a],[b])=>a.localeCompare(b)).map(([key,value])=>`${key}=${value}`).join('&'):''};}
function restoreModalFocus(modal,saved){if(!saved?.active||!modal||modal.classList.contains('hidden'))return;const items=visibleGamepadFocusables(modal);if(!items.length)return;const keyed=saved.key&&items.find(item=>Object.entries(item.dataset).sort(([a],[b])=>a.localeCompare(b)).map(([key,value])=>`${key}=${value}`).join('&')===saved.key);const target=keyed||items[Math.min(saved.index,items.length-1)];if(gamepadConnected)gamepadFocusTarget(target);else target.focus();}
function moveGamepadFocus(direction,scope=activeGamepadModal()){const items=visibleGamepadFocusables(scope);if(!items.length)return;const current=items.indexOf(document.activeElement),index=current<0?0:current,next=Math.max(0,Math.min(index+direction,items.length-1));gamepadFocusTarget(items[next]);}
function gamepadConfirm(scope=activeGamepadModal()){const items=visibleGamepadFocusables(scope);let active=items.includes(document.activeElement)?document.activeElement:items[0];if(!active)return;gamepadFocusTarget(active);if(active.matches('button,a[href],summary'))active.click();}
function gamepadCloseOrSignal(){
  const openModal=['shop-modal','controls-modal','skill-guide-modal','bestiary-modal','settings-modal','help-modal'].find(id=>!$(id).classList.contains('hidden'));
  if(openModal){closeDialog(openModal);clearControls();return;}
  if(!$('game-menu-modal').classList.contains('hidden')){closeRest();return;}
  if(state?.status==='playing')signalHere();
}
let homePadPhase='character',homePadCharacterIndex=0,homePadActionIndex=0,homePadSettingsIndex=0,homePadNavigation={},homePadInitialized=false;
function focusHomePadTarget(node){gamepadFocusTarget(node);}
function handleHomeGamepad(frame){
  const cards=[...document.querySelectorAll('.character-options .character-option')],settingsMenu=$('home-settings-menu'),settingsSummary=settingsMenu.querySelector('summary'),actions=[$('create-btn'),$('practice-btn'),$('upgrade-btn'),settingsSummary];if(!cards.length)return;
  if(!homePadInitialized){homePadInitialized=true;homePadCharacterIndex=Math.max(0,cards.findIndex(card=>card.dataset.character===character));focusHomePadTarget(cards[homePadCharacterIndex]);}
  if(homePadPhase==='settings'){
    const links=[...settingsMenu.querySelectorAll('.home-settings-links button')],input=menuNavigationDirection(frame,homePadNavigation);homePadNavigation=input.previous;homePadSettingsIndex=moveMenuSelection(homePadSettingsIndex,input.direction,links.length);
    if(frame.pressed.has(GAMEPAD_BUTTONS.cancel)){settingsMenu.open=false;homePadPhase='action';homePadActionIndex=3;focusHomePadTarget(settingsSummary);return;}
    focusHomePadTarget(links[homePadSettingsIndex]);if(frame.pressed.has(GAMEPAD_BUTTONS.confirm))links[homePadSettingsIndex]?.click();return;
  }
  if(homePadPhase==='character'){
    const input=menuNavigationDirection(frame,homePadNavigation);homePadNavigation=input.previous;homePadCharacterIndex=moveMenuSelection(homePadCharacterIndex,input.direction,cards.length);focusHomePadTarget(cards[homePadCharacterIndex]);
    if(frame.pressed.has(GAMEPAD_BUTTONS.confirm)){cards[homePadCharacterIndex].click();homePadPhase='action';homePadActionIndex=0;focusHomePadTarget(actions[0]);$('gamepad-menu-hint').textContent='已选角色。再次按 A 创建双人房间；向下可选独自练习；按 B 返回选人。';}
    return;
  }
  const input=menuNavigationDirection(frame,homePadNavigation);homePadNavigation=input.previous;homePadActionIndex=moveMenuSelection(homePadActionIndex,input.direction,actions.length);focusHomePadTarget(actions[homePadActionIndex]);
  if(frame.pressed.has(GAMEPAD_BUTTONS.cancel)){homePadPhase='character';homePadCharacterIndex=Math.max(0,cards.findIndex(card=>card.dataset.character===character));$('gamepad-menu-hint').textContent='手柄：上下选择人物 · A选中后进入出发操作 · B返回人物。';focusHomePadTarget(cards[homePadCharacterIndex]);return;}
  if(frame.pressed.has(GAMEPAD_BUTTONS.confirm)&&!actions[homePadActionIndex].disabled){if(homePadActionIndex===3){settingsMenu.open=true;homePadPhase='settings';homePadSettingsIndex=0;homePadNavigation={};focusHomePadTarget(settingsMenu.querySelector('.home-settings-links button'));return;}actions[homePadActionIndex].click();}
}
function gamepadTarget(){
  const own=me();if(!own||!state||state.paused||own.dead)return;
  const aim=gamepadAimVector||{x:own.facingX||1,y:own.facingY||0},angle=Math.atan2(aim.y,aim.x);
  const candidates=[...state.enemies.filter(e=>e.hp>0),...state.players.filter(p=>p.dead&&p.id!==playerId)];
  let best=null,bestScore=Infinity;
  for(const candidate of candidates){const dx=candidate.x-own.x,dy=candidate.y-own.y,distance=Math.hypot(dx,dy);if(distance>1000)continue;const delta=Math.atan2(Math.sin(Math.atan2(dy,dx)-angle),Math.cos(Math.atan2(dy,dx)-angle));const score=distance+Math.abs(delta)*240;if(Math.abs(delta)>1.2&&distance>150)continue;if(score<bestScore){best=candidate;bestScore=score;}}
  send({type:'target',targetId:best?.id||null});
}
function handleGamepadChoice(frame){
  const cards=$('choice-cards').children;if(!cards.length)return;
  const input=choiceFrameInput(frame,previousChoiceNavigation,choiceGamepadIndex,cards.length,cards[choiceGamepadIndex].disabled);
  previousChoiceNavigation=input.previousNavigation;
  if(input.selection!==choiceGamepadIndex){
    choiceGamepadIndex=input.selection;refreshChoiceGate();
    if(!cards[choiceGamepadIndex].disabled)gamepadFocusTarget(cards[choiceGamepadIndex]);
  }
  if(input.confirm)chooseCard(cards[choiceGamepadIndex].dataset.choice);
}
let previousModalNavigation={},gamepadModalOwner=null;
let choiceGamepadIndex=0,previousChoiceNavigation={};
function pollGamepad(){
  const frame=readGamepadFrame(navigator.getGamepads?.()||[],gamepadButtons);lastGamepadFrame=frame;
  gamepadButtons=frame.buttons;
  if(!inputFocused||document.hidden||(isTyping(document.activeElement)&&!activeGamepadModal()))return;
  const pad=frame.pad;
  if(!pad){gamepadMove={x:0,y:0};if(gamepadConnected||gamepadStatus!=='未连接手柄'){gamepadConnected=false;gamepadAimVector=null;gamepadStatus='未连接手柄';lastGamepadButtonDiagnostic='';renderGamepadStatus();syncMenuGamepadHint();renderControlHint();if(state)updateHud();sendInput(true);}return;}
  const mapping=pad.mapping==='standard'?'标准按键布局':`原始布局 · mapping=${pad.mapping||'空'} · 按钮按序号读取`;
  const status=`已连接：${pad.id||'游戏手柄'} · ${mapping}`;if(status!==gamepadStatus||!gamepadConnected){const firstConnect=!gamepadConnected;gamepadConnected=true;gamepadStatus=status;renderGamepadStatus();syncMenuGamepadHint();renderControlHint();if(state)updateHud();if(firstConnect&&pad.mapping!=='standard')toast('手柄没报标准布局：按键按浏览器序号识别。可在按键设置里看按键8、9和最近输入。',true);}
  if(frame.pressed.size){const index=[...frame.pressed][0],labels=pad.mapping==='standard'?{0:'A',1:'B',2:'X',3:'Y',8:'View/Select',9:'Menu/Start',12:'方向上',13:'方向下',14:'方向左',15:'方向右'}:{};lastGamepadButtonDiagnostic=labels[index]?`${labels[index]}（按钮${index}）`:`按钮${index}（mapping=${pad.mapping||'空'}）`;renderGamepadStatus();}
  else if(Math.max(Math.abs(frame.move.x),Math.abs(frame.move.y))>.35){const direction=Math.abs(frame.move.x)>Math.abs(frame.move.y)?(frame.move.x<0?'左':'右'):(frame.move.y<0?'上':'下'),diagnostic=`左摇杆${direction}（axes 0/1）`;if(lastGamepadButtonDiagnostic!==diagnostic){lastGamepadButtonDiagnostic=diagnostic;renderGamepadStatus();}}
  gamepadMove=frame.move;
  if(Math.hypot(frame.aim.x,frame.aim.y)>.01){gamepadAimVector=frame.aim;}
  const choiceActive=!!me()?.choices?.length&&!$('choice-modal').classList.contains('hidden');
  if(choiceActive){handleGamepadChoice(frame);sendInput();return;}
  const homeOverlay=['settings-modal','help-modal','controls-modal','bestiary-modal','skill-guide-modal','shop-modal'].some(id=>!$(id).classList.contains('hidden'));
  if(!$('menu').classList.contains('hidden')&&!homeOverlay&&!room){handleHomeGamepad(frame);return;}
  const modal=activeGamepadModal();
  if(modal){
    if(gamepadModalOwner!==modal.id){gamepadModalOwner=modal.id;previousModalNavigation={};focusModalInitial(modal);}
    if(modal.id==='game-menu-modal'){
      const card=modal.querySelector('.modal-card');if(Math.abs(frame.move.y)>.12)card.scrollTop+=frame.move.y*18;
      const input=modalNavigationDirection({...frame,move:{x:0,y:0}},previousModalNavigation);previousModalNavigation=input.previous;if(input.direction)moveGamepadFocus(input.direction,modal);
      if(frame.pressed.has(GAMEPAD_BUTTONS.confirm))gamepadConfirm(modal);
      if(frame.pressed.has(GAMEPAD_BUTTONS.cancel))gamepadCloseOrSignal();
      if(frame.pressed.has(GAMEPAD_BUTTONS.pause))closeRest();
      sendInput();return;
    }
    const input=modalNavigationDirection(frame,previousModalNavigation);previousModalNavigation=input.previous;if(input.direction)moveGamepadFocus(input.direction,modal);
    if(frame.pressed.has(GAMEPAD_BUTTONS.confirm))gamepadConfirm(modal);
    if(frame.pressed.has(GAMEPAD_BUTTONS.cancel))gamepadCloseOrSignal();
    sendInput();return;
  }
  gamepadModalOwner=null;previousModalNavigation={};
  if(!sceneReady&&room?.status==='playing')return;
  const gameplayActive=state?.status==='playing'&&online&&!me()?.dead&&!me()?.choices?.length;
  if(gameplayActive){
    if(frame.pressed.has(GAMEPAD_BUTTONS.attack))sendInput(true,{attack:true});
    if(frame.pressed.has(GAMEPAD_BUTTONS.dodge)){inputDash=true;sendInput(true);}
    if(frame.pressed.has(GAMEPAD_BUTTONS.target))gamepadTarget();
    if(frame.pressed.has(GAMEPAD_BUTTONS.abilityPrimary))useAbility('primary');
    if(frame.pressed.has(GAMEPAD_BUTTONS.abilitySecondary))useAbility('secondary');
    if(frame.pressed.has(GAMEPAD_BUTTONS.abilityUtility))useAbility('utility');
    if(frame.pressed.has(GAMEPAD_BUTTONS.campTrade)){const action=selectButtonAction(me(),{shopReady:state.shopReady,cooldown:state.shopCooldowns?.[playerId]||0});if(action==='open-trade'){clearControls();send({type:'campVisit',open:true});}else if(action==='return-to-camp')toast('先回到中央营地圈内，再按 View/Select 打开商店。',true);else if(action==='wait-party')toast('等所有玩家都活着回到中央营地后才能交易。',true);else if(action==='cooldown')toast(`商店冷却中，还剩 ${state.shopCooldowns[playerId]} 秒。`,true);}
  }else if(frame.pressed.has(GAMEPAD_BUTTONS.confirm)){gamepadConfirm();}
  if(frame.pressed.has(GAMEPAD_BUTTONS.pause)&&state?.status==='playing'){if($('game-menu-modal').classList.contains('hidden'))openRest();else closeRest();}
  if(frame.pressed.has(GAMEPAD_BUTTONS.cancel)&&!gameplayActive)gamepadCloseOrSignal();
  sendInput();
}
window.addEventListener('gamepadconnected',()=>pollGamepad());
window.addEventListener('gamepaddisconnected',()=>pollGamepad());
setInterval(pollGamepad,33);
document.addEventListener('keydown',event=>{
  if(!inputFocused||document.hidden||event.isComposing||isTyping(event.target))return;
  if(event.ctrlKey||event.altKey||event.metaKey)return;
  const code=movementCode(event);
  if(event.repeat){
    if(!movementBlocked()&&(movementKeys[code]||Object.values(bindings).includes(code)))event.preventDefault();
    return;
  }
  if(event.code==='KeyP'&&!Object.values(bindings).includes('KeyP')&&canHoldStage()){
    event.preventDefault();toggleLecturePause();return;
  }
  // 演示控件允许在选卡时直接结束展示。
  if(/^F[1-9]$/.test(event.code)){
    const live=inLiveRun();
    if(event.code==='F9'){if(directorAllowed&&live){event.preventDefault();toggleDirectorPanel();}return;}
    if(event.code==='F8'){if(directorAllowed&&devToolsAllowed()&&live){event.preventDefault();toggleDevDebugBar();}return;}
    const action=DIRECTOR_HOTKEYS[event.code];
    if(action&&directorAllowed&&live){event.preventDefault();sendDirector(action);}
    return;
  }
  const dialog=['choice-modal','shop-modal','result-modal'].map($).find(node=>!node.classList.contains('hidden'));
  if(dialog&&code==='Tab'){
    const focusable=visibleGamepadFocusables(dialog),index=focusable.indexOf(document.activeElement);
    event.preventDefault();
    if(focusable.length)focusable[(index+(event.shiftKey?-1:1)+focusable.length)%focusable.length].focus();
    return;
  }
  if(dialog?.id==='choice-modal'){
    const cards=$('choice-cards').children;
    if(['Digit1','Digit2','Digit3'].includes(code)){
      event.preventDefault();chooseCard(cards[Number(code.slice(-1))-1]?.dataset.choice);
    }else if(code.startsWith('Arrow')&&cards.length){
      event.preventDefault();
      const step=['ArrowLeft','ArrowUp'].includes(code)?-1:1;
      const current=Array.prototype.indexOf.call(cards,document.activeElement);
      choiceGamepadIndex=((current<0?choiceGamepadIndex:current)+step+cards.length)%cards.length;
      refreshChoiceGate();cards[choiceGamepadIndex].focus();
    }else if(!dialog.contains(document.activeElement))event.preventDefault();
    return;
  }
  if(dialog?.id==='result-modal')return;
  if(code===bindings.campTrade&&toggleCampShop()){event.preventDefault();return;}
  if(code==='Escape'){
    for(const id of ['shop-modal','controls-modal','skill-guide-modal','bestiary-modal','settings-modal','help-modal'])if(!$(id).classList.contains('hidden')){event.preventDefault();closeDialog(id);clearControls();return;}
  }
  if(['shop-modal','controls-modal','skill-guide-modal','bestiary-modal','settings-modal','help-modal'].some(id=>!$(id).classList.contains('hidden')))return;
  if(code===bindings.pause&&online&&inLiveRun()&&!me()?.choices?.length){
    event.preventDefault();
    if($('game-menu-modal').classList.contains('hidden'))openRest();else closeRest();return;
  }
  // Remember held directions only. Normal keyup / blur still clear them.
  if(!sceneReady&&(movementKeys[code]||['up','down','left','right'].some(k=>bindings[k]===code)))keys.add(code);
  if(movementBlocked())return;
  const bound=Object.values(bindings).includes(code);
  if(code==='Digit0'&&!bound){event.preventDefault();targetZoom=1;return;}
  if(!movementKeys[code]&&!bound)return;
  event.preventDefault();
  const abilitySlot=Object.keys(abilityBindings).find(slot=>code===bindings[abilityBindings[slot]]);
  if(abilitySlot){useAbility(abilitySlot);return;}
  if(code===bindings.signal){signalHere();return;}
  if(code===bindings.dash){const own=me();if(own&&!own.dead&&(own.dashCd||0)>.05){bufferAction('dash');return;}inputDash=true;}
  keys.add(code);sendInput(true);
});
document.addEventListener('keyup',event=>{if(keys.delete(movementCode(event)))sendInput(true);});
window.addEventListener('blur',()=>{inputFocused=false;clearPointerAim();clearControls();});
window.addEventListener('focus',()=>{inputFocused=true;});
let joystickPointer=null,joystickOrigin={x:0,y:0};
const joystick=$('joystick');
joystick.addEventListener('pointerdown',event=>{
  event.preventDefault();
  if(joystickPointer!==null||movementBlocked())return;
  joystick.setPointerCapture(event.pointerId);joystickPointer=event.pointerId;
  const box=joystick.getBoundingClientRect();
  joystickOrigin={x:box.x+box.width/2,y:box.y+box.height/2};
  moveJoystick(event);
});
joystick.addEventListener('pointermove',event=>{if(event.pointerId===joystickPointer)moveJoystick(event);});
function moveJoystick(event){
  const x=event.clientX-joystickOrigin.x,y=event.clientY-joystickOrigin.y,length=Math.hypot(x,y),factor=length>37?37/length:1;
  joystickInput={x:x*factor/37,y:y*factor/37};
  $('joystick-thumb').style.transform=`translate(${x*factor}px,${y*factor}px)`;sendInput();
}
function clearJoystick(){
  const id=joystickPointer;joystickPointer=null;
  if(id!==null&&joystick.hasPointerCapture(id))joystick.releasePointerCapture(id);
  joystickInput={x:0,y:0};$('joystick-thumb').style.transform='';
}
for(const type of ['pointerup','pointercancel','lostpointercapture'])joystick.addEventListener(type,event=>{
  if(event.pointerId!==joystickPointer)return;
  clearJoystick();sendInput(true);
});
$('touch-dash').addEventListener('pointerdown',event=>{
  event.preventDefault();if(event.currentTarget.disabled||movementBlocked())return;
  inputDash=true;sendInput(true);
});
let lastInput='';function sendInput(force=false,extra={}){
  if(!state||state.status!=='playing'||!online)return;let x=0,y=0;
  const blocked=movementBlocked();
  if(!blocked)({x,y}=movementVector());
  const own=me(),aimWorld=gamepadAimVector&&own?{x:own.x+gamepadAimVector.x*600,y:own.y+gamepadAimVector.y*600}:mouseWorld;
  const length=Math.hypot(x,y);if(length>1){x/=length;y/=length;}const dash=!blocked&&inputDash,now=performance.now(),aimX=aimWorld?Math.round(aimWorld.x):null,aimY=aimWorld?Math.round(aimWorld.y):null,signature=`${x.toFixed(2)},${y.toFixed(2)},${dash},${aimX},${aimY}`;
  if(!force&&now-lastInputAt<33)return;
  if(socket.bufferedAmount>8192){if(!congestionSince)congestionSince=now;else if(now-congestionSince>10000)socket.close();return;}congestionSince=0;
  if(force||signature!==lastInput||((x||y)&&now-lastInputAt>=250)){const message={type:'input',x,y,dash,seq:inputSeq+1,...extra};if(aimX!=null&&aimY!=null){message.aimX=aimX;message.aimY=aimY;}if(send(message)){inputSeq=message.seq;motion.recordInput(message,now);lastInput=signature;lastInputAt=now;inputDash=false;}}
}
setInterval(()=>sendInput(),33);setInterval(()=>{if(online)send({type:'ping',sent:Date.now()});},2000);

function loadImage(key,path){return new Promise(resolve=>{const image=new Image();image.onload=()=>{assets[key]=image;resolve(image);};image.onerror=()=>resolve(null);image.src=path;});}
loadImage('terrain-world-base','/assets/terrain-world-base-v2.png').then(image=>{if(!image)return;groundTexture=image;terrainTiles?.clear();terrainTiles=null;terrainCache=null;});
Promise.all(['spring','summer','autumn','winter'].map(season=>loadImage(`terrain-tree-${season}`,`/assets/terrain-tree-${season}-v2.png`)).concat([loadImage('terrain-rock','/assets/terrain-rock-v2.png')])).then(images=>{if(images.some(Boolean)){terrainTiles?.clear();terrainTiles=null;terrainCache=null;}});
fetch('/assets/manifest.json').then(r=>r.json()).then(data=>{assets.manifest=data;}).catch(()=>{});
loadImage('cursor-normal','/assets/cursor-normal.png').then(image=>{if(image)assets.cursorNormalReady=true;});
loadImage('cursor-aim','/assets/cursor-aim.png');
// Optional combat art. Never hold up the party or replace the fallback with a partial sheet.
let summons=null;
{
  const sheet=new Image();
  sheet.decoding='async';sheet.fetchPriority='low';sheet.src='/assets/summons.png';
  sheet.decode().then(()=>{
    if(sheet.naturalWidth===288&&sheet.naturalHeight===192)summons=sheet;
  }).catch(()=>{});
}
function drawSummon(cell,x,y,size){
  ctx.drawImage(summons,(cell%3)*96,cell<3?0:96,96,96,x-size/2,y-size/2,size,size);
}
fetch('/assets/cursor-manifest.json').then(r=>r.json()).then(data=>{assets.cursorManifest=data;}).catch(()=>{});
const decorations=WORLD_DECORATIONS;
const decorationTileSize=512,decorationBuckets=new Map(),decorationOrder=new Map();let terrainDecorationView=null;
for(const [index,d] of decorations.entries()){const key=`${Math.floor(d.x/decorationTileSize)},${Math.floor(d.y/decorationTileSize)}`;let bucket=decorationBuckets.get(key);if(!bucket)decorationBuckets.set(key,bucket=[]);bucket.push(d);decorationOrder.set(d,index);}
function decorationsForTile(bounds,padding=160){const found=[];for(let y=Math.floor((bounds.y-padding)/decorationTileSize);y<=Math.floor((bounds.y+bounds.height+padding)/decorationTileSize);y++)for(let x=Math.floor((bounds.x-padding)/decorationTileSize);x<=Math.floor((bounds.x+bounds.width+padding)/decorationTileSize);x++){const bucket=decorationBuckets.get(`${x},${y}`);if(bucket)found.push(...bucket);}found.sort((a,b)=>decorationOrder.get(a)-decorationOrder.get(b));return found;}
// Postfx state must be declared BEFORE the top-level resize() call below —
// accessing a let binding before its declaration is a ReferenceError (TDZ),
// which killed the whole module init (no buttons, no connection, black canvas).
let postfx=null,fxSurface=null,fxSurfaceCtx=null,postfxFailed=false;
function resize(){viewport={w:innerWidth,h:innerHeight,dpr:Math.min(devicePixelRatio||1,performanceMode?1:2),scale:clamp(innerWidth/1300,.72,1.2)};canvas.width=Math.round(viewport.w*viewport.dpr);canvas.height=Math.round(viewport.h*viewport.dpr);if(fxSurface){fxSurface.width=canvas.width;fxSurface.height=canvas.height;}ctx&&ctx.setTransform(viewport.dpr,0,0,viewport.dpr,0,0);postfx&&canvas.width>2&&postfx.resize(canvas.width,canvas.height);toastSafeBottom=0;syncToastLayer();}
window.addEventListener('resize',resize);resize();
// Postfx init lives below the first resize() call (which runs at module top
// level before ctx is assigned), so set the initial transform once ctx exists.
function initCanvasTransform(){ctx&&ctx.setTransform(viewport.dpr,0,0,viewport.dpr,0,0);}
// WebGL post-processing: bloom + ink-wash grade over the 2D canvas.
// Single WebGL2 context on the SAME canvas (2D and webgl2 contexts cannot coexist
// on one element), so rendering goes: draw everything into an offscreen 2D
// surface, then postfx.process() uploads it and renders graded output to screen.
// (postfx/fxSurface declarations moved above resize() — see note there.)
// Diagnostic flag: append ?nopostfx to the URL to force the plain-2D fallback
// (used to bisect whether a black screen comes from the WebGL compositor or the 2D drawing itself).
try{
  const enabled=!startupParams.has('nopostfx')&&(startupParams.get('postfx')==='force'||hardwarePostFX());
  if(enabled)postfx=createPostFX(canvas);
}catch(e){postfxFailed=true;}
if(postfx){
  postfx.setPassthrough(performanceMode||reducedMotion);
  // WebGL2 owns the visible canvas now; all 2D drawing goes to the offscreen
  // surface, which postfx uploads and composites back each frame.
  fxSurface=document.createElement('canvas');
  fxSurface.width=canvas.width;fxSurface.height=canvas.height;
  fxSurfaceCtx=fxSurface.getContext('2d');
  ctx=fxSurfaceCtx;
}else{
  // No postfx (unsupported / failed): plain 2D on the visible canvas.
  ctx=canvas.getContext('2d');
  // If WebGL2 was grabbed but shader setup failed, the canvas can never give a
  // 2D context again — surface that loudly instead of failing silently into a
  // black screen.
  if(!ctx){console.error('[postfx] canvas lost both WebGL and 2D contexts; rendering impossible. CreatePostFX failed:',postfxFailed);postfxFailed=true;}
}
initCanvasTransform();
function circle(x,y,r,fill,stroke,width=1){ctx.beginPath();ctx.arc(x,y,r,0,TAU);if(fill){ctx.fillStyle=fill;ctx.fill();}if(stroke){ctx.strokeStyle=stroke;ctx.lineWidth=width;ctx.stroke();}}
function ellipse(x,y,rx,ry,fill){ctx.beginPath();ctx.ellipse(x,y,rx,ry,0,0,TAU);ctx.fillStyle=fill;ctx.fill();}
function line(x,y,x2,y2,color,width=1){ctx.strokeStyle=color;ctx.lineWidth=width;ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(x2,y2);ctx.stroke();}
function diamond(x,y,r,color){ctx.fillStyle=color;ctx.beginPath();ctx.moveTo(x,y-r);ctx.lineTo(x+r*.65,y);ctx.lineTo(x,y+r);ctx.lineTo(x-r*.65,y);ctx.closePath();ctx.fill();}
function star(x,y,r,color,points=4,rotation=0){ctx.fillStyle=color;ctx.beginPath();for(let i=0;i<points*2;i++){const angle=i*Math.PI/points+rotation-Math.PI/2,dist=i%2?r*.3:r;const px=x+Math.cos(angle)*dist,py=y+Math.sin(angle)*dist;i?ctx.lineTo(px,py):ctx.moveTo(px,py);}ctx.closePath();ctx.fill();}
function movementInput(){
  return movementBlocked()?{x:0,y:0}:movementVector();
}
function position(entity,dt){const local=entity.id===playerId;return motion.sample(entity,previousFrame,dt,{local,input:local?frameInput:{x:0,y:0},paused:!online||state.paused&&state.pauseReason!=='camp'});}

function inView(x,y,padding=120){const s=effectiveScale();return Math.abs(x-camera.x)<viewport.w/s/2+padding&&Math.abs(y-camera.y)<viewport.h/s/2+padding;}
function spawnParticles(x,y,color,count){if(reducedMotion)return;for(let i=0;i<count&&particles.length<(performanceMode?140:350);i++){const angle=Math.random()*TAU,speed=20+Math.random()*65;particles.push({x,y,vx:Math.cos(angle)*speed,vy:Math.sin(angle)*speed-12,life:.35+Math.random()*.35,max:.7,color,r:1.5+Math.random()*3});}}
function spawnSparks(x,y,dirX,dirY,color,count){if(performanceMode||reducedMotion)return;for(let i=0;i<count&&particles.length<350;i++){const v=sparkVelocity(dirX,dirY),life=.16+Math.random()*.16;particles.push({x,y,vx:v.vx,vy:v.vy,life,max:life,color,r:1.2+Math.random()*1.4,streak:true});}}
function hitDirection(target,players){let best=null,bestD=Infinity;for(const p of players||[]){if(p.dead)continue;const d=(p.x-target.x)**2+(p.y-target.y)**2;if(d<bestD){bestD=d;best=p;}}if(!best||bestD<1)return {x:0,y:0};const l=Math.sqrt(bestD);return {x:(target.x-best.x)/l,y:(target.y-best.y)/l};}
// Every enemy that lost hp since the last snapshot flinches; the sampled server 'hit' effects only carry numbers.
function enemyHitFeedback(previous,next){const before=new Map();for(const e of previous)before.set(e.id,e.hp);const now=performance.now();let sparks=0;for(const e of next.enemies){const hp=before.get(e.id);if(hp===undefined||e.hp>=hp-.5||!inView(e.x,e.y,100))continue;const d=hitDirection(e,next.players);hitReactions.react(e.id,now,d.x,d.y,'light');if(sparks++<8)spawnSparks(e.x,e.y-(e.radius||15)*.3,d.x,d.y,'#fff0c4',HIT_TIERS.light.sparks);}if(hitReactions.size()>48)hitReactions.retain(next.enemies.map(e=>e.id));}
function critFeedback(effect,next){let target=null,bestD=60*60;for(const e of next.enemies){const d=(e.x-effect.x)**2+(e.y-effect.y)**2;if(d<bestD){bestD=d;target=e;}}const tier=HIT_TIERS[hitTier(effect)],at=target||effect,d=hitDirection(at,next.players);if(target)hitReactions.react(target.id,performance.now(),d.x,d.y,'heavy');bursts.add('star',at.x,at.y-(target?.radius||15)*.3,14+(target?.kind==='boss'||target?.kind==='mini'?10:0));bursts.add('star',at.x,at.y-(target?.radius||15)*.3,9);spawnSparks(at.x,at.y-(target?.radius||15)*.3,d.x,d.y,'#ffd166',tier.sparks);if(inView(at.x,at.y,0))cameraShake.kick(tier.shake,d.x,d.y);}
function drawEnemyState(e,pos,t){const r=e.radius||15;if(e.charging){const pulse=.5+.5*Math.sin(t*20);ctx.save();ctx.translate(pos.x,pos.y+r*.44);ctx.scale(1,.42);circle(0,0,r+8+pulse*4,null,'#ffb46a',2.2);ctx.globalAlpha=.25+pulse*.25;circle(0,0,r+3,'#ff9d4d');ctx.restore();if(!performanceMode&&!reducedMotion){ctx.save();ctx.translate(pos.x,pos.y);drawChargeGlow(ctx,r,t,typeof e.chargePhase==='number'?e.chargePhase:null);ctx.restore();if(Math.random()<.25)spawnChargeInk(particles,pos.x,pos.y,1);}}
if(e.fuse){const pulse=.5+.5*Math.sin(t*18);ctx.save();ctx.globalAlpha=.3+pulse*.5;circle(pos.x,pos.y-r*.2,r+5+pulse*5,null,'#ff8a5c',2.4);ctx.restore();}
if(e.casting){ctx.save();ctx.translate(pos.x,pos.y-r*1.9-10);ctx.rotate(t*2.4);ctx.globalAlpha=.85;for(let i=0;i<3;i++){const a=i*TAU/3;diamond(Math.cos(a)*9,Math.sin(a)*9,3,'#e6d6ff');}ctx.restore();}
if(e.frozen){ctx.save();ctx.globalCompositeOperation='lighter';ctx.globalAlpha=.34;ellipse(pos.x,pos.y-r*.25,r*1.05,r*1.1,'#9fdcec');ctx.globalCompositeOperation='source-over';ctx.globalAlpha=.9;for(let i=0;i<4;i++){const a=i*TAU/4+.6;diamond(pos.x+Math.cos(a)*(r+3),pos.y+r*.35+Math.sin(a)*(r+3)*.4,3.2,'#d8f6ff');}ctx.restore();}}
function drawDeathGhosts(t){const now=performance.now();for(let i=deathGhosts.length-1;i>=0;i--){const ghost=deathGhosts[i],k=(now-ghost.at)/260;if(k>=1){deathGhosts.splice(i,1);continue;}const e=ghost.enemy,ease=1-(1-k)**2;ctx.save();ctx.globalAlpha=1-ease;ctx.translate(e.x,e.y);ctx.scale(1+ease*.25,1-ease*.75);ctx.translate(-e.x,-e.y);drawEnemy(e,0,0,true);ctx.restore();}ctx.globalAlpha=1;}
function drawEnemyReactive(e,t,dt){const now=performance.now();let born=enemyBorn.get(e.id);if(born===undefined){born=state.time<1?-1e9:now;enemyBorn.set(e.id,born);if(enemyBorn.size>900){const ids=new Set(state.enemies.map(a=>a.id));for(const id of enemyBorn.keys())if(!ids.has(id))enemyBorn.delete(id);}}
const grow=reducedMotion?1:spawnScale(now-born);if(grow<1){const pos=position(e,dt);ctx.save();ctx.globalAlpha=.35+grow*.65;ctx.translate(pos.x,pos.y);ctx.scale(grow,grow);ctx.translate(-pos.x,-pos.y);drawEnemy(e,t,dt);ctx.restore();ctx.globalAlpha=1;return;}
if(e.kind==='fast'&&!reducedMotion&&!performanceMode&&Math.random()<.3&&(position(e,dt).blend||0)>.3)spawnDust(particles,e.x,e.y,1);
if(!reducedMotion&&(e.charging||e.fuse||e.casting||e.frozen)){const pos=position(e,dt);if(inView(pos.x,pos.y,150))drawEnemyState(e,pos,t);}
  const hit=hitReactions.sample(e.id,now,t,presentationOptions);
  if(!hit){drawEnemy(e,t,dt);return;}
  const pos=position(e,dt),r=e.radius||15;
  ctx.save();ctx.translate(pos.x+hit.dx,pos.y+hit.dy);ctx.scale(1+hit.squash,1-hit.squash);ctx.translate(-pos.x,-pos.y);
  drawEnemy(e,hit.time,dt);
  if(hit.flash>0&&inView(pos.x,pos.y,150)){
    const lift=e.airborne?Math.sin(Math.min(1,e.airTime/1.4)*Math.PI)*130+35:0;
    const centerY=pos.y-lift-r*.25;
    // Keep the impact on the rim. Stacked additive flashes obscured pale enemies.
    ctx.globalCompositeOperation='source-over';
    if(!reducedMotion&&!performanceMode){
      ctx.globalAlpha=Math.min(.88,hit.flash*1.2);ctx.strokeStyle='#fff6dc';ctx.lineWidth=2.2;
      ctx.beginPath();ctx.arc(pos.x,centerY,r*1.06,0,TAU);ctx.stroke();
    }
    ctx.globalAlpha=hit.flash*(e.kind==='boss'||e.fieldBoss ? .12 : .26);
    ellipse(pos.x,centerY,r*1.02,r*1.08,'#fff1d2');
  }
  ctx.restore();
}
function canvasSurface(w,h){const c=document.createElement('canvas');c.width=w;c.height=h;return c;}
function terrainVisible(x,y,padding=160){return !terrainBounds||x>=terrainBounds.x-padding&&x<=terrainBounds.x+terrainBounds.width+padding&&y>=terrainBounds.y-padding&&y<=terrainBounds.y+terrainBounds.height+padding;}
function getGroundTexture(){if(groundTexture)return groundTexture;groundTexture=canvasSurface(300,200);const c=groundTexture.getContext('2d'),pixels=c.createImageData(300,200),colors=REGIONS.map(r=>r.color);
 for(let y=0;y<200;y++)for(let x=0;x<300;x++){const hex=mixColor(x/299*WORLD.width,y/199*WORLD.height,colors),i=(y*300+x)*4;for(let k=0;k<3;k++)pixels.data[i+k]=parseInt(hex.slice(1+k*2,3+k*2),16);pixels.data[i+3]=255;}c.putImageData(pixels,0,0);return groundTexture;}
function drawCachedWorld(playerPositions){
 if(winterTrail){
  const hw=viewport.w/effectiveScale()/2,hh=viewport.h/effectiveScale()/2;
  const view={left:camera.x-hw,top:camera.y-hh,right:camera.x+hw,bottom:camera.y+hh};
  winterTrail.floor(ctx,view);
  winterTrail.scenery(ctx,view,[...playerPositions,...(state.pets||[])],catalog.explorationSites);
  return;
 }
 if(!terrainTiles){terrainCache=canvasSurface(300,200);terrainCache.getContext('2d').drawImage(getGroundTexture(),0,0,300,200);terrainTiles=new TerrainTiles({policy:terrainPolicy,width:WORLD.width,height:WORLD.height,createSurface:canvasSurface,paint:(tileSurface,bounds)=>{
  const saved=ctx;try{ctx=tileSurface.getContext('2d');ctx.translate(-bounds.x,-bounds.y);buildingTerrain=true;terrainBounds=bounds;terrainDecorationView=decorationsForTile(bounds);drawTerrain(0);drawScenery(0);if(terrainVisible(CAMP.x,CAMP.y,250))drawCamp();}finally{ctx=saved;buildingTerrain=false;terrainBounds=null;terrainDecorationView=null;}
 }});}
 ctx.drawImage(getGroundTexture(),0,0,WORLD.width,WORLD.height);
 const s=effectiveScale(),hw=viewport.w/s/2,hh=viewport.h/s/2;terrainTiles.draw(ctx,{left:camera.x-hw,top:camera.y-hh,right:camera.x+hw,bottom:camera.y+hh},2);
}
function drawTerrain(t){const theme=themeAt(CAMP.x,CAMP.y),w=state.world.width,h=state.world.height;
 ctx.imageSmoothingEnabled=true;ctx.drawImage(getGroundTexture(),0,0,w,h);
  for(const d of (terrainDecorationView||decorations)){if(buildingTerrain?!terrainVisible(d.x,d.y,160):!inView(d.x,d.y,100))continue;const {x,y,r,kind}=d;if(Math.hypot(x-CAMP.x,y-CAMP.y)<190)continue;const theme=themeAt(x,y),season=mixedSeason(x,y,(d.rotation/TAU)).id;ctx.save();ctx.translate(x,y);ctx.rotate(d.rotation*.15);
    if(kind<3){ctx.strokeStyle=theme.grass;ctx.lineWidth=.8;ctx.globalAlpha=.32+r*.25;ctx.beginPath();ctx.moveTo(-3,3);ctx.quadraticCurveTo(-5,-2,-8,-4-r*6);ctx.moveTo(0,3);ctx.quadraticCurveTo(3,-2,2,-7-r*7);ctx.moveTo(4,3);ctx.quadraticCurveTo(5,-1,8,-4);ctx.stroke();}
    else if(kind===3){const rx=7+r*6,ry=3+r*2;ellipse(0,2,rx*.95,ry*.7,theme.shadow+'35');const rock=assets['terrain-rock'];if(rock)ctx.drawImage(rock,-rx,-ry*2,rx*2,ry*2);else{ctx.fillStyle=season==='winter'?'#d7e3dc':theme.light;ctx.beginPath();ctx.moveTo(-7,0);ctx.lineTo(-4,-6-r*4);ctx.lineTo(5,-7);ctx.lineTo(10,-1);ctx.lineTo(4,3);ctx.closePath();ctx.fill();line(-2,-5,3,-6,'#fff2');}}
    else if(kind===4&&season==='spring'){for(let k=0;k<5;k++){const angle=k*TAU/5;circle(Math.cos(angle)*2.2,Math.sin(angle)*2.2,2, r>.5?'#e9c0b1':'#e5deb7');}circle(0,0,1.2,'#cdbb6c');}
    else if(kind===4&&season==='autumn'){ctx.rotate(d.rotation+t*.02);ctx.fillStyle=r>.5?'#ce985d':'#b97045';ctx.beginPath();ctx.ellipse(0,0,5+r*3,2,0,0,TAU);ctx.fill();}
    else if(kind===4&&season==='winter'){circle(0,0,1+r*2,'#f1f4ea77');}
    else if(kind===5){ctx.globalAlpha=.15;ellipse(0,0,25+r*22,15+r*10,theme.light);}
    ctx.restore();
  }
  // Stony arena rim, with a visible boundary rather than an invisible wall.
  ctx.strokeStyle=theme.shadow;ctx.lineWidth=20;ctx.strokeRect(0,0,w,h);ctx.strokeStyle=theme.light;ctx.lineWidth=2;ctx.globalAlpha=.35;ctx.strokeRect(18,18,w-36,h-36);ctx.globalAlpha=1;
}
function drawScenery(t){for(const d of (terrainDecorationView||decorations)){if(d.kind!==7||d.r<.56||(buildingTerrain?!terrainVisible(d.x,d.y,160):!inView(d.x,d.y,140)))continue;if(Math.hypot(d.x-CAMP.x,d.y-CAMP.y)<230)continue;const theme=themeAt(d.x,d.y),season=mixedSeason(d.x,d.y,d.rotation/TAU).id;const size=22+d.r*20;ctx.save();ctx.translate(d.x,d.y);ellipse(3,10,size*.9,size*.35,theme.shadow+'44');const tree=assets[`terrain-tree-${season}`];
  if(tree){const width=size*2.55,height=size*2.5;ctx.drawImage(tree,-width/2,-height+size*.32,width,height);}
  else if(season==='winter'){ctx.fillStyle='#7c968c';ctx.fillRect(-3,-15,6,22);for(let n=0;n<3;n++){ctx.fillStyle=n%2?'#a6bbb1':'#d3dfd3';ctx.beginPath();ctx.moveTo(0,-size*1.8+n*size*.32);ctx.lineTo(-size*(.55+n*.15),-12+n*7);ctx.lineTo(size*(.55+n*.15),-12+n*7);ctx.closePath();ctx.fill();}}
  else if(season==='autumn'){ctx.fillStyle='#6d6146';ctx.fillRect(-3,-25,6,31);for(let n=0;n<5;n++){const a=n*TAU/5;circle(Math.cos(a)*size*.45,-size*.75+Math.sin(a)*size*.25,size*.53,n%2?'#aa7b48':'#bb9251');}circle(-5,-size,size*.5,'#cba466');}
  else if(season==='summer'){ctx.fillStyle='#8d754d';ctx.fillRect(-3,-23,6,28);for(let n=0;n<5;n++){const a=n*TAU/5;ctx.save();ctx.translate(0,-29);ctx.rotate(a);ctx.fillStyle=n%2?'#7b8445':'#92974d';ctx.beginPath();ctx.ellipse(0,-size*.5,size*.24,size*.75,-.2,0,TAU);ctx.fill();ctx.restore();}}
  else{ctx.fillStyle='#64744d';ctx.fillRect(-3,-25,6,31);for(let n=0;n<5;n++){const a=n*TAU/5;circle(Math.cos(a)*size*.4,-size*.8+Math.sin(a)*size*.25,size*.57,n%2?'#839769':'#8fa274');}circle(-7,-size,size*.48,'#a1b381');if(d.r>.78){circle(-12,-size-5,5,'#d7b6a7');circle(13,-size+3,4,'#dfc5b0');}}
  ctx.restore();}}
function drawCamp(){
 ctx.save();ctx.translate(CAMP.x,CAMP.y);
 circle(0,0,CAMP.radius+12,'#81907c44','#e6dcc299',3);circle(0,0,CAMP.radius,'#b9b18e');circle(0,0,CAMP.radius-8,null,'#e1d8b8',2);
 for(let i=0;i<16;i++){const a=i*TAU/16;ellipse(Math.cos(a)*178,Math.sin(a)*178,10,7,'#7e8374');}
 ctx.restore();
}
// Source contours separate the stall, forge and fire on camp-landmark.png.
// Keep the flame animation anchored to the painted coals.
const campStall=new Path2D('M265 60H1000V500L990 543 920 543 929 561 888 606 650 671 620 776 583 807 578 841 505 841 434 781H265Z');
const campForge=new Path2D('M916 543L1068 550 1100 470H1272V885L1040 890 952 861 932 843 858 784 851 634 977 590Z');
const campFire=new Path2D('M410 788L480 801 534 848 578 845 599 798 644 781 670 658H791L843 760 855 851 907 830 965 872 985 1033H410Z');
// Both terrain paths share the same live props. Keep the spawn lane clear
// and fade the artwork, never the interaction ring, when crossing the fire.
function drawCampProps(actors,t){
 const art=campArt();
 ctx.save();ctx.translate(CAMP.x,CAMP.y);
 function prop(path,sx,sy,sw,sh,x,y,w){
  const s=w/sw,h=sh*s;
  let alpha=.81;
  for(const p of actors){
   const dx=Math.abs(p.x-CAMP.x-x)-w/2-9,dy=p.y-CAMP.y-y;
   alpha=Math.min(alpha,.24+.57*clamp(Math.max(dx,-dy-13,dy-h-84)/14,0,1));
  }
  ctx.save();ctx.globalAlpha=alpha;
  ellipse(x,y+h*.79,w*.48,h*.15,'#48321e32');
  ctx.translate(x-w/2,y);ctx.scale(s,s);ctx.translate(-sx,-sy);
  ctx.clip(path);ctx.drawImage(art.image,sx,sy,sw,sh,sx,sy,sw,sh);
  ctx.restore();return alpha;
 }
 if(art&&art.image.width===1402&&art.image.height===1122){
  prop(campStall,265,60,735,781,-109,-67,78);
  prop(campForge,851,470,421,420,110,-53,73);
  ctx.globalAlpha=prop(campFire,410,658,575,375,-2,40,110);
 }else if(art){
  ctx.globalAlpha=.58;ctx.drawImage(art.image,...art.crop,-52,26,116,112);
  ctx.translate(0,35);
 }else{
  ctx.save();ctx.translate(0,78);ctx.scale(.5,.5);
  // Asset-load fallback keeps the camp usable on old or incomplete installs.
  ctx.fillStyle='#746650';ctx.fillRect(-105,-63,7,53);ctx.fillRect(-40,-63,7,53);ctx.fillStyle='#6c967f';ctx.beginPath();ctx.moveTo(-122,-62);ctx.lineTo(-72,-107);ctx.lineTo(-22,-62);ctx.closePath();ctx.fill();
  ctx.fillStyle='#dcc99b';ctx.fillRect(-108,-22,74,14);ellipse(76,-31,34,17,'#726954');ctx.fillStyle='#4b5759';ctx.fillRect(58,-49,36,17);ctx.fillRect(69,-35,15,20);
  ctx.restore();
 }
 ctx.translate(0,40);
 drawCampAtmosphere(ctx,{x:0,y:0},t,presentationOptions);
 ctx.restore();
}
// These labels move with the camera, unlike the cached terrain. Keep the measured
// text inside the viewport even with a partial tile, camera zoom or a HiDPI canvas.
function worldText(text,x,y,optional=false){
 const m=ctx.getTransform(),scale=m.a/viewport.dpr;
 const sx=(m.a*x+m.e)/viewport.dpr,sy=(m.d*y+m.f)/viewport.dpr;
 if(sx<0||sx>viewport.w||sy<0||sy>viewport.h)return;
 const width=Math.min(viewport.w-24,ctx.measureText(text).width*scale),half=width/2+8;
 const px=clamp(sx,half,viewport.w-half),py=clamp(sy,26,viewport.h-10);
 if(optional&&overlapsHud(px-half,py-20,px+half,py+6))return;
 ctx.save();ctx.textAlign='center';ctx.textBaseline='alphabetic';ctx.lineJoin='round';
 ctx.strokeStyle='#17130ddb';ctx.lineWidth=3/scale;
 const dx=x+(px-sx)/scale,dy=y+(py-sy)/scale;
 ctx.strokeText(text,dx,dy,width/scale);ctx.fillText(text,dx,dy,width/scale);ctx.restore();
}
// Keep pale clothing readable on the snow without tinting skills, warning
// contours or projectiles. The winter weight fades at the region boundary.
function shadeSnowBehindPlayers(playerPositions){
  if(!winterTrail)return;
  for(let i=0;i<playerPositions.length;i++){
    const p=state.players[i],{x,y}=playerPositions[i];
    if(p.dead||(p.character!=='bloom'&&p.character!=='gale')||!inView(x,y,100))continue;
    const snow=seasonWeights(x,y)[3];
    if(snow<=0)continue;
    ctx.save();
    ctx.translate(x,y-36);ctx.scale(1,1.34);
    const shade=ctx.createRadialGradient(0,0,9,0,0,46);
    shade.addColorStop(0,'#142f4980');
    shade.addColorStop(.45,'#142f494d');
    shade.addColorStop(1,'#142f4900');
    ctx.fillStyle=shade;ctx.globalAlpha=snow;
    ctx.fillRect(-46,-46,92,92);
    ctx.restore();
  }
}
function drawExplorationSites(playerPositions){
 const own=me();if(!own)return;
 if(inView(CAMP.x,CAMP.y,170)&&!own.inCamp){
  ctx.save();ctx.font='bold 14px "Microsoft YaHei",sans-serif';ctx.fillStyle='#ffe6ae';
  // Leave the player, nameplate and health bar clear.
  for(const dy of [-123,-182,11]){
   const x=CAMP.x,y=CAMP.y+dy;
   if(playerPositions.some(p=>Math.abs(p.x-x)<96&&p.y>y-36&&p.y<y+128))continue;
   worldText('中央营地',x,y,true);break;
  }
  ctx.restore();
 }
 for(const site of catalog.explorationSites||[]){
  if(!inView(site.x,site.y,winterTrail?220:130))continue;
  const status=state.monuments?.find(item=>item.id===site.id)||{},ready=!status.active&&!status.cooldown,progress=clamp((own.explorationProgress?.[site.id]||0)/2,0,1),color=REGIONS.find(r=>r.id===site.season)?.color||'#d9d2a7';
  ctx.save();ctx.translate(site.x,site.y);
  if(!winterTrail?.drawSiteArt(ctx,site,playerPositions,ready)){
   ellipse(0,31,55,16,'#24392945');ctx.globalAlpha=ready?1:.62;const art=explorationArt(site.season);if(art){const height=125,width=art.crop[2]/art.crop[3]*height;ctx.drawImage(art.image,...art.crop,-width/2,-height+35,width,height);}else{ctx.fillStyle=ready?'#8d8269':'#7f9279';ctx.beginPath();ctx.moveTo(-17,19);ctx.lineTo(-13,-31);ctx.lineTo(0,-44);ctx.lineTo(14,-30);ctx.lineTo(18,19);ctx.closePath();ctx.fill();ctx.strokeStyle=ready?color:'#dce8c5';ctx.lineWidth=3;ctx.stroke();}ctx.globalAlpha=1;
  }
  if(progress>0&&ready){
   ctx.strokeStyle='#f5efc8';ctx.lineWidth=5;ctx.beginPath();ctx.arc(0,0,45,-Math.PI/2,-Math.PI/2+TAU*progress);ctx.stroke();
  }
  if(fightingBoss&&!progress) {ctx.restore();continue;}
  const near=Math.hypot(site.x-own.x,site.y-own.y)<260;
  const note=status.active?'守卫在场':status.cooldown?`${formatTime(status.cooldown)} 后刷新`:
    bossSlotsFull?'先击败一只 Boss':progress>0?`再停留 ${(Math.ceil((1-progress)*20)/10).toFixed(1)} 秒`:'停留 2 秒召唤守卫';
  ctx.font='bold 13px "Microsoft YaHei",sans-serif';ctx.fillStyle=ready?'#fff0c7':'#d5dfbd';
  // Show the interaction on approach, not on every distant landmark.
  const labelY=near?65:54;
  const crowded=playerPositions.some(p=>Math.abs(p.x-site.x)<105&&p.y-site.y>labelY-25&&p.y-site.y<labelY+110);
  const spot=winterTrail?.siteLabel(site,playerPositions,labelY,crowded);
  if(spot!==false)worldText(near?note:site.name,spot?.x??0,spot?.y??(crowded?-108:labelY),true);
  ctx.restore();
 }
}
function drawPickup(p,t){if(!inView(p.x,p.y))return;const bob=Math.sin(t*3+p.x)*2;ellipse(p.x,p.y+5,5,2,'#263e2425');if(p.kind==='coin'){circle(p.x,p.y+bob,5,'#d4b965','#877740',.8);line(p.x,p.y-2+bob,p.x,p.y+2+bob,'#f6e4a1',1.5);}else if(p.kind==='heal'){circle(p.x,p.y+bob,6,'#ece8c3','#bb8574',1);line(p.x-3,p.y+bob,p.x+3,p.y+bob,'#b67165',2);line(p.x,p.y-3+bob,p.x,p.y+3+bob,'#b67165',2);}else{ctx.globalAlpha=.24;circle(p.x,p.y+bob,9,'#ceeac7');ctx.globalAlpha=1;diamond(p.x,p.y+bob,4.5,'#cee3a6');diamond(p.x-1,p.y-1+bob,2,'#f1f5d1');}}
function drawEnemy(e,t,dt,preview=false){const pos=preview?e:position(e,dt);if(!preview&&!inView(pos.x,pos.y,150))return;const r=e.radius||15,season=e.season||stageDef(state.stage).season,colors={spring:['#718556','#a3b877','#d5b2a0'],summer:['#a26843','#d79a5a','#f4ca80'],autumn:['#86603d','#bd8848','#e3b56c'],winter:['#819d9b','#b5d3ca','#e4efdf']}[season]||['#718556','#a3b877','#d5b2a0'];const boss=e.kind==='boss'||e.kind==='mini',bob=Math.sin(t*(e.kind==='fast'?13:7)+e.x)*Math.min(3,r*.12);ctx.save();ctx.translate(pos.x,pos.y);drawEnemyGround(ctx,e,t,presentationOptions);ellipse(0,r*.44,r*.9,r*.36,'#263c2940');if(e.slow){circle(0,0,r+4,null,'#d8f2e88c',2);}ctx.translate(0,bob-(e.airborne?Math.sin(Math.min(1,e.airTime/1.4)*Math.PI)*130+35:0));
  if(drawMonsterArt(ctx,e,t,presentationOptions)){}
  else if(e.kind==='laser'){ellipse(0,0,r*.9,r,'#43576d');diamond(0,-3,r*.85,'#99e3ed');circle(0,-3,6,'#faffec');ctx.save();ctx.rotate(e.angle||0);line(8,0,r+10,0,'#d1ffff',5);ctx.restore();}
  else if(e.kind==='venom'){ellipse(0,2,r,r*.9,'#6e8448');circle(-r*.5,-r*.5,r*.48,'#bec85f');circle(r*.5,-r*.5,r*.48,'#b6cf62');circle(-6,-1,3,'#332d45');circle(6,-1,3,'#332d45');circle(0,r*.45,6,'#773f7d');}
  else if(boss){const isFinal=e.kind==='boss';ctx.save();ctx.rotate(t*.25);for(let i=0;i<8;i++){const a=i*TAU/8;line(Math.cos(a)*(r+7),Math.sin(a)*(r+7),Math.cos(a)*(r+14),Math.sin(a)*(r+14),colors[2]+'75',3);}ctx.restore();ctx.fillStyle=colors[0];ctx.beginPath();ctx.moveTo(-r*.8,r*.45);ctx.quadraticCurveTo(-r*1.15,-r*.3,-r*.5,-r*.76);ctx.quadraticCurveTo(0,-r*1.2,r*.5,-r*.76);ctx.quadraticCurveTo(r*1.15,-r*.3,r*.8,r*.45);ctx.closePath();ctx.fill();circle(0,-r*.08,r*.69,colors[1]);
    if(season==='spring'){for(let i=0;i<7;i++){const a=i*TAU/7-Math.PI/2;ellipse(Math.cos(a)*r*.73,Math.sin(a)*r*.72-r*.08,r*.25,r*.34,i%2?'#c79d99':'#dfb7a7');}circle(0,-r*.07,r*.53,colors[0]);}
    else if(season==='summer'){for(const side of [-1,1]){ctx.fillStyle=colors[0];ctx.beginPath();ctx.moveTo(side*r*.5,-r*.1);ctx.lineTo(side*r*1.65,-r*.65);ctx.lineTo(side*r*1.4,r*.3);ctx.lineTo(side*r*.7,r*.5);ctx.fill();}ctx.fillStyle='#ead6a2';ctx.beginPath();ctx.moveTo(-r*.45,-r*.5);ctx.lineTo(-r*.63,-r*1.3);ctx.lineTo(-r*.05,-r*.6);ctx.moveTo(r*.45,-r*.5);ctx.lineTo(r*.63,-r*1.3);ctx.lineTo(r*.05,-r*.6);ctx.fill();}
    else if(season==='autumn'){ctx.strokeStyle='#85602e';ctx.lineWidth=3;for(let n=-2;n<=2;n++){ctx.beginPath();ctx.ellipse(n*r*.12,0,r*(.7-Math.abs(n)*.1),r*.65,0,Math.PI*.58,Math.PI*1.42);ctx.stroke();}ctx.fillStyle='#586643';ctx.fillRect(-r*.1,-r,r*.2,r*.3);}
    else{for(let i=0;i<5;i++){const x=(i-2)*r*.31;ctx.fillStyle=i%2?'#d3ece5':'#a3cfc9';ctx.beginPath();ctx.moveTo(x-r*.16,-r*.5);ctx.lineTo(x,-r*(1.4-Math.abs(i-2)*.17));ctx.lineTo(x+r*.16,-r*.5);ctx.fill();}}
    const eyeColor=season==='winter'?'#e9ffff':'#f8dfa0';ellipse(-r*.25,-r*.15,r*.12,r*.065,eyeColor);ellipse(r*.25,-r*.15,r*.12,r*.065,eyeColor);line(-r*.17,r*.2,r*.17,r*.2,colors[0],2);if(isFinal)star(0,-r*.65,r*.12,'#f5dfab');
  }else if(e.kind==='special'){
    const style=e.style;
    if(style==='leaper'||style==='orbiter'){ellipse(0,0,r,r*.6,colors[0]);for(const side of [-1,1]){line(side*r*.6,r*.25,side*r*1.3,r*.5+Math.sin(t*10)*3,colors[1],4);line(side*r*.45,-r*.3,side*r*.7,-r,colors[1],4);}circle(-5,-3,2,'#fff2c3');circle(5,-3,2,'#fff2c3');}
    else if(style==='splitter'){for(let i=0;i<5;i++){const a=i*TAU/5;circle(Math.cos(a)*r*.65,Math.sin(a)*r*.65,r*.5,colors[i%2]);}circle(0,0,r*.45,colors[2]);}
    else{ctx.save();ctx.rotate(style==='spiral'?t*.8:0);star(0,0,r*1.2,colors[0],style==='sniper'?3:6);star(0,0,r*.7,colors[1],style==='healer'?4:6);ctx.restore();circle(0,0,4,colors[2]);if(style==='healer'){line(-7,-r-10,7,-r-10,colors[2],3);line(0,-r-17,0,-r-3,colors[2],3);}}

  }else if(e.kind==='warden'){
    ellipse(0,0,r*.85,r,colors[0]);ellipse(0,-r*.35,r*.5,r*.6,colors[1]);
    ctx.save();ctx.rotate(e.angle||0);ctx.strokeStyle=e.guardBroken?'#968d72':'#e7dcac';ctx.lineWidth=5;ctx.beginPath();ctx.arc(0,0,r+5,-1.05,1.05);ctx.stroke();if(!e.guardBroken){ctx.globalAlpha=.2;ctx.fillStyle='#e5e2bc';ctx.beginPath();ctx.moveTo(0,0);ctx.arc(0,0,r+7,-1.05,1.05);ctx.closePath();ctx.fill();}ctx.restore();
    circle(-5,-4,2,'#f4e5b5');circle(5,-4,2,'#f4e5b5');
  }else if(e.kind==='hexer'){
    ctx.fillStyle=colors[0];ctx.beginPath();ctx.moveTo(0,-r*1.4);ctx.lineTo(-r,r*.6);ctx.lineTo(r,r*.6);ctx.closePath();ctx.fill();circle(0,-r*.2,r*.4,colors[1]);
    for(const side of [-1,1]){line(side*r*.6,0,side*r*1.2,-r*.3,colors[2],3);star(side*r*1.2,-r*.4,e.casting?8:4,'#d4ce8f',4,t);}
  }else if(e.kind==='charger'){
    ctx.save();ctx.scale(horizontalFacingScale(Math.cos(e.angle||0),'right'),1);ctx.rotate(Math.PI/2);ellipse(0,2,r*.85,r,colors[0]);ellipse(0,-4,r*.6,r*.7,colors[1]);
    for(const side of [-1,1]){line(side*r*.52,-r*.4,side*r*.8,-r*1.2,'#efe0b0',4);line(side*r*.7,r*.5,side*r,r*.8,colors[0],5);}circle(-5,-7,2,'#ffe4ad');circle(5,-7,2,'#ffe4ad');ctx.restore();
    if(e.charging)circle(0,0,r+5,null,'#edb178',2);
  }else if(e.kind==='bomber'){
    circle(0,0,r,colors[0]);for(let i=0;i<7;i++){const a=i*TAU/7+t*.4;circle(Math.cos(a)*r*.8,Math.sin(a)*r*.8,4,colors[1]);}
    circle(0,0,r*.5,e.fuse?'#ffc48c':colors[2]);star(0,-r-4,5+Math.sin(t*8)*2,'#ebc289');circle(-4,-1,2,colors[0]);circle(4,-1,2,colors[0]);if(e.fuse)circle(0,0,r+4+Math.sin(t*16)*3,null,'#ffc28e',2);
  }else if(e.kind==='summoner'){
    ctx.fillStyle=colors[0];ctx.beginPath();ctx.moveTo(0,-r);ctx.lineTo(-r,r*.7);ctx.lineTo(r,r*.7);ctx.closePath();ctx.fill();circle(0,-r*.4,r*.4,colors[1]);
    line(r*.85,r*.8,r*.85,-r*1.2,colors[2],3);star(r*.85,-r*1.2,8,'#ebdbad',5,t);for(let i=0;i<3;i++){const a=t+i*TAU/3;diamond(Math.cos(a)*r*1.3,Math.sin(a)*r*.45+5,4,colors[2]);}
    circle(-4,-r*.45,2,'#f7edc7');circle(4,-r*.45,2,'#f7edc7');
  }else if(e.kind==='fast'){ctx.save();ctx.scale(horizontalFacingScale(Math.cos(e.angle||0),'right'),1);ctx.rotate(Math.PI/2);ctx.fillStyle=colors[0];ctx.beginPath();ctx.moveTo(0,-r*1.2);ctx.quadraticCurveTo(r*.9,-r*.3,r*.64,r*.45);ctx.lineTo(r*.2,r*.8);ctx.lineTo(0,r*.5);ctx.lineTo(-r*.2,r*.8);ctx.lineTo(-r*.64,r*.45);ctx.quadraticCurveTo(-r*.9,-r*.3,0,-r*1.2);ctx.fill();ctx.fillStyle=colors[1];ctx.beginPath();ctx.moveTo(-r*.45,-r*.2);ctx.lineTo(-r*.85,-r*.95);ctx.lineTo(-r*.12,-r*.5);ctx.moveTo(r*.45,-r*.2);ctx.lineTo(r*.85,-r*.95);ctx.lineTo(r*.12,-r*.5);ctx.fill();circle(-r*.25,-r*.28,2,'#ede8bd');circle(r*.25,-r*.28,2,'#ede8bd');ctx.restore();
  }else if(e.kind==='tank'){ctx.fillStyle=colors[0];ctx.beginPath();for(let i=0;i<7;i++){const a=i*TAU/7-.5;i?ctx.lineTo(Math.cos(a)*r,Math.sin(a)*r):ctx.moveTo(Math.cos(a)*r,Math.sin(a)*r);}ctx.closePath();ctx.fill();ctx.fillStyle=colors[1];ctx.beginPath();ctx.moveTo(-r*.6,-r*.65);ctx.lineTo(r*.2,-r*.88);ctx.lineTo(r*.63,-r*.35);ctx.lineTo(-r*.35,-r*.2);ctx.closePath();ctx.fill();line(-r*.5,r*.05,-r*.12,r*.05,'#f5e9bb',2);line(r*.1,r*.05,r*.45,r*.05,'#f5e9bb',2);
  }else if(e.kind==='ranged'){ctx.fillStyle=colors[0];ctx.beginPath();ctx.moveTo(0,-r*1.2);ctx.quadraticCurveTo(-r*1.1,-r*.4,-r*.8,r*.6);ctx.lineTo(-r*.35,r*.3);ctx.lineTo(0,r*.7);ctx.lineTo(r*.35,r*.3);ctx.lineTo(r*.8,r*.6);ctx.quadraticCurveTo(r*1.1,-r*.4,0,-r*1.2);ctx.fill();circle(0,-r*.2,r*.34,colors[1]);circle(-r*.15,-r*.2,1.5,'#f7e5bd');circle(r*.15,-r*.2,1.5,'#f7e5bd');star(r*.9,-r*.3,4+Math.sin(t*5),colors[2]);
  }else{ctx.fillStyle=colors[0];ctx.beginPath();ctx.moveTo(-r,r*.25);ctx.bezierCurveTo(-r*1.1,-r*.7,-r*.35,-r*.9,0,-r*.76);ctx.bezierCurveTo(r*.55,-r,r*1.05,-r*.4,r,r*.25);ctx.quadraticCurveTo(0,r*.7,-r,r*.25);ctx.fill();ellipse(-r*.3,-r*.48,r*.45,r*.21,colors[1]);circle(-r*.28,-r*.03,2,'#e8e7c0');circle(r*.28,-r*.03,2,'#e8e7c0');if(season==='spring'){ctx.fillStyle='#496b45';ctx.beginPath();ctx.ellipse(2,-r*.85,3,7,.5,0,TAU);ctx.fill();}else if(season==='autumn'){ellipse(0,-r*.6,r*1.1,r*.44,'#bf8051');circle(-r*.45,-r*.7,2,'#e9d5a4');circle(r*.35,-r*.66,2.5,'#e9d5a4');}else if(season==='winter'){circle(-r*.15,-r*.6,4,'#eff4df');}else star(0,-r*.82,4,'#f0c375');}
  if(e.marked){star(0,-r-28,6,'#cfc0ee',4,t);circle(0,0,r+3,null,'#c9b7e866',1);}
  if(!preview&&e.id===me()?.targetId){ctx.save();ctx.rotate(t*1.8);ctx.strokeStyle='#ffd97a';ctx.lineWidth=2;ctx.setLineDash([6,4]);const lr=r+9;ctx.strokeRect(-lr,-lr,lr*2,lr*2);ctx.restore();ctx.setLineDash([]);}
  if(e.hp<e.maxHp&&e.hp>0&&!boss){const w=Math.max(22,r*2);ctx.fillStyle='#17130dcc';ctx.fillRect(-w/2-1,-r-12,w+2,5);ctx.fillStyle=e.fieldBoss?'#f2c46b':'#e58f76';ctx.fillRect(-w/2,-r-11,w*clamp(e.hp/e.maxHp,0,1),3);}if(e.fieldBoss)star(0,-r-17,7,'#ffd36b',4);ctx.restore();
}
function heroCrop(char,image){const data=assets.manifest?.heroes?.[char];if(data?.crop||data?.bounds){const c=data.crop||data.bounds;return Array.isArray(c)?c:[c.x,c.y,c.width,c.height];}if(char==='gale')return [74,28,647,1240];if(char==='shade')return [290,0,715,1254];return [170,15,970,1239];}
function drawPet(p,t,dt){const pos=position(p,dt);p={...p,x:pos.x,y:pos.y};
  ctx.save();ctx.translate(p.x,p.y);const scale=p.kind==='dragon'?1+(p.level-1)*.2:1;ctx.scale(scale,scale);
  ellipse(0,10,17,6,'#203b3040');const bob=Math.sin(t*7+p.index)*2;
  if(p.boosted)circle(0,0,26,null,'#bff6b3',2);
  if(p.kind==='dragon'){
    if(!drawPetArt(ctx,p,t,presentationOptions)){ellipse(0,2+bob,12,16,'#e38b47');ellipse(0,7+bob,7,10,'#f9d28b');circle(0,-12+bob,12,'#e9a55b');circle(-4,-14+bob,2,'#27382b');circle(5,-14+bob,2,'#27382b');}
  }else if(p.kind==='dog'){
    if(!drawPetArt(ctx,p,t,presentationOptions)){ellipse(0,1+bob,19,11,'#d6ae77');circle(13,-9+bob,11,'#e8c99c');ellipse(8,-15+bob,5,9,'#866341');ellipse(20,-15+bob,4,8,'#866341');circle(17,-10+bob,2,'#293529');circle(23,-6+bob,3,'#443728');line(-12,7,-12,16,'#957248',5);line(10,7,10,16,'#957248',5);line(-16,0,-25,-9+Math.sin(t*9)*4,'#d6ae77',6);}
  }else{
    if(!drawPetArt(ctx,p,t,presentationOptions)){circle(0,bob,17,'#a5eddf66','#d0fff2',2);diamond(0,bob,12,'#c7fff0');}
  }
  ctx.scale(1/scale,1/scale);ctx.fillStyle='#254a3c';ctx.fillRect(-20,-30*scale,40,4);ctx.fillStyle='#bef1ab';ctx.fillRect(-20,-30*scale,40*clamp(p.hp/p.maxHp,0,1),4);ctx.restore();
}
const liveNames=[],rescuePlans=new Map();
function reserveRescueLabels(){
  rescuePlans.clear();
  const own=me();
  if(!own||own.dead||state.status!=='playing')return;
  for(const ally of state.players){
    if(ally.id===playerId||!ally.dead)continue;
    const slot=planRescue(own,ally,viewport,camera,effectiveScale(),hudRects,overlapsHud);
    rescuePlans.set(ally.id,slot);
    if(slot?.rescue)liveNames.push({l:slot.left,r:slot.right,t:slot.top,b:slot.bottom});
  }
}
function namePosition(p,name,bob){
  const m=ctx.getTransform(),scale=m.a/viewport.dpr,px=m.e/viewport.dpr,py=m.f/viewport.dpr;
  if(scale<=0||px<0||px>viewport.w||py<0||py-75*scale>viewport.h)return null;
  const half=Math.max(29,Math.min(112,ctx.measureText(name).width)/2+3),side=half+39;
  const site=winterTrail?.nameSlot(p,state.players,catalog.explorationSites);
  const candidates=[[0,0],[side,29],[-side,29],[side,64],[-side,64],[0,136],[side,107],[-side,107]];
  if(site)candidates.unshift([Math.sign(site.x)*side,site.y]);
  const allies=state.players.filter(q=>q.id!==p.id).map(q=>position(q,0));
  for(const [x,y] of candidates){
    const l=px+(x-half)*scale,r=px+(x+half)*scale,t=py+(y-112+bob)*scale,b=py+(y-76+bob)*scale;
    if(l<3||t<3||r>viewport.w-3||b>viewport.h-3||overlapsHud(l,t,r,b))continue;
    if(liveNames.some(o=>o.l<r+4&&o.r>l-4&&o.t<b+4&&o.b>t-4))continue;
    if(allies.some(q=>Math.abs(x+p.x-q.x)<half+34 && y+p.y-q.y> -14 && y+p.y-q.y<141))continue;
    liveNames.push({l,r,t,b});
    return {x,y};
  }
  return null;
}
function drawPlayer(p,t,dt){const pos=position(p,dt),self=p.id===playerId,floral=p.character==='bloom',color=floral?'#e5c5ab':'#dce3bd';const heroColor={shade:'#d9c8ec',bloom:'#e8ddb0',gale:'#c3e9db',blade:'#f0b3a2'}[p.character]||color;ctx.save();ctx.translate(pos.x,pos.y);ellipse(0,9,18,7,'#223d2e50');ctx.beginPath();ctx.ellipse(0,6,21,10,0,.12,Math.PI-.12);ctx.strokeStyle='#16272d';ctx.lineWidth=5;ctx.stroke();ctx.strokeStyle=self?'#ffdc81':'#7be5fa';ctx.lineWidth=2.6;ctx.stroke();if(p.dead){circle(0,0,29,'#1c382329','#e6d2b76b');ctx.font='25px Georgia';ctx.fillStyle='#ece4c5';ctx.textAlign='center';ctx.fillText('☾',0,7);if(p.reviveProgress){ctx.beginPath();ctx.arc(0,0,32,-Math.PI/2,-Math.PI/2+TAU*clamp(p.reviveProgress/(p.reviveRequired||200),0,1));ctx.strokeStyle='#def0b3';ctx.lineWidth=3;ctx.stroke();}ctx.font='9px sans-serif';worldText(self?'等待队友攻击救援':'点击锁定 · 攻击救援',0,-53,true);worldText(`${Math.floor(p.reviveProgress||0)}/${p.reviveRequired||200} · 难度${p.downCount||1}/10`,0,-39,true);ctx.restore();return;}
  if(p.shield>0){const color=floral?'#dfecb2':'#cdbfea',breathe=performanceMode||reducedMotion?0:Math.sin(t*1.2)*.02;circle(0,-20,34*(1+breathe),null,color+'aa',2);circle(0,-20,37*(1+breathe),null,color+'35',1);for(let i=0;i<3;i++){const angle=t*1.5+i*TAU/3;star(Math.cos(angle)*33,-20+Math.sin(angle)*33,4,heroColor,floral?5:4,angle);}if(!performanceMode&&!reducedMotion){const a=t*.3;ctx.globalAlpha=.5;diamond(Math.cos(a)*37,-20+Math.sin(a)*37*.9,2.4,color);ctx.globalAlpha=1;}}
  if(p.invulnerable>0){ctx.globalAlpha=.6+Math.sin(t*40)*.25;circle(0,-15,30,'#e1e7bd19','#e3eec275');}
  const moving=pos.blend>.05,phase=pos.phase;
  if(moving&&!performanceMode&&!reducedMotion){
    // 复用步频：花医脚下撒淡雅花瓣（流光），其他角色沿用尘土。
    const step=Math.floor(phase/Math.PI),last=stepPhase.get(p.id);
    if(last!==undefined&&step!==last&&particles.length<300){
      for(let i=0;i<2;i++)particles.push(floral
        ?{x:pos.x+(Math.random()-.5)*13,y:pos.y+8,vx:(Math.random()-.5)*18-(p.facingX||0)*10,vy:-6-Math.random()*12,life:.34,max:.72,color:i?'#f3d6df':'#eccbe0',r:2+Math.random()*1.2,petal:true,spin:Math.random()*TAU+step*.6}
        :{x:pos.x+(Math.random()-.5)*10,y:pos.y+9,vx:(Math.random()-.5)*26-(p.facingX||0)*14,vy:-10-Math.random()*14,life:.3,max:.6,color:'#d9cdb0',r:2+Math.random()*1.6});
    }
    stepPhase.set(p.id,step);
  }
  if(p.dashTime>0&&!reducedMotion&&!performanceMode&&Math.random()<.8)spawnDust(particles,pos.x,pos.y,2);
  drawWeaponAura(p,t);
  // Texture-frame hero art (user preference): procedural rig reverted.
  // heroPose 与 drawHeroSprite 必须吃同一份连续 motion（pos.blend / pos.phase），
  // 否则名字、血条和精灵的起伏会各走一套，看起来像两个物体。
  const heroMotion={blend:pos.blend,phase},art=actorsReady?heroArt(p.character):null,pose=heroPose(p,heroMotion,t,{...presentationOptions,hasActionFrame:true}),bob=pose.bob;
  if(art)drawHeroSprite(ctx,art.image,art.crop,p,heroMotion,t,{...presentationOptions,artFacing:art.facing});
  else drawHeroRig(ctx,p,pos,t,{...presentationOptions,pose,performanceMode,reducedMotion});
  ctx.save();
  const name=p.isBot?p.name.replace(/^同行伙伴·/,''):p.name;
  ctx.globalAlpha=1;ctx.font='600 11px "Microsoft YaHei",sans-serif';ctx.textAlign='center';ctx.textBaseline='alphabetic';
  const slot=namePosition(p,name,bob);
  if(slot){
    if(slot.x||slot.y){
      const sx=Math.sign(slot.x);
      ctx.beginPath();ctx.moveTo(sx*21,slot.y>102?16:-37);
      ctx.lineTo(slot.x-sx*26,slot.y-87+bob);
      ctx.strokeStyle='#0e242ac4';ctx.lineWidth=2.5;ctx.stroke();
      ctx.strokeStyle=self?'#fce2a4b5':'#a1dff9b5';ctx.lineWidth=1;ctx.stroke();
    }
    ctx.translate(slot.x,slot.y);
    ctx.lineJoin='round';ctx.lineWidth=3;ctx.strokeStyle='#111a22ec';ctx.fillStyle=self?'#fff0b7':'#e7f8ff';
    ctx.strokeText(name,0,-97+bob,112);ctx.fillText(name,0,-97+bob,112);
  {const ratio=clamp(p.hp/p.maxHp,0,1);ctx.fillStyle='#17130dd9';ctx.beginPath();ctx.roundRect(-27,-90+bob,54,6,3);ctx.fill();ctx.fillStyle=ratio<.3?'#e07e68':ratio<.6?'#e3b257':self?'#a5d28c':'#9cc6e6';ctx.beginPath();ctx.roundRect(-26,-89+bob,52*ratio,4,2);ctx.fill();}
  if(p.shield>0&&p.shieldTime>0){ctx.fillStyle='#17130dd9';ctx.beginPath();ctx.roundRect(-27,-83+bob,54,4,2);ctx.fill();ctx.fillStyle='#cfe8ee';ctx.beginPath();ctx.roundRect(-26,-82+bob,52*clamp(p.shield/(p.shieldMax||p.shield),0,1),2,1);ctx.fill();}
  }
  ctx.restore();ctx.globalAlpha=1;
  if(self&&p.dashCd<=.05)diamond(0,22,3,'#f6df9f');
  const orbit=p.skills.find(s=>s.id==='orbit');if(orbit){const count=2+(orbit.level>=2?1:0)+(orbit.branch==='guardian'?2:0),rad=orbit.branch==='reaper'?105:75;for(let i=0;i<count;i++){const a=t*2.9+i*TAU/count;ctx.save();ctx.translate(Math.cos(a)*rad,Math.sin(a)*rad);ctx.rotate(a);star(0,0,8,'#e5e7b9');ctx.restore();}}
  ctx.restore();
}
function drawProjectile(p,t,dt,shots){const pos=position(p,dt);p={...p,x:pos.x,y:pos.y};if(!inView(p.x,p.y))return;if(shots)shots.push(p);const r=p.radius||4,a=p.angle??Math.atan2(p.vy||0,p.vx||1);ctx.save();ctx.translate(p.x,p.y);ctx.rotate(a);if(p.enemy||p.kind==='enemy'){circle(0,0,r,'#fb5645','#491627',2);circle(1,0,r*.45,'#ffefba');}
  else if(p.kind==='bat'&&summons){
    // The body stays on the projectile centre as its wings open and close.
    const phase=reducedMotion?1:(Math.floor(t*16)+(Number(p.id?.slice(-1))||0))%4;
    drawSummon(3+(phase===3?1:phase),0,0,40);
  }
  else if(p.kind==='bat'){const flap=Math.sin(t*24+p.x*.035)*5;for(const side of [-1,1]){ctx.beginPath();ctx.moveTo(3,0);ctx.lineTo(-3,side*5);ctx.lineTo(-12,side*(14+flap));ctx.lineTo(-5,side*(13+flap));ctx.lineTo(-5,side*6);ctx.lineTo(4,side*7);ctx.closePath();ctx.fillStyle='#54416e';ctx.fill();ctx.strokeStyle='#b5a2d3';ctx.lineWidth=1;ctx.stroke();}ellipse(2,0,7,4,'#302a48');circle(6,-2,1.4,'#bcffde');circle(6,2,1.4,'#bcffde');}
  else if(['shadowArrow','shadowOrb','shadowDart'].includes(p.kind)){
    const arrowLength=Math.max(24,r*2.15),feather=clamp(r*.45,2.5,6);
    line(-arrowLength,0,4,0,'#a786c945',Math.max(4,r*.55));
    line(-arrowLength,0,4,0,'#dbc9f2',Math.max(1.5,r*.2));
    line(-arrowLength+2,0,-arrowLength+feather*2,-feather,'#e7d9f5',1.5);
    line(-arrowLength+2,0,-arrowLength+feather*2,feather,'#e7d9f5',1.5);
    ctx.beginPath();ctx.moveTo(1,-feather);ctx.lineTo(r+5,0);ctx.lineTo(1,feather);ctx.closePath();
    ctx.fillStyle='#f0e8fa';ctx.fill();ctx.strokeStyle='#b89ad7';ctx.lineWidth=1;ctx.stroke();
    line(-arrowLength+4,0,1,0,'#fff9',.7);
  }
  else if(p.kind==='seed'){
    // 手绘种子帧（facing=right，ctx 已按飞行角旋转，直接画即可）；帧未就绪或性能模式时回退原程序绘制。
    const seedFrame=performanceMode?null:heroActionArt('bloom_seed_fx',t*1000,presentationOptions);
    if(seedFrame?.image&&seedFrame.crop){const s=clamp((r+4)*2/Math.max(1,finiteNumber(seedFrame.height,22)),.6,3),ax=finiteNumber(seedFrame.anchor?.x,64),ay=finiteNumber(seedFrame.anchor?.y,64);ctx.drawImage(seedFrame.image,...seedFrame.crop,-ax*s,-ay*s,seedFrame.crop[2]*s,seedFrame.crop[3]*s);}
    else{circle(0,0,r+4,'#dae8aa33');ellipse(0,0,r+2,r,'#dbe7a8');line(-10,-2,0,0,'#a1c487',2);star(1,-1,3,'#f3eac2',5,t*4);}
  }
  else if(p.kind==='wind'){ctx.strokeStyle='#edf2c6';ctx.lineWidth=2.5;ctx.beginPath();ctx.arc(-6,0,12,-1.1,1.1);ctx.stroke();ctx.strokeStyle='#d5e6b366';ctx.lineWidth=5;ctx.beginPath();ctx.arc(-9,0,13,-1,1);ctx.stroke();}
  else if(p.kind==='frost'){star(0,0,r+3,'#def7ee',6,t);}
  else{const grad=ctx.createLinearGradient(-22,0,5,0);grad.addColorStop(0,'#f3edb600');grad.addColorStop(1,'#f6eabda8');ctx.fillStyle=grad;ctx.beginPath();ctx.moveTo(-24,-2);ctx.lineTo(2,-4);ctx.lineTo(6,0);ctx.lineTo(2,4);ctx.lineTo(-24,2);ctx.fill();star(0,0,r+2,p.gilded?'#ffdb75':'#fff4c8',4,t*4);}
  ctx.restore();}
function drawArena(){const a=state.arena;if(!a||!a.progress)return;ctx.save();ctx.fillStyle='#432f5966';ctx.fillRect(0,0,state.world.width,a.top);ctx.fillRect(0,a.bottom,state.world.width,state.world.height-a.bottom);ctx.fillRect(0,a.top,a.left,a.bottom-a.top);ctx.fillRect(a.right,a.top,state.world.width-a.right,a.bottom-a.top);ctx.strokeStyle='#e9bcff';ctx.lineWidth=4;ctx.setLineDash([18,12]);ctx.strokeRect(a.left,a.top,a.right-a.left,a.bottom-a.top);ctx.restore();}
// 效果层手绘帧叠画：elapsed 取效果已存活时长；帧缺失/播完/性能模式静默跳过，reducedMotion 由 heroActionArt 固定在第 0 帧。
function drawEffectArt(key,e,x,y,size,windowMs=Infinity){
  if(performanceMode||reducedMotion)return;
  const maxTtl=finiteNumber(e.maxTtl,finiteNumber(e.ttl)),elapsedMs=Math.max(0,(maxTtl-finiteNumber(e.ttl))*1000);
  if(elapsedMs>windowMs)return;
  const frame=heroActionArt(key,elapsedMs,presentationOptions);
  if(!frame?.image||!frame.crop)return;
  const s=size/Math.max(1,finiteNumber(frame.height,64)),ax=finiteNumber(frame.anchor?.x,64),ay=finiteNumber(frame.anchor?.y,64);
  ctx.save();ctx.translate(x,y);ctx.scale(s,s);
  ctx.drawImage(frame.image,...frame.crop,-ax,-ay,frame.crop[2],frame.crop[3]);
  ctx.restore();
}
// Only the archer's stationary lure uses this tint. Keep the shared dash path independent.
let shadeLure=null;
function drawShadeLure(e){
  if(!shadeLure&&actorsReady){
    const art=heroArt('shade');
    if(art){
      const sprite=document.createElement('canvas');
      sprite.width=art.crop[2];sprite.height=art.crop[3];
      const b=sprite.getContext('2d');
      b.drawImage(art.image,...art.crop,0,0,sprite.width,sprite.height);
      b.globalCompositeOperation='source-atop';
      const tint=b.createLinearGradient(0,0,0,sprite.height);
      tint.addColorStop(0,'#a782da96');tint.addColorStop(1,'#52387ad9');
      b.fillStyle=tint;b.fillRect(0,0,sprite.width,sprite.height);
      shadeLure=sprite;
    }
  }
  if(!shadeLure)return false;
  const h=60,w=h*shadeLure.width/shadeLure.height;
  ctx.globalAlpha=.58*clamp(e.ttl/.55,0,1);
  ellipse(e.x,e.y+2,19,5,'#563e8155');
  ctx.drawImage(shadeLure,e.x-w/2,e.y-h,w,h);
  return true;
}
function drawEffect(e,t){
  if(['venomToss','petFlame','petBite','petWind','windRecall'].includes(e.kind)){
    ctx.save();
    if(e.kind==='venomToss'){const q=clamp(1-e.ttl,0,1);circle(e.x+(e.x2-e.x)*q,e.y+(e.y2-e.y)*q-Math.sin(q*Math.PI)*50,8,'#b4d65a');}
    else if(e.kind==='windRecall'){
      const duration=e.maxTtl>0?e.maxTtl:(e.slot==='primary'?.6:.64);
      const progress=clamp(1-e.ttl/duration,0,1);
      circle(e.x,e.y,Math.max(0,e.radius)*progress,null,'#b9f0e5',3);
    }
    else {const color=e.kind==='petFlame'?'#ffbd64':e.kind==='petBite'?'#ffe5be':'#a9f4e8';line(e.x,e.y,e.x2,e.y2,color,e.kind==='petFlame'?7:2);star(e.x2,e.y2,12,color,4,t);}
    ctx.restore();return;
  }
if(!inView(e.x,e.y,250))return;const ratio=clamp(e.ttl/(e.maxTtl||.4),0,1),r=e.radius||25;ctx.save();ctx.globalAlpha=ratio;
  if(e.kind==='flower'){
    ctx.globalAlpha=Math.min(1,e.ttl/.6);
    circle(e.x,e.y,r,'#dd98c121','#f1beda99',1.5);
    circle(e.x,e.y,r*(.82+.07*Math.sin(t*5)),null,'#f5d4d855',1);
    for(let i=0;i<8;i++){
      const a=i*TAU/8;
      star(e.x+Math.cos(a)*r*.82,e.y+Math.sin(a)*r*.82,4,'#f6d9b5',5,a+t*.25);
    }
    if(summons){
      const opened=reducedMotion?1:clamp((e.maxTtl-e.ttl)/.3,0,1);
      drawSummon(opened<.6?1:0,e.x,e.y,54+16*opened);
    }else{
      ctx.translate(e.x,e.y);
      for(let i=0;i<6;i++){ctx.save();ctx.rotate(i*TAU/6+Math.sin(t*2)*.04);ellipse(0,-16,10,22,i%2?'#e8a9ca':'#f9d3e4');ctx.restore();}circle(0,0,10,'#fae7a5','#b89663',1.5);
    }
  }
  else if(['shadowShield','petalShield'].includes(e.kind)){const color=e.kind==='petalShield'?'#dfedba':'#cfbdec',spread=r*(1.3-ratio*.3);circle(e.x,e.y,spread,color+'15',color+'99',2);for(let i=0;i<7;i++){const a=i*TAU/7+t;star(e.x+Math.cos(a)*spread,e.y+Math.sin(a)*spread,6*ratio,color,e.kind==='petalShield'?5:4,a);}
    if(e.kind==='petalShield')drawEffectArt('bloom_shield_fx',e,e.x,e.y-16,spread*2);}
  else if(e.kind==='shadowFan'){const angle=e.angle||0;ctx.strokeStyle='#decdf4';ctx.lineWidth=3*ratio;ctx.beginPath();ctx.arc(e.x,e.y,r*(1.4-ratio*.5),angle-.65,angle+.65);ctx.stroke();for(let i=0;i<5;i++){const a=angle-.65+i*.325;line(e.x+Math.cos(a)*r*.2,e.y+Math.sin(a)*r*.2,e.x+Math.cos(a)*r,e.y+Math.sin(a)*r,'#c9b5ea88',2);}}
  else if(e.kind==='bladeSlash'){drawTaperedSlash(ctx,e.x,e.y,r,e.angle||0,ratio);if(!performanceMode&&!reducedMotion){const angle=e.angle||0,spread=r*(1.14-ratio*.1);ctx.save();ctx.globalCompositeOperation='lighter';ctx.globalAlpha=ratio*.4;ctx.beginPath();ctx.arc(e.x,e.y,spread*1.12,angle-.9,angle+.9);ctx.strokeStyle=weaponStyleById(e.ownerId)?.palette.glow||'#ffdf9e';ctx.lineWidth=10*ratio;ctx.stroke();ctx.restore();}}
  else if(['seedBurst','thornPulse','thorns'].includes(e.kind)){const spread=e.kind==='thorns'?r:r*(1.3-ratio*.4);circle(e.x,e.y,spread,'#90b65c22','#c6dd9a88',1.5);for(let i=0;i<(performanceMode?7:12);i++){const a=i*TAU/(performanceMode?7:12)+e.x;const x=e.x+Math.cos(a)*spread*.7,y=e.y+Math.sin(a)*spread*.7;line(x,y,x+Math.cos(a+.6)*9,y-12,'#bed59b',2);star(x,y-12,4,'#e7e2af',e.kind==='seedBurst'?5:3,a);}}
  else if(['enemyCast','enemyHeal','landing','gearFrost'].includes(e.kind)){
    const color=e.kind==='gearFrost'?'#c3edf4':e.kind==='enemyHeal'?'#b6d57c':'#f0bc87';circle(e.x,e.y,r*(1.3-ratio*.5),null,color,2);for(let i=0;i<6;i++){const a=i*TAU/6;star(e.x+Math.cos(a)*r*(1-ratio),e.y+Math.sin(a)*r*(1-ratio),4*ratio,color,e.kind==='gearFrost'?6:4,t);}
  }else if(e.kind==='garden'){
    // One broken mint perimeter with leaf pairs. No bright wash under the healer.
    ctx.globalAlpha=clamp(e.ttl/.4,0,1);
    ctx.setLineDash([14,8]);circle(e.x,e.y,r,'#55d4ad13','#89edd5bb',2);ctx.setLineDash([]);
    for(let i=0;i<6;i++){
      const a=TAU*(i+.5)/6;
      ctx.save();ctx.translate(e.x+Math.cos(a)*r,e.y+Math.sin(a)*r);ctx.rotate(a);
      if(summons){
        ctx.rotate(Math.PI/4);drawSummon(2,0,0,24);
      }else for(const side of [-1,1]){
        ctx.beginPath();ctx.ellipse(0,side*4,3,6,side*.55,0,TAU);
        ctx.fillStyle='#baf3c7';ctx.fill();ctx.strokeStyle='#265644';ctx.lineWidth=1;ctx.stroke();
      }
      ctx.restore();
    }
  }else if(e.kind==='bloomCast'){
    if(!reducedMotion&&!(summons&&e.slot==='flower')){
      ctx.globalAlpha=ratio*.58;
      drawEffectArt('bloom_garden_fx',e,e.x+r*.68,e.y+20,Math.min(56,r*.4),560);
    }
  }else if(e.kind==='corridor'){
    const dx=e.x2-e.x,dy=e.y2-e.y,len=Math.hypot(dx,dy);
    ctx.globalAlpha=clamp(e.ttl/.4,0,1);
    ctx.translate(e.x,e.y);ctx.rotate(Math.atan2(dy,dx));
    ctx.beginPath();ctx.roundRect(-r,-r,len+r*2,2*r,r);
    ctx.fillStyle='#7ee8d225';ctx.fill();
    ctx.setLineDash([8,7]);ctx.strokeStyle='#9de9d9a6';ctx.lineWidth=1.7;ctx.stroke();
  }else if(e.kind==='shadowStep'){
    for(let i=0;i<5;i++){const f=i/5;circle(e.x+(e.x2-e.x)*f,e.y+(e.y2-e.y)*f,r*(1-f*.5),'#b9a7d522','#d8cbe544',1);}line(e.x,e.y,e.x2,e.y2,'#d9c4f488',3);
  }else if(e.kind==='decoy'){
    if(!drawShadeLure(e)){
      ellipse(e.x,e.y+4,20,7,'#b6a6cd33');ctx.fillStyle='#a899c955';ctx.beginPath();ctx.moveTo(e.x,e.y-57);ctx.quadraticCurveTo(e.x-24,e.y-30,e.x-15,e.y);ctx.lineTo(e.x+15,e.y);ctx.quadraticCurveTo(e.x+24,e.y-30,e.x,e.y-57);ctx.fill();star(e.x,e.y-36,5,'#e4d5ef');
    }
  }else if(e.kind==='combo'){
    // The HUD already carries the move name. Let the beam carry its focus.
    for(const side of [-1,1])diamond(e.x+side*Math.min(92,r*.84),e.y+10,6,e.ice?'#b9f0ed':'#ffe397');
  }else if(e.kind==='enemyLink'){
    ctx.setLineDash([6,6]);line(e.x,e.y,e.x2,e.y2,'#e8a78e',2);ctx.setLineDash([]);ctx.font='11px "Microsoft YaHei"';ctx.textAlign='center';ctx.fillStyle='#ffe0b3';worldText(e.label,(e.x+e.x2)/2,(e.y+e.y2)/2-15);
  }else if(e.kind==='shieldBlock'||e.kind==='guardBreak'){
    const broken=e.kind==='guardBreak';circle(e.x,e.y,r*(1.3-ratio*.3),null,broken?'#f2ce93':'#b7dadd',2);for(let i=0;i<5;i++){const a=i*TAU/5;line(e.x+Math.cos(a)*r*.5,e.y+Math.sin(a)*r*.5,e.x+Math.cos(a)*r,e.y+Math.sin(a)*r,'#ebdcae',2);}
    if(broken){ctx.font='12px sans-serif';ctx.textAlign='center';ctx.fillStyle='#f3d5a0';worldText('破盾',e.x,e.y-r);}
  }else if(e.kind==='signal'){
    circle(e.x,e.y,r+Math.sin(t*5)*5,null,'#f2e5a3',2);line(e.x,e.y,e.x,e.y-48,'#f2e5a3',2);ctx.fillStyle='#eddf9e';ctx.beginPath();ctx.moveTo(e.x,e.y-48);ctx.lineTo(e.x+24,e.y-39);ctx.lineTo(e.x,e.y-30);ctx.fill();ctx.font='11px sans-serif';worldText(e.label,e.x+8,e.y+24);
  }else if(e.kind==='explore'){
    for(let i=0;i<12;i++){const a=i*TAU/12+t*.7,spread=r*(1-ratio*.55);star(e.x+Math.cos(a)*spread,e.y+Math.sin(a)*spread,4*ratio,e.color||'#f2e5a3',4,a);}
    circle(e.x,e.y,r*(1.15-ratio*.15),null,e.color||'#f2e5a3',3);ctx.font='bold 13px "Microsoft YaHei"';ctx.textAlign='center';ctx.fillStyle='#fff3cc';worldText(e.label||'探索完成',e.x,e.y-r-14);
  }else if(e.kind==='muzzle'){
    const x=e.x+Math.cos(e.angle)*24,y=e.y+Math.sin(e.angle)*24-10;star(x,y,r*ratio,e.floral?'#e6efd0':'#f6e6b2',e.floral?5:4,e.angle);
  }else if(e.kind==='hit'){
    const color=e.enemy?'#ff9878':e.counter?'#ffd367':'#fff0bd',span=Math.min(90,r*1.45);
    for(const side of [-1,1]){
      const x=e.x+side*span,y=e.y-5;
      line(x,y,x+side*(6+ratio*6),y-9,color,e.counter?3:2);
      if(e.critical&&!reducedMotion)star(x,y,6*ratio,color);
    }
  }
  else if(e.kind==='summon'){const spirit=petArt('spirit',3);if(spirit){const height=58*(1.15-ratio*.15),width=spirit.crop[2]/spirit.crop[3]*height;ctx.drawImage(spirit.image,...spirit.crop,e.x-width/2,e.y-height*.62,width,height);}else circle(e.x,e.y,r*(1.3-ratio*.3),null,'#e6d6a8',2);}
  else if(e.kind==='frost'){circle(e.x,e.y,r,'#c4e9e332','#d0eee479',1);for(let i=0;i<6;i++){const a=i*TAU/6+t*.15;line(e.x,e.y,e.x+Math.cos(a)*r*.75,e.y+Math.sin(a)*r*.75,'#dbf1e885',1);}star(e.x,e.y,15,'#e2f3e799',6);}
  else if(e.kind==='moon'){circle(e.x,e.y,r*(1.05-ratio*.05),'#e8dfaf1f','#efe7c692',2);star(e.x,e.y,r*.45,'#eee7c557',8,t*.4);circle(e.x,e.y,r*.6,null,'#ecedc754',1);}
  else if(e.kind==='lightning'){const endX=e.x2??e.x+25,endY=e.y2??e.y-50;ctx.strokeStyle='#f7f1c7';ctx.lineWidth=2.5;ctx.beginPath();ctx.moveTo(e.x,e.y);for(let i=1;i<6;i++)ctx.lineTo(e.x+(endX-e.x)*i/6+Math.sin(i*27+e.x)*11,e.y+(endY-e.y)*i/6+Math.cos(i*14)*9);ctx.lineTo(endX,endY);ctx.stroke();circle(endX,endY,6,'#f5edbf');}
  else if(e.kind==='heal'||e.kind==='revive'){
    const x=e.x-36,y=e.y-14-(reducedMotion?0:12*(1-ratio));
    for(const w of [7,4]){
      const color=w===7?'#1d5442':'#a3f4ae';
      line(x-6,y,x+6,y,color,w);line(x,y-6,x,y+6,color,w);
    }
  }
  else if(e.kind==='dash'){circle(e.x,e.y,r*(1.4-ratio*.5),null,'#e3e8bc',1.5);}
  else if(e.kind==='spawn'){circle(e.x,e.y,r*(1.7-ratio*.7),null,'#e7c89e',2);}
  else if(e.kind==='slash'){ctx.strokeStyle='#edf0c3';ctx.lineWidth=4*ratio;ctx.beginPath();ctx.arc(e.x,e.y,r,-.9,.9);ctx.stroke();}
  else{star(e.x,e.y,(r*.5+3)*(1.2-ratio*.4),e.color||'#f4eec7',5,e.x);}
  ctx.restore();}
function drawWeather(t){
  if(!state)return;
  // 降动效模式：彻底关闭漂浮粒子；流畅模式：统一减量。
  if(reducedMotion)return;
  const weights=seasonWeights(camera.x,camera.y);
  const w=viewport.w+140,h=viewport.h+140;
  const density=performanceMode?.55:1;
  // 跨区混合共享一份粒子上限：每个季节按自己的区域权重折算数量，
  // 权重之和恒为 1，所以交界处两个季节加起来仍是一季的量，不会再翻倍。
  let budget=Math.round((performanceMode?64:112)*density);
  // 场上还有敌方预警时压低天气透明度，让红圈永远是视觉上最亮的东西。
  const telegraphActive=(state.effects||[]).some(e=>e.enemy&&(e.kind==='telegraph'||e.kind==='slamWarning'||e.kind==='waveWarning'));
  const dim=telegraphActive?.55:1;
  ctx.save();
  for(const [n,region] of REGIONS.entries()){
    const weight=weights[n]||0;
    if(weight<.03)continue;
    const season=region.id;
    const base=season==='winter'?54:season==='summer'?34:30;
    const count=Math.max(0,Math.min(budget,Math.round(base*weight*density)));
    budget-=count;
    for(let i=0;i<count;i++){
      const seed=i*127.13+n*31.7;
      const alpha=(.13+(Math.sin(seed*.017+t*1.4)+1)*.12)*weight*dim;
      if(alpha<.02)continue;
      if(season==='spring'){
        // 春：樱花瓣，缓慢回旋飘落
        const x=((seed*1.7+t*20+Math.sin(t*.7+i)*14)%w)-70,y=((i*97.71+t*28)%h)-70;
        ctx.save();ctx.translate(x,y);ctx.rotate(t*.9+i);ctx.globalAlpha=alpha;
        ctx.fillStyle=i%3?'#f6d3cb':'#fde7df';
        ctx.beginPath();ctx.ellipse(0,0,4.2,1.7,.4,0,TAU);ctx.fill();
        ctx.restore();
      }else if(season==='summer'){
        // 夏：暖金流萤，呼吸式脉动
        const x=((seed*1.3+t*11+Math.sin(t*.9+i)*26)%w)-70,y=((i*73.31+t*9+Math.cos(t*1.1+i)*18)%h)-70;
        const pulse=.35+.65*Math.abs(Math.sin(t*1.8+i));
        ctx.globalAlpha=alpha*pulse;
        if(!performanceMode&&!reducedMotion){ctx.globalCompositeOperation='lighter';circle(x,y,7*pulse,'#ffe9a680');ctx.globalCompositeOperation='source-over';}
        circle(x,y,1.5+pulse*1.1,'#fff2bd');
      }else if(season==='autumn'){
        // 秋：绯橙枫叶，旋转翻飞
        const x=((seed*1.9+t*17+Math.sin(t*.8+i*1.7)*18)%w)-70,y=((i*109.13+t*24)%h)-70;
        ctx.save();ctx.translate(x,y);ctx.rotate(t*1.6+i*2);ctx.globalAlpha=alpha;
        ctx.fillStyle=i%2?'#e08a4f':'#c9613b';
        ctx.beginPath();ctx.moveTo(0,-5);ctx.quadraticCurveTo(4.6,-1.6,3,3.4);ctx.quadraticCurveTo(0,1.4,-3,3.4);ctx.quadraticCurveTo(-4.6,-1.6,0,-5);ctx.fill();
        ctx.strokeStyle='#ffd9a6aa';ctx.lineWidth=.7;ctx.beginPath();ctx.moveTo(0,-4);ctx.lineTo(0,3);ctx.stroke();
        ctx.restore();
      }else{
        // 冬：斜飘雪片
        const fall=(i*113.7+t*30)%h,x=(((seed*2.1+t*13)%w)+fall*.35)%w-40,y=fall-70;
        ctx.globalAlpha=alpha;
        if(performanceMode||reducedMotion)circle(x,y,1.4,'#f7fbf4');
        else{ctx.strokeStyle='#f7fbf4';ctx.lineWidth=1;ctx.beginPath();ctx.moveTo(x-2.4,y);ctx.lineTo(x+2.4,y);ctx.moveTo(x,y-2.4);ctx.lineTo(x,y+2.4);ctx.moveTo(x-1.7,y-1.7);ctx.lineTo(x+1.7,y+1.7);ctx.moveTo(x-1.7,y+1.7);ctx.lineTo(x+1.7,y-1.7);ctx.stroke();}
      }
    }
  }
  ctx.globalAlpha=1;ctx.restore();
}
function drawMinimap(){
  if(!state)return;
  const scale=effectiveScale();
  drawRouteMap(miniCtx,state,catalog,playerId,winterTrail?.mini||terrainCache,uiArt('camp'),{
    x:camera.x,y:camera.y,width:viewport.w/scale,height:viewport.h/scale
  });
}
function drawCursor(){
  // Hide the system cursor only while the hand-drawn cursor can actually render;
  // otherwise the pointer would vanish entirely (canvas cursor stays 'none' from CSS default).
  const ready=()=>{const image=assets.cursorNormalReady&&assets.cursorManifest?.normal;canvas.style.cursor=image?'none':'crosshair';};
  if(!mouseScreen||!state){ready();return;}
  if(!me()){ready();return;}
  const aiming=!!mouseWorld&&state.enemies.some(e=>e.hp>0&&Math.hypot(e.x-mouseWorld.x,e.y-mouseWorld.y)<(e.radius||15)+8);
  const image=assets[aiming?'cursor-aim':'cursor-normal'],info=assets.cursorManifest?.[aiming?'aim':'normal'];
  if(!image||!info){canvas.style.cursor='crosshair';return;}
  canvas.style.cursor='none';
  const targetH=aiming?44:34,scale=targetH/info.h;
  ctx.drawImage(image,mouseScreen.x-info.hotX*scale,mouseScreen.y-info.hotY*scale,info.w*scale,info.h*scale);
}
function bufferAction(type,slot=null){bufferedAction={type,slot,expiresAt:performance.now()+180};}
// One buffered press expires after 180ms; the frame loop fires it the moment the
// cooldown clears (or drops it while paused / a modal is open).
function consumeBufferedAction(now){
  if(!bufferedAction)return;
  if(now>bufferedAction.expiresAt){bufferedAction=null;return;}
  if(!state||state.status!=='playing'||state.paused||document.hidden||room?.status!=='playing'||anyGameplayBlockingModalOpen())return clearBufferedAction();
  const own=me();
  if(!own||own.dead)return clearBufferedAction();
  const pending=bufferedAction;
  if(pending.type==='dash'){
    if((own.dashCd||0)>.05)return;
    bufferedAction=null;inputDash=true;sendInput(true);return;
  }
  if(pending.type==='ability'){
    if(abilityCooldown(own,pending.slot)>.05)return;
    bufferedAction=null;useAbility(pending.slot,true);
  }
}
// 花医 / 风伴 施法特效：脚下法阵 + 花瓣波纹 / 旋风羽刃环
function drawHeroCastPulses(t,dt){
  if(!state||reducedMotion||!heroCastPulses.size)return;
  const now=performance.now();
  for(const [id,pulse] of heroCastPulses){
    const left=pulse.until-now;
    if(left<=0){heroCastPulses.delete(id);continue;}
    const hero=state.players.find(p=>p.id===id);
    if(!hero||hero.dead)continue;
    const pos=position(hero,dt);
    if(!inView(pos.x,pos.y,140))continue;
    const total=pulse.slot==='auto'?650:900,k=clamp(1-left/total,0,1),fade=clamp(left/420,0,1);
    ctx.save();ctx.globalAlpha=fade;
    if(pulse.character==='bloom'){
      const radius=24+k*16;
      for(let i=0;i<5;i++){
        const a=t*.8+i*TAU/5;
        ellipse(pos.x+Math.cos(a)*radius,pos.y+8+Math.sin(a)*radius*.4,4,2.3,'#ffaed1');
      }
    }else if(pulse.character==='gale'){
      const radius=20+k*28,blades=performanceMode?6:10;
      ctx.save();ctx.translate(pos.x,pos.y+8);
      ctx.strokeStyle='#bff3ea';ctx.lineWidth=2;ctx.beginPath();ctx.arc(0,0,radius,0,TAU);ctx.stroke();
      ctx.strokeStyle='#a5e6dc77';ctx.lineWidth=1;ctx.beginPath();ctx.ellipse(0,0,radius*.78,radius*.32,0,0,TAU);ctx.stroke();
      for(let i=0;i<blades;i++){
        const flap=.6+.4*Math.sin(t*6+i);
        ctx.save();ctx.rotate(t*3.4+i*TAU/blades);ctx.translate(radius,0);ctx.rotate(-.5);
        ctx.fillStyle=i%2?'#e4fdf8':'#a9efe3';
        ctx.beginPath();ctx.moveTo(0,-4*flap);ctx.lineTo(11,0);ctx.lineTo(0,4*flap);ctx.closePath();ctx.fill();
        ctx.restore();
      }
      if(!performanceMode&&!reducedMotion){ctx.globalAlpha=fade*.5;ctx.strokeStyle='#d9fbf4';ctx.lineWidth=1.6;ctx.beginPath();ctx.arc(0,0,radius+12+Math.sin(t*5)*3,-.9+k*3.6,.9+k*3.6);ctx.stroke();}
      ctx.restore();
    }
    ctx.restore();ctx.globalAlpha=1;
  }
}
// Petal light travels between the two ends, always below the actors.
function drawComboBeams(t){
  for(const b of state.comboBeams||[]){
    const dx=b.toX-b.fromX,dy=b.toY-b.fromY,len=Math.hypot(dx,dy);
    if(!Number.isFinite(len)||len<24)continue;
    const arch=Math.min(85,len*.22),mx=b.fromX+dx/2,my=b.fromY+dy/2-arch;
    ctx.save();ctx.lineCap='round';ctx.globalAlpha=clamp((b.until-state.elapsed)/.32,0,1);
    ctx.beginPath();ctx.moveTo(b.fromX,b.fromY);ctx.quadraticCurveTo(mx,my,b.toX,b.toY);
    ctx.lineWidth=5;ctx.strokeStyle='#244742a8';ctx.stroke();
    ctx.lineWidth=2.2;ctx.strokeStyle='#fcd59d';ctx.stroke();
    const f=(reducedMotion||performanceMode) ? .5 : .5+.19*Math.sin(t*4);
    const x=b.fromX+f*dx,y=b.fromY+f*dy-2*f*(1-f)*arch;
    star(x,y,9,'#ffe3a8',4,0);diamond(x,y,3,'#fff8e1');
    ctx.restore();
  }
}
// Canvas uses CSS pixels after the DPR transform. Only measure HUD geometry on layout changes.
const hudObstacles=[...document.querySelectorAll('.hud-left-stack,.hud-center-stack,.run-stats,.director-bar,.dev-debug-bar,.skill-area,.minimap-wrap,.controls-hint,#joystick,.touch-actions,#pause-banner,#season-banner,#combo-banner,#game-notice')];
let hudRects=[],bossSlotsFull=false,fightingBoss=false;
const edgeRects=[];
function measureHud(){
  hudRects=hudObstacles.map(node=>node.getBoundingClientRect()).filter(r=>r.width&&r.height);
  syncToastSafeArea();
}
const hudObserver=new ResizeObserver(measureHud);
for(const node of hudObstacles)hudObserver.observe(node);
window.addEventListener('resize',measureHud);
function overlapsHud(left,top,right,bottom){
  for(const r of hudRects)if(left<r.right+8&&right>r.left-8&&top<r.bottom+8&&bottom>r.top-8)return true;
  return false;
}
const dangerLayers=[];
const combatText=[],timerShots=[];
let timerLabel=null;
function reserveCombatText(x,y,w,h,commit=true){
  const s=effectiveScale(),sx=(x-camera.x)*s+viewport.w/2,sy=(y-camera.y)*s+viewport.h/2;
  if(sx<w*s||sy<h*s||sx>viewport.w-w*s||sy>viewport.h-h*s||overlapsHud(sx-w*s,sy-h*s,sx+w*s,sy+h*s))return false;
  if(liveNames.some(q=>q.l<sx+w*s+3&&q.r>sx-w*s-3&&q.t<sy+h*s+3&&q.b>sy-h*s-3))return false;
  for(const b of combatText)if(Math.abs(x-b.x)<w+b.w+4&&Math.abs(y-b.y)<h+b.h+4)return false;
  for(const e of renderEntities){
    const pos=position(e,0),r=e.radius||18;
    if(e.character){
      if(Math.abs(x-pos.x)<w+Math.max(35,e.name.length*6)&&y+h>pos.y-114&&y-h<pos.y+20)return false;
    }else{
      const base=pos.y-(e.airborne?Math.sin(Math.min(1,e.airTime/1.4)*Math.PI)*130+35:0);
      if(Math.abs(x-pos.x)<w+r*1.15&&y+h>base-r*1.65-10&&y-h<base+r)return false;
    }
  }
  if(commit)combatText.push({x,y,w,h});
  return true;
}
function markerVisible(x,y){
  return x>30&&x<viewport.w-30&&y>42&&y<viewport.h-30&&!overlapsHud(x-15,y-28,x+15,y+16);
}
// Start on the ray to the target, then slide along either adjoining edge until
// the full icon and both lines fit. Earlier arrows reserve their own space.
function edgeSlot(sx,sy,half){
  const cx=viewport.w/2,cy=viewport.h/2,dx=sx-cx,dy=sy-cy;
  const w=cx-half-12,h=cy-64;
  if(w<=0||h<=0)return null;
  const k=Math.min(w/Math.max(.01,Math.abs(dx)),h/Math.max(.01,Math.abs(dy)));
  const x=cx+dx*k,y=cy+dy*k;
  let best=null,score=Infinity;
  function tryAt(px,py){
    const d=(px-x)**2+(py-y)**2;
    if(d>=score)return;
    const left=px-half,right=px+half,top=py-32,bottom=py+53;
    if(overlapsHud(left,top,right,bottom))return;
    for(const r of edgeRects)if(left<r.right+9&&right>r.left-9&&top<r.bottom+9&&bottom>r.top-9)return;
    score=d;best={px,py,left,top,right,bottom};
  }
  tryAt(x,y);
  if(!best){
    const side=cx+(dx<0?-w:w),edge=cy+(dy<0?-h:h);
    for(let i=0;i<=2*Math.max(w,h)&&i*i<=score;i+=20){
      if(y+i<=cy+h)tryAt(side,y+i);
      if(i&&y-i>=cy-h)tryAt(side,y-i);
      if(x+i<=cx+w)tryAt(x+i,edge);
      if(i&&x-i>=cx-w)tryAt(x-i,edge);
    }
  }
  if(best)edgeRects.push(best);
  return best;
}
function drawEdgeArrow(sx,sy,{color,label,sub='',icon}){
  if(markerVisible(sx,sy))return;
  ctx.save();ctx.font='bold 12px "Microsoft YaHei",sans-serif';
  const labelWidth=ctx.measureText(label).width;
  ctx.font='11px "Microsoft YaHei",sans-serif';
  const width=Math.min(176,Math.max(42,labelWidth,ctx.measureText(sub).width));
  ctx.restore();
  const slot=edgeSlot(sx,sy,width/2+5);
  if(!slot){
    if(icon==='friend')compactFriend(ctx,sx,sy,label,viewport,hudRects,overlapsHud,edgeRects);
    return;
  }
  const {px,py}=slot,angle=Math.atan2(sy-viewport.h/2,sx-viewport.w/2);
  ctx.save();ctx.translate(px,py);
  ctx.globalAlpha=.92;ctx.fillStyle=color;ctx.rotate(angle);
  ctx.beginPath();ctx.moveTo(16,0);ctx.lineTo(-8,-8);ctx.lineTo(-2,0);ctx.lineTo(-8,8);ctx.closePath();ctx.fill();
  ctx.rotate(-angle);
  if(icon==='crown'){
    ctx.globalAlpha=1;ctx.fillStyle=color;
    ctx.beginPath();ctx.moveTo(-8,-15);ctx.lineTo(-4,-22);ctx.lineTo(0,-15);ctx.lineTo(4,-22);ctx.lineTo(8,-15);ctx.lineTo(6,-10);ctx.lineTo(-6,-10);ctx.closePath();ctx.fill();
  }else if(icon==='camp'){
    ctx.globalAlpha=1;ctx.fillStyle=color;
    ctx.beginPath();ctx.moveTo(0,-23);ctx.lineTo(10,-11);ctx.lineTo(-10,-11);ctx.closePath();ctx.fill();
    ctx.fillRect(-1.6,-12,3.2,6);
  }else if(icon==='lantern'){
    ctx.save();ctx.translate(0,-17);
    ctx.globalAlpha=.3;ctx.fillStyle='#ffd98a';circle(0,0,13,'#ffd98a55');
    ctx.globalAlpha=1;ctx.fillStyle='#ffd98a';ctx.fillRect(-5,-6,10,12);
    ctx.strokeStyle=color;ctx.lineWidth=1.3;ctx.strokeRect(-5,-6,10,12);
    ctx.beginPath();ctx.moveTo(-7,-6);ctx.lineTo(7,-6);ctx.moveTo(-4,6);ctx.lineTo(4,6);ctx.stroke();
    ctx.restore();
  }
  ctx.globalAlpha=.98;ctx.textAlign='center';ctx.textBaseline='alphabetic';
  ctx.lineWidth=3;ctx.strokeStyle='#17130de6';ctx.lineJoin='round';
  ctx.font='bold 12px "Microsoft YaHei",sans-serif';ctx.strokeText(label,0,31,width);ctx.fillStyle='#fdf6de';ctx.fillText(label,0,31,width);
  if(sub){ctx.font='11px "Microsoft YaHei",sans-serif';ctx.strokeText(sub,0,46,width);ctx.fillStyle=color;ctx.fillText(sub,0,46,width);}
  ctx.restore();
}
function drawOffscreenFriends(){
  for(const player of state.players){
    if(player.id===playerId||player.dead&&state.status==='playing'&&me()&&!me().dead)continue;
    const x=(player.x-camera.x)*effectiveScale()+viewport.w/2,y=(player.y-camera.y)*effectiveScale()+viewport.h/2;
    drawEdgeArrow(x,y,{icon:'friend',label:player.dead?'队友倒地 · 救援':player.name,color:player.dead?'#ffac8c':'#f0e7cb'});
  }
}
function drawEdgeArrows(plans){
  edgeRects.length=0;
  const own=me();if(!own||own.dead||state.status!=='playing')return;
  const scale=effectiveScale(),sx=x=>(x-camera.x)*scale+viewport.w/2,sy=y=>(y-camera.y)*scale+viewport.h/2;
  // Reserve the first slot for rescue before drawing boss and camp hints.
  for(const ally of state.players){
    if(ally.id!==playerId&&ally.dead)rescueGuide(ctx,own,ally,viewport,camera,scale,hudRects,overlapsHud,edgeRects,plans?.get(ally.id));
  }
  const distance=e=>Math.hypot(e.x-own.x,e.y-own.y);
  const wave=e=>state.bossLog.find(b=>b.id===e.id)?.wave;
  const bosses=state.enemies.filter(e=>e.hp>0&&(e.kind==='boss'||e.kind==='mini'));
  bosses.sort((a,b)=>Number(!!wave(b))-Number(!!wave(a))||distance(a)-distance(b));
  let marked=0;
  for(const boss of bosses){
    if(markerVisible(sx(boss.x),sy(boss.y)))continue;
    const number=wave(boss),type=number?`流程 ${number}`:boss.isShowcaseBoss?'演示':boss.fieldBoss?'野外':'守卫';
    drawEdgeArrow(sx(boss.x),sy(boss.y),{color:number?'#ff9788':'#f5cd86',icon:'crown',
      label:`${type} · ${boss.bossName.replace(/^野外首领 · /,'')}`,sub:`${Math.round(distance(boss)/10)} m · ${seasons[boss.season].name}属性`});
    if(++marked===2)break;
  }
  if(own.inCamp)return;
  const lowHp=own.hp<own.maxHp*.4;
  const canBuy=catalog.slots.some(slot=>!own.runGear[slot.id]&&own.gold>=slot.price);
  const wrongGear=own.affinities[regionAt(own.x,own.y).id].bossAttack<1&&Object.keys(own.runGear).length>0;
  if((lowHp||canBuy||wrongGear)&&!inView(CAMP.x,CAMP.y,-52)){
    drawEdgeArrow(sx(CAMP.x),sy(CAMP.y),{color:'#8fe2d0',icon:'camp',label:lowHp?'回营补给':'中央营地',sub:`${Math.round(distance(CAMP)/10)} m · ${tradeKey()} 商店`});
  }
  // Monuments are optional. Leave the perimeter to live bosses and rescue cues.
  if(lowHp||bosses.length||state.players.some(p=>p.dead))return;
  let nearest=null,range=Infinity;
  for(const site of catalog.explorationSites){
    const status=state.monuments.find(item=>item.id===site.id);
    if(status?.active||status?.cooldown)continue;
    const d=distance(site);if(d<range){range=d;nearest=site;}
  }
  if(nearest&&!inView(nearest.x,nearest.y,0))drawEdgeArrow(sx(nearest.x),sy(nearest.y),{
    color:'#f2c46b',icon:'lantern',label:nearest.name,sub:`${Math.round(range/10)} m · 可选`
  });
}
// 开发者：碰撞体 / 预警圈轮廓 + 角标性能计数
function drawDevOverlay(){
  if(!devOverlay||!state)return;
  ctx.save();ctx.lineWidth=1.4;
  for(const player of state.players){
    ctx.strokeStyle=player.id===playerId?'#7ce0ff':'#9fd8ff';
    ctx.globalAlpha=.9;ctx.beginPath();ctx.arc(player.x,player.y,player.radius||16,0,TAU);ctx.stroke();
  }
  ctx.strokeStyle='#ff9d86';ctx.globalAlpha=.8;
  for(const enemy of state.enemies){if(!inView(enemy.x,enemy.y,60))continue;ctx.beginPath();ctx.arc(enemy.x,enemy.y,enemy.radius||15,0,TAU);ctx.stroke();}
  ctx.strokeStyle='#8ce8c0';
  for(const projectile of state.projectiles||[]){if(!inView(projectile.x,projectile.y,60))continue;ctx.beginPath();ctx.arc(projectile.x,projectile.y,projectile.radius||4,0,TAU);ctx.stroke();}
  ctx.strokeStyle='#ffd76a';
  for(const effect of state.effects||[]){
    if(!effect.radius||!inView(effect.x,effect.y,80))continue;
    if(!['telegraph','slamWarning','waveWarning','shockwave','poisonPool','frost','moon'].includes(effect.kind))continue;
    ctx.beginPath();ctx.arc(effect.x,effect.y,effect.radius,0,TAU);ctx.stroke();
  }
  ctx.restore();
}
function drawDevStats(){
  if(!devOverlay||!state)return;
  const lines=[
    `实体 · 敌 ${state.enemies.length} / 宠 ${(state.pets||[]).length} / 弹 ${state.projectiles.length}`,
    `缩放 ×${effectiveScale().toFixed(2)} · FPS ${fps}`,
    `${performanceMode?'流畅模式':'精细模式'} · ${state.paused?'已暂停':'运行中'}`,
  ];
  ctx.save();
  ctx.font='11px ui-monospace,Consolas,monospace';ctx.textAlign='left';ctx.textBaseline='alphabetic';
  const width=Math.max(...lines.map(line=>ctx.measureText(line).width))+18;
  const x=14,y=viewport.h-92;
  ctx.fillStyle='#0d1512cc';ctx.fillRect(x-6,y-16,width,lines.length*15+10);
  ctx.strokeStyle='#7ce0ff55';ctx.lineWidth=1;ctx.strokeRect(x-6,y-16,width,lines.length*15+10);
  ctx.fillStyle='#bdf3ff';
  lines.forEach((line,index)=>ctx.fillText(line,x,y+index*15));
  ctx.restore();
}
function frame(now){requestAnimationFrame(frame);const frameStarted=performance.now(),frameInterval=now-previousFrame;
  if(!actorsReady&&now<actorDeadline){previousFrame=now;return;}
  if(document.hidden&&!new URLSearchParams(location.search).has('forcepaint')){previousFrame=now;return;}presentationOptions.performanceMode=performanceMode;setFxOptions({performanceMode,reducedMotion});frameInput=movementInput();
  if(state&&!document.hidden){frameCount++;if(now-fpsSince>=1000){fps=Math.round(frameCount*1000/(now-fpsSince));frameCount=0;fpsSince=now;$('fps-label').textContent=`${fps} FPS · ${performanceMode?'流畅':'精细'}`;
    if(qualityMode==='auto'){lowFrames=fps<45?lowFrames+1:0;highFrames=fps>55?highFrames+1:0;const nextMode=adaptiveQuality.update(fps,performanceMode,now);if(nextMode!==performanceMode){performanceMode=nextMode;resize();lowFrames=0;highFrames=0;}}
    // Performance mode must NOT dispose postfx: the visible canvas is owned by
    // WebGL now, so removing the compositor would leave nothing presenting the
    // frame (permanent black screen with UI only). Switch it to passthrough
    // instead — one composite draw, no bloom/grade passes.
    if(postfx)postfx.setPassthrough(performanceMode||reducedMotion);
  }}else{frameCount=0;fpsSince=now;}
const dt=Math.min(.05,(now-previousFrame)/1000);previousFrame=now;userZoom+=(targetZoom-userZoom)*Math.min(1,dt*12);if(!state||$('game-screen').classList.contains('hidden'))return;const t=now/1000,own=me()||state.players[0];if(!own)return;const view=position(own,dt);if(!sceneReady){camera.x=view.x;camera.y=view.y;}camera.x+=(view.x-camera.x)*(1-Math.exp(-dt*18));camera.y+=(view.y-camera.y)*(1-Math.exp(-dt*18));const viewScale=effectiveScale(),halfW=viewport.w/viewScale/2,halfH=viewport.h/viewScale/2;camera.x=halfW>=state.world.width/2?state.world.width/2:clamp(camera.x,halfW,state.world.width-halfW);camera.y=halfH>=state.world.height/2?state.world.height/2:clamp(camera.y,halfH,state.world.height-halfH);
  if(pointerTracking)mouseWorld=worldFromPointer();consumeBufferedAction(now);
  ctx.setTransform(viewport.dpr,0,0,viewport.dpr,0,0);ctx.fillStyle=seasonFor().shadow;ctx.fillRect(0,0,viewport.w,viewport.h);ctx.save();const shakeOffset=cameraShake.offset(dt),shakeOn=screenShake&&!reducedMotion;ctx.translate(viewport.w/2+(shakeOn?shakeOffset.x:0),viewport.h/2+(shakeOn?shakeOffset.y:0));ctx.scale(viewScale,viewScale);ctx.translate(-camera.x,-camera.y);
  // MotionWorld caches a sample per frame. Fade props at the same positions
  // used to paint players, even while a remote snapshot is ahead of them.
  const playerPositions=state.players.map(p=>position(p,dt));
  drawCachedWorld(playerPositions);drawInkStains(ctx,now);drawAfterglows(ctx,now);if(inView(CAMP.x,CAMP.y,240))drawCampProps(playerPositions,t);drawArena();
  drawExplorationSites(playerPositions);
  shadeSnowBehindPlayers(playerPositions);
  for(const p of state.pickups)drawPickup(p,t);
  // Ground skills first, then the enemy contour. Only actors and live enemy
  // projectiles outrank the warning; the label pass avoids faces and nametags.
  let nextWarning=null;
  for(const e of state.effects)if(!isDanger(e))drawEffect(e,reducedMotion?0:t);
  drawHeroCastPulses(t,dt);
  drawComboBeams(t);
  addProjectileTrail(state.projectiles,dt,now,projectileTrailColor);
  if(!reducedMotion&&!performanceMode)drawProjectileTrails(ctx,now);
  for(const p of state.projectiles)if(!p.enemy)drawProjectile(p,t,dt);
  if(reducedMotion){particles.length=0;deathGhosts.length=0;bursts.clear();}
  else{
    drawDeathGhosts(t);
  for(let i=particles.length-1;i>=0;i--){const p=particles[i];p.life-=dt;if(p.life<=0){particles.splice(i,1);continue;}if(p.attract){const ax=p.attract.x-p.x,ay=p.attract.y-p.y,d=Math.hypot(ax,ay)||1;p.vx+=ax/d*260*dt;p.vy+=ay/d*260*dt;}p.x+=p.vx*dt;p.y+=p.vy*dt;p.vy+=p.attract?0:p.ink?-6*dt:28*dt;ctx.globalAlpha=p.life/p.max;if(p.streak){ctx.beginPath();ctx.moveTo(p.x,p.y);ctx.lineTo(p.x-p.vx*.035,p.y-p.vy*.035);ctx.strokeStyle=p.color;ctx.lineWidth=p.r;ctx.lineCap='round';ctx.stroke();}else if(p.petal){ctx.save();ctx.translate(p.x,p.y);ctx.rotate((p.spin||0)+(1-p.life/p.max)*1.2);ctx.beginPath();ctx.ellipse(0,0,p.r*1.55,p.r*.6,0,0,TAU);ctx.fillStyle=p.color;ctx.fill();ctx.restore();}
else circle(p.x,p.y,p.r*(p.ink?1:p.life/p.max),p.color);}ctx.globalAlpha=1;drawShards(ctx,dt);bursts.draw(ctx,dt,{critFlare:performanceMode||reducedMotion?null:drawCritFlare});
  }
  const warningAge=warningAgeMs(now)/1000;
  dangerLayers.length=0;
  for(const raw of state.effects){
    if(!isDanger(raw)||raw.ttl<=warningAge)continue;
    const e=warningAge>0?{...raw,ttl:raw.ttl-warningAge}:raw;
    queueDanger(dangerLayers,e);
    if(e.kind!=='chargeRoute'&&e.enemy&&(inView(e.x,e.y,0)||Number.isFinite(e.x2)&&inView((e.x+e.x2)/2,(e.y+e.y2)/2,0))&&(!nextWarning||e.ttl<nextWarning.ttl||
      e.ttl===nextWarning.ttl&&Math.hypot(e.x-own.x,e.y-own.y)<Math.hypot(nextWarning.x-own.x,nextWarning.y-own.y)))nextWarning=e;
  }
  for(const e of dangerLayers)drawDangerTelegraph(ctx,e,t,presentationOptions);
  renderEntities.length=0;
  for(const e of state.enemies)if(inView(e.x,e.y,180))renderEntities.push(e);
  for(const p of state.pets||[])if(p.hp>0&&inView(p.x,p.y,120))renderEntities.push(p);
  renderEntities.sort((a,b)=>a.y-b.y);
  for(const e of renderEntities)e.ownerId?drawPet(e,t,dt):drawEnemyReactive(e,t,dt);
  liveNames.length=0;
  reserveRescueLabels();
  for(const p of state.players){drawPlayer(p,t,dt);renderEntities.push(p);}
  timerShots.length=0;
  for(const p of state.projectiles)if(p.enemy)drawProjectile(p,t,dt,nextWarning?timerShots:null);
  drawDevOverlay();
  combatText.length=0;
  if(nextWarning){
    // The route chip may already be visible before the HUD resize observer
    // runs. Reserve it for the warning only; keep edge-marker layout intact.
    const chip=$('path-status')?.getBoundingClientRect();
    timerLabel=drawDangerTimer(ctx,nextWarning,(x,y,w,h)=>{
      if(chip?.width&&chip.height){
        const sx=(x-camera.x)*viewScale+viewport.w/2,sy=(y-camera.y)*viewScale+viewport.h/2;
        if(sx-w*viewScale<chip.right+4&&sx+w*viewScale>chip.left-4&&
           sy-h*viewScale<chip.bottom+4&&sy+h*viewScale>chip.top-4)return false;
      }
      return reserveCombatText(x,y,w,h,false);
    },timerShots,timerLabel);
    if(timerLabel)combatText.push(timerLabel);
  }else timerLabel=null;
  damageNumbers.draw(ctx,dt,presentationOptions);ctx.globalAlpha=1;
  ctx.restore();drawWeather(t);drawEdgeArrows(rescuePlans);drawOffscreenFriends();drawDevStats();damageFlash=Math.max(0,damageFlash-dt);ambientFlash=Math.max(0,ambientFlash-dt*.55);if(ambientFlash>0&&!reducedMotion){const pulse=ambientFlash*(0.82+.18*Math.sin(t*6));const g=ctx.createRadialGradient(viewport.w/2,viewport.h/2,Math.min(viewport.w,viewport.h)*.32,viewport.w/2,viewport.h/2,Math.max(viewport.w,viewport.h)*.72);g.addColorStop(0,'rgba(255,214,150,0)');g.addColorStop(1,`rgba(255,214,150,${(pulse*.22).toFixed(3)})`);ctx.fillStyle=g;ctx.fillRect(0,0,viewport.w,viewport.h);}if(damageFlash>0){ctx.fillStyle=`rgba(135,54,40,${damageFlash*.28})`;ctx.fillRect(0,0,viewport.w,viewport.h);}syncMainSlot();if(now-lastSnapshotAt>2200&&online&&state.status==='playing'){$('pause-banner').textContent='等待同步…';show('pause-banner');}if(now-lastMinimap>=100){drawMinimap();lastMinimap=now;}drawCursor();frameStats.add(frameInterval,performance.now()-frameStarted);
  // Post-processing: upload the finished 2D frame (fxSurface) through WebGL and
  // present bloom + ink-wash graded output on the visible canvas.
  if(postfx&&fxSurface){try{fxSurfaceCtx.setTransform(viewport.dpr,0,0,viewport.dpr,0,0);postfx.process(t,fxSurface);}catch(e){console.warn('[postfx] process failed:',e);}}
  if(!sceneReady){
    clearTimeout(arrivalTimer);
    arrival.hidden=true;
    sceneReady=true;
  }
  if(interpolated.size>900){const ids=new Set([...state.players,...state.enemies].map(e=>e.id));for(const id of interpolated.keys())if(!ids.has(id))interpolated.delete(id);}
}
const invitedRoom=new URLSearchParams(location.search).get('room');if(invitedRoom)$('room-code').value=invitedRoom.toUpperCase().slice(0,8);
$('sound-btn').textContent=soundOn?'♫':'♪';$('sound-btn').style.opacity=soundOn?'1':'.4';renderBindings();renderMusicSettings();renderMenu();connect();requestAnimationFrame(frame);

/* ==== 顶栏返回：回到出发营地（仅桌面端显示） ==== */
const backBtn = $('back-launcher');
if (backBtn) {
  if (window.seasonsDesktop?.backToLauncher) backBtn.onclick = () => window.seasonsDesktop.backToLauncher();
  else backBtn.classList.add('hidden');
}
