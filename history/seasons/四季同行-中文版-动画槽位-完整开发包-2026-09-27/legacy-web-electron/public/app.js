import {TerrainTiles,AdaptiveQuality,FrameStats} from './render-cache.js';
import {drawHeroSprite as drawHeroSpriteBase,drawEnemyGround,drawDangerTelegraph,drawCampAtmosphere,heroPose,createHeroAnimationState,createHeroDashAnimationState,heroAttackFxKey} from './presentation.js';
import {loadRedrawnArt,heroArt,heroActionArt,explorationArt,drawMonsterArt,drawPetArt,campArt,uiArt,petArt,horizontalFacingScale} from './sprite-art.js';
import {CombatAudio,sampledCombatCue} from './combat-audio.js';
import {StateDecoder} from './state-codec.js';
import {iconMarkup} from './choice-icons.js';
import {choiceSessionSignature} from './choice-state.js';
import {WORLD,CAMP,REGIONS,WORLD_DECORATIONS,regionAt,mixedSeason,seasonWeights,mixColor,inCamp} from './world.js';
import {MotionWorld} from './motion.js';
import {createMusic} from './music.js';
import {readGamepadFrame,GAMEPAD_BUTTONS,abilityInputLabel,choiceFrameInput,menuNavigationDirection,modalNavigationDirection,moveMenuSelection,selectButtonAction} from './gamepad-input.js';
const $ = id => document.getElementById(id);
const htmlValues=new Map();function setHTML(id,value){if(htmlValues.get(id)!==value){$(id).innerHTML=value;htmlValues.set(id,value);}}
const textEncoder=new TextEncoder();
const TAU = Math.PI * 2;
const clamp = (n, lo, hi) => Math.max(lo, Math.min(hi, n));
const safeText = value => String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const storage = { get(k) { try { return localStorage.getItem(k); } catch { return null; } }, set(k,v) { try { localStorage.setItem(k,v); } catch {} }, remove(k) { try { localStorage.removeItem(k); } catch {} } };
const seasons = {
  spring: { name:'春', english:'SPRING', symbol:'✿', description:'万物初醒，林间暗潮涌动。', ground:'#7d9362', grass:'#617d52', light:'#a1ac7a', path:'#a1a984', shadow:'#4c634a', accent:'#dfb6ac', names:['芽语林径','花雨幽庭','青苔遗迹','古樱之心'] },
  summer: { name:'夏', english:'SUMMER', symbol:'☀', description:'流萤照岸，赤焰深处藏着试炼。', ground:'#ab975d', grass:'#899053', light:'#c9b274', path:'#cbb482', shadow:'#786d45', accent:'#eda767', names:['流萤浅滩','烈日沙洲','熔火神庙','赤焰王座'] },
  autumn: { name:'秋', english:'AUTUMN', symbol:'❧', description:'金叶落尽，暮色中的誓言待你唤醒。', ground:'#9c7d56', grass:'#7f754e', light:'#b49364', path:'#bb9c71', shadow:'#6d5d43', accent:'#e6aa5f', names:['金叶旧路','南瓜夜市','暮色墓园','丰收祭坛'] },
  winter: { name:'冬', english:'WINTER', symbol:'❄', description:'穿越漫长雪夜，在寒风中彼此守望。', ground:'#b7c9c6', grass:'#90aba6', light:'#d2dcd3', path:'#c5d3cc', shadow:'#788f8d', accent:'#e2f2e4', names:['初雪松林','冰镜湖畔','长夜古堡','永冬之巅'] }
};
const skillIcons = {flower:'✿',shadowOrb:'🏹',bat:'♠',blade:'刃', star:'✦', wind:'〰', orbit:'◈', moon:'☾', lightning:'ϟ', frost:'❄', power:'✧', vitality:'♥', speed:'➶', haste:'⌁', heal:'✚' };
let catalog = { stages:[{id:0,name:'四季交汇之地',season:'spring',duration:720}], skills:[], difficulties:[{id:'beginner',name:'初露',description:'敌人伤害降低 · 适合初次冒险'},{id:'normal',name:'逐风',description:'标准挑战 · 推荐选择'},{id:'hard',name:'逆旅',description:'更强敌潮 · 更丰厚奖励'}] };
let profile = { name:'旅人',coins:0,level:1,unlockedStage:0 }, selectedSeason='spring', selectedStage=0, difficulty='normal', character=['shade','bloom','gale','blade'].includes(storage.get('seasons-character'))?storage.get('seasons-character'):'shade';
let socket, playerId, room=null, state=null, online=false, connectionAttempt=0, reconnectTimer, pendingSolo=false, pendingAction=false, token=storage.get('seasons-token'), publicUrl='', choiceSignature='', choosing=false, lastNotice='', noticeUntil=0, lastHud=0, lastSnapshotAt=0;
let music, musicOn=storage.get('seasons-music')!=='off', musicVolume=Number(storage.get('seasons-music-volume')??35)/100;
if(!Number.isFinite(musicVolume))musicVolume=.35;musicVolume=clamp(musicVolume,0,1);
let combatAudio,soundVolume=clamp(Number(storage.get('seasons-sound-volume')??60)/100||0,0,1),bestiarySeason='spring';
let audioContext, soundOn=storage.get('seasons-sound')!=='off', lastTone=0, damageFlash=0, shake=0, inputDash=false, joystickInput={x:0,y:0}, gamepadMove={x:0,y:0}, gamepadAimVector=null, lastGamepadFrame=null;
let gamepadButtons=new Set(), gamepadStatus='未连接手柄', gamepadConnected=false, lastGamepadButtonDiagnostic='';
const keys = new Set(), interpolated = new Map(), particles=[], floatingTexts=[];
let mouseWorld=null, mouseScreen=null;
const canvas=$('game-canvas'),miniCtx=$('minimap').getContext('2d');let ctx=canvas.getContext('2d');
let terrainCache=null,terrainKey='',buildingTerrain=false,terrainBounds=null,groundTexture=null,terrainTiles=null,lastMinimap=0,frameCount=0,fpsSince=performance.now(),fps=0,lowFrames=0,highFrames=0,performanceMode=false;
const adaptiveQuality=new AdaptiveQuality(),frameStats=new FrameStats(),renderEntities=[];
let frameInput={x:0,y:0};
let reducedMotion=storage.get('seasons-reduced-motion')==='on'||(storage.get('seasons-reduced-motion')===null&&matchMedia('(prefers-reduced-motion: reduce)').matches),screenShake=storage.get('seasons-screen-shake')!=='off';
const presentationOptions={reducedMotion,performanceMode:false};
loadRedrawnArt();
Object.defineProperty(globalThis,'seasonsPerformance',{value:{snapshot:()=>({...frameStats.snapshot(),terrain:terrainTiles?.stats(),entities:state?{enemies:state.enemies.length,projectiles:state.projectiles.length,pets:state.pets?.length||0}:null,quality:performanceMode?'performance':'full',music:music?.trackId})}});
let qualityMode=storage.get('seasons-quality')||'auto';if(!['auto','full','performance'].includes(qualityMode))qualityMode='auto';performanceMode=qualityMode==='performance';
let viewport={w:innerWidth,h:innerHeight,dpr:1,scale:1}, camera={x:CAMP.x,y:CAMP.y}, previousFrame=performance.now();
const motion=new MotionWorld();const assets={};const seenEffects=new Set();
let pauseIntent=null, restSignature='', lastResult=null, continuing=false;
let inputSeq=0,lastInputAt=0,congestionSince=0,networkRtt=null,networkBytes=0,networkBytesAt=performance.now(),networkKbps=0;
const defaultBindings={up:'KeyW',down:'KeyS',left:'KeyA',right:'KeyD',dash:'Space',ability:'KeyQ',secondary:'KeyE',utility:'KeyR',signal:'KeyG',pause:'Escape'};
const bindingNames={up:'向上移动',down:'向下移动',left:'向左移动',right:'向右移动',dash:'闪避',ability:'主技能',secondary:'第二技能',utility:'辅助技能',signal:'集合标记',pause:'暂停 / 继续'};
const abilityBindings={primary:'ability',secondary:'secondary',utility:'utility'};
const abilityTouchIds={primary:'touch-ability',secondary:'touch-secondary',utility:'touch-utility'};
let bindings={...defaultBindings}, listeningFor=null;
function allowedKey(code){return /^(Key[A-Z]|Digit[0-9]|Arrow(Up|Down|Left|Right)|Numpad[0-9]|Space|Escape|Enter|Backspace|Minus|Equal|BracketLeft|BracketRight|Comma|Period|Slash|Semicolon|Quote|Backslash)$/.test(code);}
try{
  const saved=JSON.parse(storage.get('seasons-bindings'));
  if(saved){
    const used=new Set(),migrated={};
    for(const action of Object.keys(defaultBindings))if(allowedKey(saved[action])&&!used.has(saved[action])&&(saved[action]!=='Escape'||action==='pause')){migrated[action]=saved[action];used.add(saved[action]);}
    for(const action of Object.keys(defaultBindings))if(!migrated[action]){const candidate=[defaultBindings[action],...'QERFGTYUIOPZXCVBNM'.split('').map(letter=>`Key${letter}`)].find(code=>!used.has(code));migrated[action]=candidate;used.add(candidate);}
    bindings=migrated;storage.set('seasons-bindings',JSON.stringify(bindings));
  }
}catch{}

function keyLabel(code){return ({Space:'空格',Escape:'Esc',ArrowUp:'↑',ArrowDown:'↓',ArrowLeft:'←',ArrowRight:'→',Enter:'Enter',Backspace:'退格',Minus:'−',Equal:'=',BracketLeft:'[',BracketRight:']',Comma:',',Period:'.',Slash:'/',Semicolon:';',Quote:"'",Backslash:'\\'})[code]||code.replace(/^Key|^Digit/,'').replace('Numpad','小键盘 ');}
function held(action){const arrow={up:'ArrowUp',down:'ArrowDown',left:'ArrowLeft',right:'ArrowRight'}[action];return keys.has(bindings[action])||(arrow&&!Object.values(bindings).includes(arrow)&&keys.has(arrow));}
function characterIcon(id){return id==='blade'?'刃':id==='gale'?'〰':id==='bloom'?'✿':'☾';}
function characterDefinition(id=me()?.character||character){return catalog.characters?.find(c=>c.id===id);}
function characterAbilities(id){const definition=characterDefinition(id);return definition?.abilities|| (definition?[{slot:'primary',name:definition.ability,icon:id==='bloom'?'✿':'☽',cooldown:id==='bloom'?11:8,description:definition.description}]:[]);}
function abilityCooldown(own,slot){return Math.max(0,own?.abilityCooldowns?.[slot]??(slot==='primary'?own?.abilityCd:0)??0);}
function pathDefinition(own=me()){return characterDefinition(own?.character)?.paths?.find(path=>path.id===own?.characterPath);}
function useAbility(slot='primary'){const own=me();if(!own||own.dead||abilityCooldown(own,slot)>.05||state.paused||room?.status!=='playing'||['controls-modal','skill-guide-modal','bestiary-modal','game-menu-modal'].some(id=>!$(id).classList.contains('hidden')))return;sendInput(true);send({type:'ability',slot});}
function signalHere(x,y){const own=me();if(!own||state.paused)return;send({type:'signal',x:x??own.x+(own.facingX||0)*120,y:y??own.y+(own.facingY||0)*120});}
function renderBindings(){
  $('key-bindings').innerHTML=Object.keys(defaultBindings).map(action=>`<div class="binding-row"><span>${bindingNames[action]}</span><button data-bind="${action}" class="${listeningFor===action?'listening':''}" aria-label="设置${bindingNames[action]}按键">${listeningFor===action?'请按键…':safeText(keyLabel(bindings[action]))}</button></div>`).join('');
  $('binding-hint').textContent=listeningFor?`请按下“${bindingNames[listeningFor]}”的新按键；${listeningFor==='pause'?'点击取消录入可退出':'Esc 可取消录入'}。`:'点击按键，再按下你想使用的新按键。设置自动保存。';
  show('binding-cancel',!!listeningFor);
  document.querySelector('.controls-hint').innerHTML=`<kbd>${['up','left','down','right'].map(action=>safeText(keyLabel(bindings[action]))).join(' ')}</kbd> 移动　<kbd>${safeText(keyLabel(bindings.dash))}</kbd> 闪避　<span>鼠标瞄准 · 点击锁定敌人</span><br><span>${safeText(keyLabel(bindings.pause))} 休整 · 攻击倒地队友救援</span><br><span>${['ability','secondary','utility'].map(action=>safeText(keyLabel(bindings[action]))).join(' / ')} 角色技能 · ${safeText(keyLabel(bindings.signal))} 集合</span>`;
  renderGamepadStatus();
}
function renderGamepadStatus(){
  const node=$('gamepad-status');if(!node)return;
  if(node.textContent!==gamepadStatus)node.textContent=gamepadStatus;
  const hint=`左摇杆移动 · 右摇杆瞄准 · RB 闪避 · A 普攻 · X/Y/B 使用 Q/E/R 技能 · RT 锁定/瞄准 · View/Select（按钮8）在中央营地任意位置打开交易；营地外提示返回，不会发集合 · Start/Menu（按钮9）休整 · 升级选卡方向键/左摇杆移动、A 确认、B 返回${lastGamepadButtonDiagnostic?` · 最近输入：${lastGamepadButtonDiagnostic}`:''}`;
  if($('gamepad-hint')&&$('gamepad-hint').textContent!==hint)$('gamepad-hint').textContent=hint;
}
function openControls(){if(state?.status==='playing'&&room?.status==='playing'&&$('game-menu-modal').classList.contains('hidden'))openRest();listeningFor=null;renderBindings();renderMusicSettings();$('quality-mode').value=qualityMode;show('controls-modal');clearControls();}
const musicNames={town:'Town Theme RPG',field:'The Field Of Dreams',explore:'Unexplored Expansion',battle:'Fairy Battles'};
function renderMusicSettings(){$('music-toggle').textContent=musicOn?'背景音乐：开':'背景音乐：关';$('music-toggle').setAttribute('aria-pressed',String(musicOn));$('music-volume').value=Math.round(musicVolume*100);$('music-volume-label').textContent=`${Math.round(musicVolume*100)}%`;const id=music?.trackId?.replace('cc0-','');$('music-track-label').textContent=musicOn?`正在播放：${musicNames[id]||'首次点击后载入 CC0 配乐'}`:'配乐已关闭';}
document.addEventListener('keydown',event=>{
  if(!listeningFor)return;event.preventDefault();event.stopImmediatePropagation();
  if(event.repeat)return;
  if(event.code==='Escape'&&listeningFor!=='pause'){listeningFor=null;renderBindings();return;}
  if(event.ctrlKey||event.altKey||event.metaKey||!allowedKey(event.code)){toast('请选择单个字母、数字、方向键或空格等按键。',true);return;}
  const other=Object.keys(bindings).find(action=>action!==listeningFor&&bindings[action]===event.code);
  if(other){toast(`该按键已用于“${bindingNames[other]}”，请换一个按键。`,true);return;}
  bindings[listeningFor]=event.code;storage.set('seasons-bindings',JSON.stringify(bindings));listeningFor=null;clearControls();renderBindings();toast('按键已保存。');
},true);

function renderStageBrief(){
 $('stage-brief').innerHTML=`<div class="brief-heading"><span>✥</span><strong>四季交汇之地</strong><small>4800 × 3200 · 无缝大地图</small></div><p>左上春、右上夏、右下秋、左下冬；中央营地购买六部位装备并锻造克制属性。安全圈从 1:00 开始收缩，12:00 收至中央 1400 × 900。</p><div class="brief-bosses"><span><b>1:15 起每 75 秒</b> 新增 1 只 Boss</span><span><b>10:00</b> 第 8 只登场；12:00 未清除则结算失败</span></div>`;
}
function renderSkillGuide(){
  const currentPlayer=me();
  $('character-guide').innerHTML=(catalog.characters||[]).map(definition=>{const isCurrent=definition.id===(currentPlayer?.character||character);return `<article class="character-guide-card${isCurrent?' selected-character':''}"><div class="character-guide-heading"><h3>${safeText(definition.name|| (definition.id==='shade'?'影之旅人':'花之旅人'))}</h3><span>${isCurrent?'当前角色':'另一位旅人'}</span></div><p>${safeText(definition.role||'')}</p><div class="ability-guide-list">${characterAbilities(definition.id).map(ability=>`<div><b><kbd>${safeText(keyLabel(bindings[abilityBindings[ability.slot]]))}</kbd> ${safeText(ability.icon||'✦')} ${safeText(ability.name)} <small>${ability.cooldown} 秒</small></b><p>${safeText(ability.description)}</p></div>`).join('')}</div><div class="character-paths">${(definition.paths||[]).map(path=>{const chosen=currentPlayer?.character===definition.id&&currentPlayer.characterPath===path.id;return `<section class="character-path${chosen?' chosen':''}"><h4>${safeText(path.icon||'✧')} ${safeText(path.name)}${chosen?` <span>已选择 · ${currentPlayer.pathLevel} / 3</span>`:''}</h4><p>${safeText(path.description)}</p><ol>${(path.levels||[]).map((level,i)=>`<li class="${chosen&&currentPlayer.pathLevel>i?'unlocked':''}">${safeText(level)}${chosen&&currentPlayer.pathLevel>i?' ✓':''}</li>`).join('')}</ol></section>`;}).join('')}</div></article>`;}).join('');
  $('combo-guide').innerHTML=(catalog.combos||[]).map(c=>`<article><strong>${safeText(c.name)}</strong><b>${safeText(c.trigger)}</b><p>${safeText(c.description)}</p></article>`).join('');
  $('pet-guide').innerHTML=`<h3>召唤伙伴</h3><p>升级时选择，不占自动技能槽。死亡后30秒自动复活，暂停时停止倒计时。</p>`+(catalog.petBranches||[]).map(p=>`<article><b>${safeText(p.icon)} ${safeText(p.name)}</b><p>${safeText(p.description)}</p></article>`).join('');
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
function openSkillGuide(){renderSkillGuide();show('skill-guide-modal');}
function clearControls(){keys.clear();inputDash=false;clearJoystick();sendInput(true);}
function openRest(){
  if(state?.status!=='playing'||room?.status!=='playing')return;
  show('game-menu-modal');clearControls();pauseIntent=true;
  if(!send({type:'pause',paused:true}))pauseIntent=null;
  renderRest();
}
function closeRest(){
  if(!online){toast('重新连接后再继续冒险。',true);return;}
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
  if(held&&pauseIntent!==false&&!me()?.choices?.length&&room?.status==='playing')show('game-menu-modal');
  if(!$('game-menu-modal').classList.contains('hidden'))renderRest();
}
function renderRest(){
  const current=me(),path=pathDefinition(current);$('rest-ability').innerHTML=characterAbilities(current?.character).map(ability=>`<span><b>${safeText(keyLabel(bindings[abilityBindings[ability.slot]]))} · ${safeText(ability.name)}</b>：${safeText(ability.description)}</span>`).join('')+`<strong class="rest-path">${path?`${safeText(path.icon||'✧')} ${safeText(path.name)} · 强化 ${current.pathLevel} / 3`:'角色路线待选择 · 升级时决定技能强化方向'}</strong>`;
  if(!state)return;
  const own=me(), held=state.pausedBy||[], others=held.filter(p=>p.id!==playerId);
  $('rest-status').textContent=!online?'连接中断，正在重连…':state.pauseReason==='disconnected'?'伙伴正在重新连接，战斗已暂停':held.some(p=>p.id===playerId)?'战斗与计时已暂停，安心整理这一程的力量。':'正在与伙伴同步休整…';
  $('resume-run').disabled=!online;
  $('resume-run').innerHTML=others.length?'我准备好了 <span>→</span>':'继续冒险 <span>→</span>';
  const signature=JSON.stringify([state.stage,Math.floor(state.time),own?.level,own?.skills,own?.characterPath,own?.pathLevel,others.map(p=>p.name)]);
  if(signature===restSignature)return;restSignature=signature;
  $('rest-summary').innerHTML=`<span>${safeText(stageDef(state.stage).name)}</span><b>${formatTime(state.time)} <small>/ 12:00</small></b><span>旅人 Lv.${own?.level||1}</span>`;
  $('rest-loadout').innerHTML=(own?.skills||[]).map(current=>{
    const skill=catalog.skills.find(s=>s.id===current.id),branch=skill?.branches?.find(b=>b.id===current.branch);
    return `<article class="loadout-skill"><span>${safeText(skill?.icon||skillIcons[current.id]||'✦')}</span><div><strong>${safeText(skill?.name||current.id)} <small>Lv.${current.level}</small></strong><p>${branch?`${safeText(branch.name)} · ${safeText(branch.description)}`:safeText(skill?.description||'')} </p></div></article>`;
  }).join('');
}
function clearBattleView(){
  state=null;pauseIntent=null;restSignature='';lastResult=null;continuing=false;listeningFor=null;
  interpolated.clear();motion.clear();particles.length=0;floatingTexts.length=0;choiceSignature='';choosing=false;lastNotice='';noticeUntil=0;lastInput='';
  clearControls();for(const id of ['game-screen','choice-modal','result-modal','game-menu-modal','skill-guide-modal','bestiary-modal','controls-modal','shop-modal'])show(id,false);show('menu');
}
function renderResultActions(){
  if(!lastResult)return;
  const host=room?.hostId===playerId, hasNext=lastResult.victory&&lastResult.stage<catalog.stages.length-1;
  show('result-next',host&&hasNext);show('result-retry',host);
  $('result-next').disabled=continuing||!online;
  $('result-retry').disabled=continuing||!online;
  $('result-party-hint').textContent=host?'保留房间与同行伙伴，重新准备后就能出发。':'等待房主选择下一程，或回到营地休整。';
}
function continueJourney(next){
  if(continuing||!lastResult||room?.hostId!==playerId)return;
  continuing=send({type:'continue',next});renderResultActions();
}

function show(id,visible=true){$(id).classList.toggle('hidden',!visible);if(gamepadModalIds.includes(id)){if(visible)queueMicrotask(()=>focusModalInitial($(id)));else{gamepadModalOwner=null;previousModalNavigation={};document.querySelectorAll('.gamepad-focused').forEach(item=>item.classList.remove('gamepad-focused'));}}}
function toast(message,error=false){for(const old of $('toast-container').children)if(old.textContent===message)old.remove();while($('toast-container').children.length>=2)$('toast-container').firstElementChild.remove();const element=document.createElement('div');element.className=`toast${error?' error':''}`;element.textContent=message;$('toast-container').append(element);setTimeout(()=>element.remove(),error?6500:3800);}
function formatTime(time=0){const n=Math.max(0,Math.floor(time));return `${String(Math.floor(n/60)).padStart(2,'0')}:${String(n%60).padStart(2,'0')}`;}
function me(){return state?.players.find(p=>p.id===playerId);}
function stageDef(id=selectedStage){return catalog.stages.find(s=>s.id===id)||catalog.stages[0];}
function seasonFor(){return seasons[state?regionAt(camera.x,camera.y).id:selectedSeason]||seasons.spring;}
function themeAt(x,y){return Object.fromEntries(['ground','grass','light','path','shadow','accent'].map(k=>[k,mixColor(x,y,REGIONS.map(r=>seasons[r.id][k]))]));}
function nearbyBoss(){const p=me();if(!p||!state)return null;const e=state.enemies.filter(e=>(e.kind==='boss'||e.kind==='mini')&&Math.hypot(e.x-p.x,e.y-p.y)<850).sort((a,b)=>Math.hypot(a.x-p.x,a.y-p.y)-Math.hypot(b.x-p.x,b.y-p.y))[0];return e?{...e,name:e.bossName}:null;}
function musicSeason(){const p=me();if(!p)return selectedSeason;const current=seasons[lastMusicSeason]?lastMusicSeason:regionAt(p.x,p.y).id,w=seasonWeights(p.x,p.y);if(w[REGIONS.findIndex(r=>r.id===current)]<.35)lastMusicSeason=regionAt(p.x,p.y).id;return lastMusicSeason||current;}
let lastMusicSeason='spring';
function send(message){if(socket?.readyState!==WebSocket.OPEN||!online){if(!['input','ping'].includes(message.type))toast('还在连接营地，请稍等片刻。',true);return false;}socket.send(JSON.stringify(message));return true;}
function setOnline(value){online=value;$('connection').className=`connection ${value?'online':'offline'}`;$('connection').innerHTML=`<i></i>${value?'营地已连接':connectionAttempt?'正在重新连接':'正在连接'}`;if(!value){shopBusy=false;networkRtt=null;}renderNetwork();renderProfile();renderResultActions();}
function renderNetwork(){const label=$('ping-label');label.textContent=!online?'正在重新连接…':networkRtt===null?'检测网络…':`${Math.round(networkRtt)} ms · ${networkRtt>200?'延迟偏高':networkRtt>100?'连接正常':'连接流畅'}`;label.classList.toggle('slow',!online||networkRtt>200);$('network-detail').textContent=online&&networkKbps?`接收 ${networkKbps.toFixed(1)} KB/s`:'网络数据同步中';}
function refreshInfo(){fetch('/api/info',{cache:'no-store'}).then(r=>r.json()).then(data=>{publicUrl=data.publicUrl||'';}).catch(()=>{});}
const stateDecoder=new StateDecoder();
const heroAnimationState=createHeroAnimationState(),heroDashAnimationState=createHeroDashAnimationState();
function drawHeroSprite(ctx,image,crop,player,motion,time,options={}){
  const animated=player.character==='shade'||player.character==='blade';
  const attack=animated?heroAnimationState(player,time):null;
  const attackFrame=attack?heroActionArt(attack.key,attack.elapsedMs,options):null;
  const walkCandidate=player.character==='bloom'&&motion?.blend>.05?heroActionArt('bloom_move_candidate',time*1000,options):null;
  const blink=player.character==='shade'?heroDashAnimationState(player,time):null;
  const blinkFrame=blink?heroActionArt(blink.key,blink.elapsedMs,options):null;
  if(blinkFrame?.image){
    const progress=clamp(blink.elapsedMs/300,0,1),fx=Number.isFinite(player.facingX)?player.facingX:1,fy=Number.isFinite(player.facingY)?player.facingY:0,length=Math.hypot(fx,fy)||1,scale=82/Math.max(1,blinkFrame.crop[3]);
    ctx.save();ctx.globalAlpha*=.44*(1-progress);ctx.translate(-fx/length*15,-30-fy/length*15);ctx.rotate(Math.atan2(fy,fx));
    const ax=blinkFrame.anchor?.x??64,ay=blinkFrame.anchor?.y??64;ctx.drawImage(blinkFrame.image,...blinkFrame.crop,-ax*scale,-ay*scale,blinkFrame.crop[2]*scale,blinkFrame.crop[3]*scale);ctx.restore();
  }
  drawHeroSpriteBase(ctx,image,crop,player,motion,time,{...options,actionFrame:attackFrame||walkCandidate});
  const fxKey=attackFrame?.image?heroAttackFxKey(attack):null,fxFrame=fxKey?heroActionArt(fxKey,attack.elapsedMs,options):null;
  if(fxFrame?.image){
    const fx=fxFrame,fxScale=82/Math.max(1,fx.height||82),fxAngle=Math.atan2(Number.isFinite(player.facingY)?player.facingY:0,Number.isFinite(player.facingX)?player.facingX:1),ax=fx.anchor?.x??64,ay=fx.anchor?.y??64;
    ctx.save();ctx.globalAlpha*=.9;ctx.translate(0,-41);ctx.rotate(fxAngle);ctx.scale(fxScale,fxScale);ctx.drawImage(fx.image,...fx.crop,-ax,-ay,fx.crop[2],fx.crop[3]);ctx.restore();
  }
}
function connect(){
  stateDecoder.reset();
  clearTimeout(reconnectTimer);setOnline(false);
  const current = new WebSocket(`${location.protocol==='https:'?'wss':'ws'}://${location.host}/ws`);socket=current;
  current.addEventListener('open',()=>{if(current!==socket)return;current.send(JSON.stringify({type:'hello',stateProtocol:'delta-v2',token:token||undefined,name:storage.get('seasons-name')||undefined}));});
  current.addEventListener('message',event=>{if(current!==socket)return;networkBytes+=textEncoder.encode(event.data).byteLength;const now=performance.now();if(now-networkBytesAt>=1000){networkKbps=networkBytes/(now-networkBytesAt)*1000/1024;networkBytes=0;networkBytesAt=now;renderNetwork();}let data;try{data=JSON.parse(event.data);}catch{return;}receive(data);});
  current.addEventListener('error',()=>{});
  current.addEventListener('close',event=>{if(current!==socket)return;if(event.code===4000){setOnline(false);clearControls();toast('此存档已在另一窗口打开，请关闭重复窗口后刷新。',true);return;}setOnline(false);pendingAction=false;pendingSolo=false;connectionAttempt++;reconnectTimer=setTimeout(connect,Math.min(6000,800+connectionAttempt*650));if(state)updateHud();});
}
function switchIdentity(nextToken){token=nextToken;nextToken?storage.set('seasons-token',nextToken):storage.remove('seasons-token');clearTimeout(reconnectTimer);const old=socket;socket=null;old?.close();resetToMenu();connect();show('settings-modal',false);}
function receive(message){
  if(message.type==='stateFrame'){const decoded=stateDecoder.decode(message);if(message.deliveryId)send({type:'stateAck',deliveryId:message.deliveryId});if(!decoded){send({type:'stateResync'});return;}message={type:'state',state:decoded};}
  if(message.type==='welcome'){
    token=message.token;storage.set('seasons-token',token);playerId=message.playerId;profile=message.profile;catalog=message.catalog||catalog;connectionAttempt=0;inputSeq=0;lastInput='';lastInputAt=0;congestionSince=0;motion.clear();setOnline(true);send({type:'ping',sent:Date.now()});renderMenu();$('player-name').value=profile.name||'';refreshInfo();
  } else if(message.type==='profile'){if(shopBusy)toast(shopBusy.type==='starUpgrade'?'角色升星已保存':'永久培养已保存');shopBusy=false;profile=message.profile;renderProfile();renderStages();
  } else if(message.type==='campEjected'){show('shop-modal',false);shopBusy=false;clearControls();toast(message.message,true);
  } else if(message.type==='campResult'){shopBusy=false;toast(message.message);shopSignature='';
  } else if(message.type==='room'){
    room=message.room;pendingAction=false;
    if(room.status==='lobby'&&(state||lastResult)){clearBattleView();selectedStage=room.stage;selectedSeason='spring';difficulty=room.difficulty;renderMenu();}
    renderLobby();renderResultActions();
    if(room.status==='playing'){show('menu',false);show('lobby-modal',false);show('game-screen');resize();}
    if(pendingSolo&&room.status==='lobby'){pendingSolo=false;send({type:'start'});}
  } else if(message.type==='state'){
    const next=message.state, oldMe=me();
    if(state&&!next.paused&&oldMe){for(const p of next.players){const prior=state.players.find(a=>a.id===p.id);if(prior&&p.attackSerial>prior.attackSerial&&Math.hypot(p.x-oldMe.x,p.y-oldMe.y)<850)combatAudio?.play(p.attackSound,p.id===playerId?1:.45);}}

    if(next.players){
      const nextMe=next.players.find(p=>p.id===playerId);
      if(oldMe&&nextMe&&nextMe.hp<oldMe.hp-1){damageFlash=.25;shake=2;spawnParticles(nextMe.x,nextMe.y,'#cf7a66',7);tone(95,.055,'triangle',.035);}
      if(state&&next.kills>state.kills){const survivingIds=new Set(next.enemies.map(e=>e.id)),gone=state.enemies.filter(e=>!survivingIds.has(e.id));for(const e of gone.slice(0,12))spawnParticles(e.x,e.y,seasonFor(next.stage).accent,7);if(performance.now()-lastTone>150){tone(240+Math.random()*170,.025,'sine',.015);lastTone=performance.now();}}
      if(oldMe&&nextMe&&nextMe.level>oldMe.level)tone(660,.22,'sine',.06);
    }
    for(const effect of next.effects||[]){
      if(seenEffects.has(effect.id))continue;seenEffects.add(effect.id);
      if(state&&!next.paused&&oldMe&&Math.hypot(effect.x-oldMe.x,effect.y-oldMe.y)<650){
        const sampleCue=sampledCombatCue(effect);
        if(sampleCue)combatAudio?.play(sampleCue,sampleCue==='enemyDeath' ? .24 : .32);
        else if(['hit','petFlame','petBite','petWind'].includes(effect.kind))combatAudio?.play(effect.kind,.35);
      }
      if(effect.amount&&floatingTexts.length<(performanceMode?10:28))floatingTexts.push({x:effect.x,y:effect.y-15,amount:effect.amount,ttl:.65});
      if(['combo','guardBreak','signal'].includes(effect.kind)){spawnParticles(effect.x,effect.y,effect.ice?'#b9e7ec':'#e9dca3',effect.kind==='combo'?18:6);if(effect.kind==='combo'){shake=2;tone(620,.14,'sine',.035);}}
      if(effect.kind==='explore'){spawnParticles(effect.x,effect.y,effect.color||'#e9dca3',18);tone(740,.28,'sine',.055);}
    }
    const activeEffects=new Set((next.effects||[]).map(e=>e.id));for(const id of seenEffects)if(!activeEffects.has(id))seenEffects.delete(id);
    motion.setBodies([...next.players,...next.enemies,...(next.pets||[])]);
    motion.ingest([...next.players,...next.enemies,...(next.pets||[]),...next.projectiles],performance.now(),{localId:playerId,paused:next.paused&&next.pauseReason!=='camp',net:next.net,arena:next.arena});
    state=next;lastSnapshotAt=performance.now();syncRest();
    if(next.status==='playing'){const visiting=next.shoppingBy?.includes(playerId);if(visiting!==!$('shop-modal').classList.contains('hidden')){show('shop-modal',!!visiting);clearControls();shopSignature='';if(visiting)renderShop();}}
    show('menu',false);show('lobby-modal',false);show('game-screen');
    if(next.notice&&next.notice!==lastNotice){lastNotice=next.notice;noticeUntil=performance.now()+5000;$('game-notice').textContent=next.notice;}
    updateChoices();if(performance.now()-lastHud>120){updateHud();lastHud=performance.now();}
  } else if(message.type==='result'){
    if(message.profile)profile=message.profile;renderProfile();showResult(message.result);
  } else if(message.type==='error'){
    shopBusy=false;toast(message.message||'操作未完成，请重试。',true);pendingAction=false;pendingSolo=false;choosing=false;choiceSignature='';continuing=false;pauseIntent=null;renderResultActions();renderProfile();if(state){updateChoices();syncRest();}
    if(!online){show('settings-modal');const details=$('settings-modal').querySelector('details');details.open=true;}
  } else if(message.type==='left'){resetToMenu();
  } else if(message.type==='pong'){const rtt=Math.max(0,Date.now()-message.sent);networkRtt=networkRtt===null?rtt:networkRtt*.6+rtt*.4;motion.setLatency(rtt);renderNetwork();}
}
function resetToMenu(){clearBattleView();room=null;state=null;interpolated.clear();motion.clear();particles.length=0;floatingTexts.length=0;pendingAction=false;pendingSolo=false;choosing=false;choiceSignature='';lastNotice='';keys.clear();inputDash=false;homePadPhase='character';homePadCharacterIndex=Math.max(0,['shade','bloom','gale','blade'].indexOf(character));homePadNavigation={};homePadInitialized=false;$('home-settings-menu').open=false;for(const id of ['game-screen','lobby-modal','choice-modal','result-modal','game-menu-modal'])show(id,false);show('menu');renderMenu();}
function renderMenu(){renderSeasons();renderStages();renderProfile();renderCharacters();renderDifficulties();if(!$('skill-guide-modal').classList.contains('hidden'))renderSkillGuide();}
function renderSeasons(){$('season-tabs').innerHTML='';}
function renderStages(){
 selectedStage=0;$('season-description').textContent='一张四季相连的大地图 · 每局从中央营地出发';
 $('progress-label').textContent='1 张大地图 · 4 个生态区';
 $('stage-list').innerHTML=`<div class="world-overview" aria-label="四季大地图：左上春、右上夏、左下冬、右下秋，中央营地"><div class="map-region spring"><strong>春</strong><small>破芽</small></div><div class="map-region summer"><strong>夏</strong><small>寒潮</small></div><div class="map-region winter"><strong>冬</strong><small>暖阳</small></div><div class="map-region autumn"><strong>秋</strong><small>燎原</small></div><b>⌂ 中央营地 · 全队共同出发</b></div><p class="fine-print">四季区域无缝相连 · 每局从地图中央营地开始</p>`;renderStageBrief();renderProfile();
}
function renderDifficulties(){$('difficulty-options').innerHTML=catalog.difficulties.map(d=>`<button data-difficulty="${d.id}" class="${d.id===difficulty?'active':''}" title="${safeText(d.description)}">${safeText(d.name)}</button>`).join('');$('difficulty-hint').textContent=catalog.difficulties.find(d=>d.id===difficulty)?.description||'';}
function renderCharacters(){const definition=characterDefinition(character);const playstyle={shade:'远程',bloom:'辅助',gale:'灵宠',blade:'近战'}[character]||'旅人';if(definition)$('character-detail').innerHTML=`<strong>${playstyle}</strong><div class="character-ability-preview">${characterAbilities(character).map(ability=>`<span title="${safeText(ability.description)}"><kbd>${safeText(keyLabel(bindings[abilityBindings[ability.slot]]))}</kbd> ${safeText(ability.name)}</span>`).join('')}</div><p>${(definition.paths||[]).map(path=>safeText(path.name)).join(' / ')} · 升级时选择专属方向 <button class="text-button" data-open-character-guide>查看技能与路线 ↗</button></p>`;document.querySelectorAll('[data-character]').forEach(button=>{const selected=button.dataset.character===character;button.classList.toggle('active',selected);button.setAttribute('aria-pressed',String(selected));document.querySelector(`.portrait-${button.dataset.character}`)?.classList.toggle('selected',selected);});}
let shopBusy=false,shopFilter='stars',shopFeedback='';
let forgeSeason='spring',shopSignature='';
function formatGold(value){const n=Number(value)||0;return Number.isInteger(n)?n.toLocaleString():n.toFixed(1);}
function passiveValue(slot,scale){return ((slot[slot.passiveStat]||0)*scale*(slot.passiveUnit==='%'?100:1)).toFixed(1)+slot.passiveUnit;}
function gearCore(slot,scale=1){return `攻击 +${(slot.power*scale*100).toFixed(1)}% · 防御 +${((slot.armor||0)*scale*100).toFixed(1)}% · 移速 +${(slot.speed*scale).toFixed(1)}`;}
function gearBias(slot){const [attack=0,defense=0,speed=0]=slot.bias||[];return `倾向 攻${Math.round(attack*100)} / 防${Math.round(defense*100)} / 速${Math.round(speed*100)}`;}
function renderShop(){
 const previousFocus=captureModalFocus($('shop-modal'));
 try {
 const p=me(),campMode=state?.status==='playing'&&!!p;
 $('shop-title').innerHTML=campMode?'<i class="ui-icon ui-shop" aria-hidden="true"></i> 中央营地 · 商人与锻造 <i class="ui-icon ui-forge" aria-hidden="true"></i>':'永久商店 · 旅途培养';
 $('shop-intro').textContent=campMode?'两人都回到中央营地后才能交易。交易期间战斗、计时和技能冷却暂停；所有人关闭商店后继续。':'把冒险中真正赚到且未花掉的金币存为旅费。永久装备按局内原价10倍解锁，此后每局以Lv.1出发。';
 $('shop-coins').textContent=campMode?`◈ ${formatGold(p.gold)} 本局金币`:`◈ ${formatGold(profile.coins)} 旅费 · ✧ ${profile.runes||0} 铭文`;
 $('shop-career').textContent=campMode?`战斗已暂停 · ${state.shopIdleLeft?.[playerId]??30}s未交易自动退出 · 退出后冷却20s`:`永久装备 ${(Object.keys(profile.permanentGear||{}).length)}/6 · 恢复训练 ${profile.recoveryTraining||0}/3`;
 $('shop-status').textContent=shopBusy?'正在保存…':campMode?(!state.shopReady?'请等待所有旅人回到中央营地才能交易':'每件重铸8金币；可用金币强化3次，最高Lv.4。无克制伤害65%；对Boss伤害保底65%、最高200%。'):'旅费购买装备与恢复训练；铭文用于角色升星。所有永久效果随存档保存。';
 if(!campMode){
  $('shop-filters').innerHTML=[['stars','角色升星'],['gear','永久装备'],['recovery','恢复训练']].map(([id,label])=>`<button class="${shopFilter===id?'active':''}" data-meta-shop="${id}">${label}</button>`).join('');
  if(shopFilter==='stars'){
   $('equipped-slots').innerHTML='';$('shop-items').innerHTML=(catalog.characters||[]).map(c=>{const stars=profile.stars?.[c.id]||0,cost=catalog.starCosts?.[stars];return `<article class="shop-item"><span class="item-icon">${'★'.repeat(stars)||'☆'}</span><h3>${c.name}</h3><p>${stars}/5 星 · 生命 +${stars*20} · 伤害 +${stars*8}%</p><button class="primary-button" data-star="${c.id}" ${stars>=5||shopBusy||room||!online||(profile.runes||0)<cost?'disabled':''}>${stars>=5?'已达五星':`升至${stars+1}星 · ${cost}铭文`}</button></article>`;}).join('');return;
  }
  if(shopFilter==='gear'){
   $('equipped-slots').innerHTML=`<div class="affinity-summary">选择永久装备的四季属性。已解锁部位可免费切换属性，新属性会在下一局生效。</div><div class="segmented">${REGIONS.map(r=>`<button class="${forgeSeason===r.id?'active':''}" data-meta-season="${r.id}">${r.element} · ${r.name}</button>`).join('')}</div>`;
   $('shop-items').innerHTML=(catalog.slots||[]).map(slot=>{const owned=profile.permanentGear?.[slot.id],cost=slot.price*(catalog.permanentRules?.gearMultiplier||10),region=REGIONS.find(r=>r.id===forgeSeason),poor=!owned&&(profile.coins||0)<cost;return `<article class="shop-item"><small>${slot.name} · ${owned?`已永久解锁 · 当前${seasons[owned].name}属性`:'尚未解锁'}</small><h3>${region.element}·${{head:'兜帽',chest:'护甲',legs:'护腿',boots:'行靴',charm:'护符',weapon:'战刃'}[slot.id]}</h3><p>${gearBias(slot)}<br>每局 Lv.1：${gearCore(slot)} · 生命 +${slot.hp} · ${slot.passive} +${passiveValue(slot,1)}</p><button class="primary-button" ${owned?'data-permanent-season':'data-permanent-buy'} data-slot="${slot.id}" ${shopBusy||room||!online||poor||owned===forgeSeason?'disabled':''}>${owned?(owned===forgeSeason?'已拥有 · 正在使用此属性':'已拥有 · 免费切换属性'):poor?`旅费不足 · 需要 ${cost}`:`永久解锁 · ${cost}旅费`}</button></article>`;}).join('');return;
  }
  const level=profile.recoveryTraining||0,cost=catalog.permanentRules?.recoveryCosts?.[level],perLevel=catalog.permanentRules?.recoveryPerLevel||.35;
  const poor=level<3&&(profile.coins||0)<cost;$('equipped-slots').innerHTML='';$('shop-items').innerHTML=`<article class="shop-item"><span class="item-icon">✚</span><h3>野外恢复训练</h3><p>${level}/3 级 · 当前额外 +${(level*perLevel).toFixed(2)} 点/秒；${level<3?`下一级 +${((level+1)*perLevel).toFixed(2)} 点/秒。`:'已达到最高训练效果。'}</p><button class="primary-button" data-recovery-upgrade ${level>=3||shopBusy||room||!online||poor?'disabled':''}>${level>=3?'训练已满级':poor?`旅费不足 · 需要 ${cost}`:`训练至 ${level+1} 级 · ${cost}旅费`}</button></article>`;return;
 }
 const region=REGIONS.find(r=>r.id===forgeSeason),a=p.affinities?.[forgeSeason];
 $('equipped-slots').innerHTML=`<div class="affinity-summary">${region.name}区 · ${a?.count||0}/6件克制装备 · 实际伤害 ×${(a?.attack||.65).toFixed(2)} · 对Boss ×${(a?.bossAttack||.65).toFixed(2)} · 属性减伤 ${Math.round((a?.mitigation||0)*100)}%<br>对Boss伤害保底65%，对应属性装备逐步提高倍率，最高200%。</div>`;
 $('shop-filters').innerHTML=REGIONS.map(r=>`<button class="${forgeSeason===r.id?'active':''}" data-forge-season="${r.id}">${r.element} → ${r.name}区</button>`).join('');
 $('shop-items').innerHTML=(catalog.slots||[]).map(slot=>{const item=p.runGear?.[slot.id],offer=catalog.merchantItems.find(i=>i.slot===slot.id&&i.season===forgeSeason),price=item?catalog.campRules.forgeCost:offer.price,scale=1+((item?.level||1)-1)*.3,blocked=shopBusy||!online||!state.shopReady||!state.shoppingBy?.includes(playerId)||p.dead;return `<article class="shop-item"><small>${slot.name} · ${item?`已穿戴 Lv.${item.level}`:'空部位'} · ${gearBias(slot)}</small><h3>${item?.name||offer.name}</h3><p class="gear-passive">被动 · ${slot.passive} +${passiveValue(slot,scale)}${slot.id==='weapon'?'（暴击伤害×1.6）':slot.id==='head'?'（主动技与自动技能）':''}</p><p>当前：${gearCore(slot,scale)} · 生命 +${Math.round(slot.hp*scale)}</p>${item&&item.level<catalog.campRules.maxGearLevel?`<p class="upgrade-preview">下一级被动：${slot.passive} +${passiveValue(slot,scale+.3)}<br>下一级：${gearCore(slot,scale+.3)} · 生命 +${Math.round(slot.hp*(scale+.3))}<br>另增克制伤害倍率 +0.035、属性减伤 +0.4个百分点（最高65%）</p>`:''}<p>${item?`当前克制${seasons[item.season].name}区`:`购买${region.element}属性，克制${region.name}区`}</p><button class="primary-button" data-camp-action="${item?'forge':'buy'}" data-slot="${slot.id}" data-item="${offer.id}" ${blocked||p.gold<price||item?.season===forgeSeason?'disabled':''}>${item?(item.season===forgeSeason?'已是当前属性':`重铸${region.element} · ${catalog.campRules.forgeCost}金币`):`购买并穿戴 · ${price}金币`}</button>${item?`<button class="secondary-button" data-camp-action="upgrade" data-slot="${slot.id}" ${blocked||item.level>=catalog.campRules.maxGearLevel||p.gold<(catalog.campRules.upgradeCosts[item.level-1]||0)?'disabled':''}>${item.level>=catalog.campRules.maxGearLevel?'已强化3次 · 满级':`强化至Lv.${item.level+1} · ${catalog.campRules.upgradeCosts[item.level-1]}金币`}</button>`:''}</article>`;}).join('')+`<article class="shop-item"><h3>旅行药剂</h3><p>恢复自己的全部生命，并治疗存活宠物。</p><button class="secondary-button" data-camp-action="heal" ${shopBusy||!state.shopReady||!state.shoppingBy?.includes(playerId)||p.dead||p.gold<25||p.hp>=p.maxHp?'disabled':''}>购买并使用 · 25金币</button></article>`;
 } finally {restoreModalFocus($('shop-modal'),previousFocus);}
}
function renderProfile(){
  $('coin-total').textContent=(profile.coins||0).toLocaleString();const gearCount=Object.keys(profile.permanentGear||{}).length;$('meta-level').textContent=`永久装备 ${gearCount}/6`;$('permanent-store-count').textContent=`已解锁装备 ${gearCount}/6`;$('upgrade-btn').disabled=!online||!!room;$('upgrade-btn').title='使用旅费或铭文进行永久培养';
  $('career-progress').textContent=`✧ 铭文 ${(profile.runes||0).toLocaleString()} · 当前角色 ${profile.stars?.[character]||0}/5 星 · 恢复训练 ${profile.recoveryTraining||0}/3`;
  renderShop();
  const locked=selectedStage>(profile.unlockedStage||0);$('create-btn').disabled=!online||locked||pendingAction;$('practice-btn').disabled=!online||locked||pendingAction;$('join-btn').disabled=!online||pendingAction;
  $('create-btn').innerHTML=locked?'先通关前一关 <span>⌑</span>':'创建双人旅程 <span>↗</span>';
}
function renderLobby(){
  if(!room)return;
  const st=stageDef(room.stage),season=seasons[st.season],host=room.hostId===playerId,local=room.players.find(p=>p.id===playerId);
  if(room.status==='lobby')show('lobby-modal');
  $('lobby-title').textContent=room.players.length===2?'两位旅人，准备同行':'等一位同行的朋友';$('lobby-code').textContent=room.code;$('lobby-stage').textContent=`${season.name} · ${st.name} / ${catalog.difficulties.find(d=>d.id===room.difficulty)?.name||'逐风'} / 最长12分钟 · 1:15起每75秒新增Boss`;
  const entries=room.players.map(p=>`<div class="lobby-player${p.ready?' ready':''}"><span class="character-dot ${p.character==='blade'?'blade-dot':p.character==='gale'?'gale-dot':p.character==='bloom'?'bloom-dot':'shade-dot'}">${characterIcon(p.character)}</span><strong>${safeText(p.name)}${p.id===playerId?' · 你':''}</strong><small>${!p.connected?'正在重连…':p.ready?'✓ 已准备':p.id===room.hostId?'房主 · 尚未准备':'尚未准备'}</small></div>`);
  if(room.players.length<2)entries.push('<div class="lobby-player empty"><span class="character-dot">＋</span><strong>等待好友</strong><small>把房间码分享给朋友</small></div>');$('lobby-players').innerHTML=entries.join('');
  $('ready-btn').textContent=local?.ready?'取消准备':'我准备好了';$('ready-btn').disabled=!online;
  $('start-btn').classList.toggle('hidden',!host);$('start-btn').disabled=!online||(room.players.length===2&&!room.players.every(p=>p.ready&&p.connected));$('start-btn').innerHTML=room.players.length===1?'独自出发 <span>→</span>':'并肩出发 <span>→</span>';
  $('lobby-help').textContent=host?room.players.length===2?'两人都准备好后，由房主开始旅程。':'也可以独自出发练习。开始后，本局不能再加入新玩家。':'准备好后，等待房主带你开始旅程。';
}
function choiceWaitMs(){const deadline=state?.choiceDeadlines?.[playerId]||0,serverTime=state?.net?.serverTime||Date.now();return Math.max(0,deadline-(serverTime+Math.max(0,performance.now()-lastSnapshotAt)));}
function refreshChoiceGate(){
 const own=me();if(!own?.choices?.length)return;const left=choiceWaitMs();
 $('choice-cards').querySelectorAll('button').forEach((button,index)=>{button.disabled=left>0||choosing;button.setAttribute('aria-pressed',String(index===choiceGamepadIndex));button.classList.toggle('gamepad-focused',index===choiceGamepadIndex&&gamepadConnected);});
 $('reroll-choice').disabled=left>0||own.gold<25;
 $('choice-subtitle').textContent=`等级 ${own.level} · 战斗已暂停 · ${left>0?`${(left/1000).toFixed(1)} 秒后可选择或刷新`:'现在可以选择一份馈赠。'}`;
}
function updateChoices(){
 const own=me(),choices=own?.choices||[],signature=choiceSessionSignature(own,state?.choiceDeadlines?.[playerId]??0);
 if(!choices.length){show('choice-modal',false);choosing=false;choiceSignature='';choiceGamepadIndex=0;previousChoiceNavigation={};return;}
 show('choice-modal');if(signature===choiceSignature){refreshChoiceGate();return;}choosing=false;choiceSignature=signature;
 choiceGamepadIndex=0;previousChoiceNavigation={};
 const routeChoice=choices.some(choice=>choice.kind==='characterPath'||choice.id.startsWith('path:'));
 $('choice-title').textContent=routeChoice&&!own.characterPath?'为角色，选择成长方向':'新的力量，正在萌芽';
 $('choice-subtitle').textContent=`等级 ${own.level} · 战斗已暂停 · ${routeChoice?'角色路线在本局固定，继续升级可强化至 3 级。':'选定一份馈赠后，旅程继续。'}`;
 $('reroll-choice').disabled=own.gold<25;$('reroll-choice').textContent=own.gold<25?'金币不足 · 刷新需要25金币':`刷新这组选择 · 25金币（现有${own.gold}）`;
 $('choice-cards').innerHTML=choices.map((c,i)=>{
  const source=c.skillId||c.skill||c.id.split(/[:_\-]/)[1]||c.id,icon=c.icon||skillIcons[source]||'✧',isPath=c.kind==='characterPath'||c.id.startsWith('path:');
  const tag=isPath?(c.pathLevel>1?'路线强化':'角色专属方向'):/分支|彗星|流星群|长风|回旋|守护|收割|满月|月蚀|惊雷|雷网|冰川|凛冬/.test(c.name)?'技能分支':/强化|提升|Lv|级/.test(c.name)?'强化成长':'旅途馈赠';
  return `<button class="choice-card${isPath?' path-choice':''}" data-choice="${safeText(c.id)}"><span class="choice-number">0${i+1}</span>${iconMarkup(c,icon)}<span class="choice-tag">${tag}</span><h3>${safeText(c.name)}</h3><p>${safeText(c.description)}</p><span class="choice-pick"><span>${isPath?'选定成长方向':'选择这份力量'}</span><kbd>${i+1}</kbd></span></button>`;
 }).join('');
 refreshChoiceGate();const firstChoice=$('choice-cards').querySelector('[data-choice]');if(gamepadConnected&&firstChoice&&!firstChoice.disabled)gamepadFocusTarget(firstChoice);
}
function chooseCard(id){if(choosing||!id||choiceWaitMs()>0)return;if(send({type:'choose',choiceId:id})){choosing=true;$('choice-cards').querySelectorAll('button').forEach(b=>b.disabled=true);}}
function updateHud(){
  renderMusicSettings();
  $('team-cue').textContent=state?.teamCue||'';$('team-cue').classList.toggle('hidden',!state?.teamCue);
  if(!state)return;const own=me(),st=stageDef(state.stage),region=own?regionAt(own.x,own.y):REGIONS[0];
 setHTML('player-hud',state.players.map(p=>`<div class="player-card ${p.id===playerId?'self':''}"><div class="player-title"><strong>${safeText(p.name)}${p.id===playerId?' · 你':''}</strong><span>${p.dead?'等待救援':`Lv.${p.level}`}</span></div><div class="hp-track"><i style="width:${clamp(p.hp/p.maxHp*100,0,100)}%"></i></div><div class="hp-label">${Math.ceil(p.hp)} / ${p.maxHp}${p.shield>0?` · 护盾 ${p.shield}`:''}</div></div>`).join(''));
 $('stage-hud').textContent=own?.inCamp?'四季交汇 · 中央营地':`${region.corner}${region.name}区 · ${region.element}克制`;
 setHTML('run-clock',`${formatTime(state.time)} <span>${state.time>=720?'终局结算':'/ 12:00'}</span>`);
 $('timeline-fill').style.width=`${Math.min(100,state.time/720*100)}%`;
 $('next-boss-label').textContent=`Boss 已击败 ${state.bossKills||0}/8 · ${state.bossSpawnCount<8?`${formatTime((state.bossSpawnCount+1)*75)} 第${state.bossSpawnCount+1}只登场`:'八只已登场，击败全部即可通关'}`;
 $('kill-count').textContent=state.kills.toLocaleString();$('run-coins').textContent=formatGold(own?.gold);
 const campLabel=(state.shopCooldowns?.[playerId]>0)?`商店冷却 ${state.shopCooldowns[playerId]}s`:own?.inCamp?(state.shopReady?'商人 / 锻造':'等待队友回营地'):'返回中央营地交易';$('camp-btn').innerHTML=`<i class="ui-icon ui-camp" aria-hidden="true"></i> ${campLabel}`;$('camp-btn').disabled=!state.shopReady||own?.dead||state.shopCooldowns?.[playerId]>0;
 const aff=own?.affinities?.[region.id];$('affinity-hud').textContent=own?.inCamp?`营地免伤 · 怪物成长${state.threat?.minute||0}阶 / 装备压力${(state.threat?.gearRank||0).toFixed(1)}`:`${region.name}区克制 ${aff?.count||0}/6 · 伤害×${(aff?.attack||.65).toFixed(2)} / 减伤${Math.round((aff?.mitigation||0)*100)}%`;
 setHTML('boss-ledger',(state.bossLog||[]).map(b=>`<span class="${b.defeated?'defeated':''}">${b.defeated?'✓':'◆'} ${b.wave}. ${seasons[b.season].name} · ${safeText(b.name)}</span>`).join(''));
 const sig=JSON.stringify([own?.gold,own?.runGear,own?.inCamp,state.shopReady,state.shoppingBy,state.shopIdleLeft?.[playerId],state.shopCooldowns?.[playerId],own?.hp>=own?.maxHp,shopBusy]);if(!$('shop-modal').classList.contains('hidden')&&sig!==shopSignature){shopSignature=sig;renderShop();}
  const activeBoss=nearbyBoss();show('boss-hud',!!activeBoss);if(activeBoss){$('boss-name').textContent=`${activeBoss.name} · ${REGIONS.find(r=>r.id===activeBoss.season)?.element||''}克制 · 对Boss伤害×${(own?.affinities?.[activeBoss.season]?.bossAttack||.65).toFixed(2)}`;$('boss-health-fill').style.width=`${clamp(activeBoss.hp/activeBoss.maxHp*100,0,100)}%`;$('boss-health-label').textContent=`${Math.ceil(activeBoss.hp)} / ${activeBoss.maxHp}`;}
  if(own){
    const ownPets=(state.pets||[]).filter(p=>p.ownerId===own.id),spirits=ownPets.filter(p=>p.kind==='spirit'),downSpirits=spirits.filter(p=>p.reviveLeft>0);
    $('pet-hud').innerHTML=ownPets.filter(p=>p.kind!=='spirit').map(p=>`<span class="pet-chip ${p.reviveLeft?'pet-down':''}">${p.kind==='dragon'?'<i class="pet-icon dragon-icon" aria-hidden="true"></i> 小火龙':p.kind==='dog'?'<i class="pet-icon dog-icon" aria-hidden="true"></i> 大狗':'<i class="pet-icon spirit-icon" aria-hidden="true"></i> 风灵'} ${p.kind==='dog'?p.index+1:`Lv.${p.level}`} · ${p.reviveLeft?`复活 ${p.reviveLeft}s`:`${Math.ceil(p.hp)}/${p.maxHp}`}${p.boosted?' ↑':''}</span>`).join('');
    if(spirits.length)$('pet-hud').insertAdjacentHTML('beforeend',`<span class="pet-chip ${downSpirits.length===spirits.length?'pet-down':''}"><i class="pet-icon spirit-icon" aria-hidden="true"></i> 风灵 ×${spirits.length} · 存活 ${spirits.length-downSpirits.length}${downSpirits.length?` · 复活中 ${downSpirits.length}（最快${Math.min(...downSpirits.map(p=>p.reviveLeft))}s）`:''}${spirits.some(p=>p.boosted)?' ↑':''}</span>`);
    setHTML('skill-bar',[...own.skills.map(s=>`<button class="skill-slot${s.branch?' branched':''}" data-skill="${safeText(s.id)}" aria-label="查看${safeText(catalog.skills.find(k=>k.id===s.id)?.name||s.id)}" title="${safeText(catalog.skills.find(k=>k.id===s.id)?.name||s.id)} Lv.${s.level}${s.branch?' · 已分支':''}">${skillIcons[s.id]||'✦'}<small>${s.level}</small></button>`),...Array(Math.max(0,6-own.skills.length)).fill('<div class="skill-slot empty">·</div>')].join(''));
    const abilities=characterAbilities(own.character),blocked=state.paused||own.dead||!online;
    setHTML('ability-bar',abilities.map(ability=>{const cd=abilityCooldown(own,ability.slot),keyboardKey=keyLabel(bindings[abilityBindings[ability.slot]]),key=abilityInputLabel(ability.slot,gamepadConnected,keyboardKey);return `<button class="active-ability${cd>.05?' cooling':''}" data-ability="${ability.slot}" ${blocked||cd>.05?'disabled':''} aria-label="${safeText(ability.name)}${cd>.05?`，冷却 ${Math.ceil(cd)} 秒`:''}" title="${safeText(ability.description)}"><span>${safeText(ability.icon||'✦')}</span><b>${safeText(ability.name)}</b><small>${cd>.05?`${cd.toFixed(1)} 秒`:safeText(key)}</small></button>`;}).join('')+`<button class="active-ability dash-action" data-dash ${blocked||own.dashCd>.05?'disabled':''} aria-label="闪避"><span>➶</span><b>闪避</b><small>${own.dashCd>.05?`${own.dashCd.toFixed(1)} 秒`:gamepadConnected?'RB':safeText(keyLabel(bindings.dash))}</small></button>`);
    for(const ability of abilities){const button=$(abilityTouchIds[ability.slot]),cd=abilityCooldown(own,ability.slot);button.innerHTML=`<b>${safeText(ability.name)}</b><small>${cd>.05?`${Math.ceil(cd)} 秒`:'就绪'}</small>`;button.disabled=blocked||cd>.05;button.setAttribute('aria-label',`${ability.name}${cd>.05?`，冷却 ${Math.ceil(cd)} 秒`:''}`);}
    $('touch-dash').disabled=blocked||own.dashCd>.05;
    const path=pathDefinition(own);$('path-status').textContent=path?`${path.icon||'✧'} ${path.name} · 强化 ${own.pathLevel} / 3 ↗`:'✧ 升级选择角色专属方向 ↗';
    $('xp-label').textContent=own.dead?'已倒地 · 等待队友攻击救援':`等级 ${own.level} · ${Math.floor(own.xp)} / ${own.nextXp} 星露${own.shield>0?` · 护盾 ${Math.ceil(own.shield)}`:''}`;$('xp-fill').style.width=`${clamp(own.xp/own.nextXp*100,0,100)}%`;
  }
  let pauseText='';if(!online)pauseText='与营地的连接暂时中断，正在重连…';else if(state.disconnected||state.pauseReason==='disconnected'||room?.players.some(p=>!p.connected))pauseText='等待同行的朋友重新连接…';else if(state.pauseReason==='camp')pauseText='中央营地休整中 · 全场时间停止，离开内圈继续';else if(state.pauseReason==='manual')pauseText=(state.pausedBy||[]).some(p=>p.id===playerId)?'正在休整 · 点击菜单继续冒险':`伙伴正在休整，战斗已暂停。${(state.pausedBy||[]).map(p=>p.name).join('、')}`;else if(state.paused&&!own?.choices?.length)pauseText='伙伴正在选择新的力量，请稍候。';show('pause-banner',!!pauseText&&!own?.choices?.length);$('pause-banner').textContent=pauseText;
}
function showResult(result){$('result-experience').textContent=`存入旅费 ＋${result.bankedCoins||0} · 结算铭文 ＋${result.runes||0}`;lastResult=result;continuing=false;pauseIntent=null;clearControls();show('skill-guide-modal',false);show('bestiary-modal',false);show('controls-modal',false);listeningFor=null;renderResultActions();show('choice-modal',false);show('game-menu-modal',false);show('result-modal');$('result-title').textContent=result.victory?'这一程，繁花相送':'休整片刻，再赴山海';$('result-emblem').textContent=result.victory?'✧':'☾';$('result-description').textContent=result.victory?'八只Boss全部击败，四季重归安宁。':result.settlement==='abandoned'?'旅程中途结束，未消费收入按 50% 存入旅费。':result.time>=720?'12分钟已到，八只Boss尚未全部击败；本局失败，未消费收入仍会保留。':'战败也会完整保存本局真正赚到且未消费的金币。';$('result-time').textContent=formatTime(result.time);$('result-kills').textContent=(result.kills||0).toLocaleString();$('result-coins').textContent=`${result.bossKills||0} / 8`;$('result-unlock').textContent=result.settlement==='abandoned'?'中途退出只存入未消费收入的 50%；420 起始金币永远不会进入永久旅费。':'本局赚取且未花掉的金币已存为旅费；420 起始金币不会存入。';tone(result.victory?660:220,.5,'sine',.07);}
async function copyText(text,message){try{await navigator.clipboard.writeText(text);toast(message);}catch{const area=document.createElement('textarea');area.value=text;area.style.cssText='position:fixed;opacity:0';document.body.append(area);area.select();const ok=document.execCommand('copy');area.remove();toast(ok?message:'未能复制，请手动选取页面上的内容。',!ok);}}
function createJourney(solo){if(selectedStage>(profile.unlockedStage||0))return;pendingAction=true;pendingSolo=solo;if(!send({type:'create',stage:selectedStage,difficulty,character})){pendingAction=false;pendingSolo=false;}renderProfile();}

 $('stage-list').addEventListener('click',event=>{const button=event.target.closest('[data-stage]');if(!button)return;selectedStage=Number(button.dataset.stage);renderStages();if(selectedStage>(profile.unlockedStage||0))toast('通关前一关，即可解锁这段旅程。');});
$('difficulty-options').addEventListener('click',event=>{const button=event.target.closest('[data-difficulty]');if(button){difficulty=button.dataset.difficulty;renderDifficulties();}});
document.querySelectorAll('[data-character]').forEach(button=>{button.addEventListener('click',()=>{character=button.dataset.character;storage.set('seasons-character',character);renderCharacters();renderProfile();});if(button.matches('.portrait-wrap'))button.addEventListener('keydown',event=>{if(event.key==='Enter'||event.key===' '){event.preventDefault();button.click();}});});
$('create-btn').onclick=()=>createJourney(false);$('practice-btn').onclick=()=>createJourney(true);
$('join-btn').onclick=()=>{const code=$('room-code').value.trim().toUpperCase();if(!code)return toast('先输入朋友发来的房间码。');pendingAction=send({type:'join',code,character});renderProfile();};$('room-code').addEventListener('keydown',event=>{if(event.key==='Enter')$('join-btn').click();});
$('upgrade-btn').onclick=()=>{renderShop();show('shop-modal');};
$('camp-btn').onclick=()=>{if(state?.shopReady&&!(state.shopCooldowns?.[playerId]>0)){clearControls();send({type:'campVisit',open:true});}};
$('shop-modal').addEventListener('click',event=>{
 const filter=event.target.closest('[data-forge-season]');if(filter){forgeSeason=filter.dataset.forgeSeason;renderShop();return;}
 const metaFilter=event.target.closest('[data-meta-shop]');if(metaFilter){shopFilter=metaFilter.dataset.metaShop;renderShop();return;}
 const metaSeason=event.target.closest('[data-meta-season]');if(metaSeason){forgeSeason=metaSeason.dataset.metaSeason;renderShop();return;}
 const button=event.target.closest('[data-camp-action],[data-star],[data-permanent-buy],[data-permanent-season],[data-recovery-upgrade]');if(!button||button.disabled||shopBusy)return;
 const action=button.dataset.star?{type:'starUpgrade',character:button.dataset.star}:button.hasAttribute('data-permanent-buy')?{type:'permanent',action:'buyGear',slot:button.dataset.slot,season:forgeSeason}:button.hasAttribute('data-permanent-season')?{type:'permanent',action:'setSeason',slot:button.dataset.slot,season:forgeSeason}:button.hasAttribute('data-recovery-upgrade')?{type:'permanent',action:'recoveryUpgrade'}:{type:'camp',action:button.dataset.campAction,slot:button.dataset.slot,itemId:button.dataset.item,season:forgeSeason};
 shopBusy=send(action)?action:false;renderShop();
});
$('ready-btn').onclick=()=>send({type:'ready',ready:!room?.players.find(p=>p.id===playerId)?.ready});$('start-btn').onclick=()=>send({type:'start'});$('leave-lobby').onclick=()=>send({type:'leave'});$('result-back').onclick=()=>{if(!send({type:'leave'}))resetToMenu();};
$('copy-code').onclick=()=>room&&copyText(room.code,'房间码已复制，发给你的朋友吧。');
$('copy-invite').onclick=async()=>{if(!room)return;try{const data=await fetch('/api/info',{cache:'no-store'}).then(r=>r.json());publicUrl=data.publicUrl||'';}catch{}const local=/^(localhost|127\.|\[::1\]|192\.168\.|10\.|172\.(1[6-9]|2\d|3[01])\.)/.test(location.hostname);const url=publicUrl||(!local?location.origin:'');if(!url)return toast('请先在游戏文件夹中双击“互联网联机.cmd”，启动公网入口后再复制邀请。',true);copyText(`一起玩《四季同行》！\n打开 ${url}/?room=${encodeURIComponent(room.code)}\n房间码：${room.code}\n选好角色后加入房间，准备好就出发。`,'互联网邀请已复制，发送给朋友即可。');};
$('settings-btn').onclick=()=>{$('player-name').value=profile.name||'';show('settings-modal');};$('help-btn').onclick=()=>show('help-modal');$('game-menu-btn').onclick=openRest;$('quit-run').onclick=()=>send({type:'abandon'});
$('home-settings-menu').addEventListener('click',event=>{if(event.target.closest('button')){$('home-settings-menu').open=false;if(homePadPhase==='settings'){homePadPhase='action';homePadActionIndex=3;}}});
for(const [slot,id] of Object.entries(abilityTouchIds))$(id).onclick=()=>useAbility(slot);$('signal-btn').onclick=()=>signalHere();
$('character-detail').onclick=event=>{if(event.target.closest('[data-open-character-guide]'))openSkillGuide();};
$('path-status').onclick=()=>{openRest();openSkillGuide();};
canvas.addEventListener('contextmenu',event=>{event.preventDefault();signalHere(camera.x+(event.clientX-viewport.w/2)/viewport.scale,camera.y+(event.clientY-viewport.h/2)/viewport.scale);});
const screenToWorld=event=>({x:camera.x+(event.clientX-viewport.w/2)/viewport.scale,y:camera.y+(event.clientY-viewport.h/2)/viewport.scale});
canvas.addEventListener('mousemove',event=>{mouseScreen={x:event.clientX,y:event.clientY};if(!state)return;const w=screenToWorld(event);mouseWorld={x:clamp(w.x,0,state.world.width),y:clamp(w.y,0,state.world.height)};gamepadAimVector=null;});
canvas.addEventListener('click',event=>{if(!state||state.status!=='playing')return;const w=screenToWorld(event);const enemy=[...state.enemies,...state.players.filter(p=>p.dead&&p.id!==playerId)].reverse().find(e=>(e.hp>0||e.dead)&&Math.hypot(e.x-w.x,e.y-w.y)<(e.radius||15)+8);send({type:'target',targetId:enemy?enemy.id:null});});
$('quality-mode').onchange=event=>{qualityMode=event.target.value;storage.set('seasons-quality',qualityMode);performanceMode=qualityMode==='performance';lowFrames=0;highFrames=0;adaptiveQuality.reset();resize();};
$('reduced-motion').checked=reducedMotion;$('screen-shake').checked=screenShake;document.documentElement.dataset.reducedMotion=String(reducedMotion);
$('reduced-motion').onchange=e=>{reducedMotion=e.target.checked;presentationOptions.reducedMotion=reducedMotion;document.documentElement.dataset.reducedMotion=String(reducedMotion);storage.set('seasons-reduced-motion',reducedMotion?'on':'off');};
$('screen-shake').onchange=e=>{screenShake=e.target.checked;storage.set('seasons-screen-shake',screenShake?'on':'off');};
$('controls-btn').onclick=openControls;$('rest-controls-btn').onclick=openControls;
$('key-bindings').onclick=event=>{const button=event.target.closest('[data-bind]');if(button){listeningFor=button.dataset.bind;renderBindings();}};
$('binding-cancel').onclick=()=>{listeningFor=null;renderBindings();};$('binding-reset').onclick=()=>{bindings={...defaultBindings};storage.set('seasons-bindings',JSON.stringify(bindings));listeningFor=null;clearControls();renderBindings();toast('已恢复默认按键。');};
$('music-toggle').onclick=()=>{musicOn=!musicOn;storage.set('seasons-music',musicOn?'on':'off');unlockAudio();music?.update();renderMusicSettings();};
$('music-volume').oninput=event=>{musicVolume=Number(event.target.value)/100;storage.set('seasons-music-volume',String(Math.round(musicVolume*100)));unlockAudio();music?.update();renderMusicSettings();};
$('bestiary-btn').onclick=openBestiary;$('rest-bestiary-btn').onclick=openBestiary;$('bestiary-filters').onclick=event=>{const b=event.target.closest('[data-bestiary-season]');if(b){bestiarySeason=b.dataset.bestiarySeason;renderBestiary();}};
$('skill-guide-btn').onclick=openSkillGuide;$('rest-guide-btn').onclick=openSkillGuide;
$('result-next').onclick=()=>continueJourney(true);$('result-retry').onclick=()=>continueJourney(false);
$('skill-bar').addEventListener('click',event=>{if(event.target.closest('[data-skill]')){openRest();openSkillGuide();}});
$('ability-bar').addEventListener('click',event=>{const ability=event.target.closest('[data-ability]');if(ability){useAbility(ability.dataset.ability);return;}if(event.target.closest('[data-dash]')){inputDash=true;sendInput(true);}});
$('save-name').onclick=()=>{const name=$('player-name').value.trim();if(!name)return toast('给旅人起个名字吧。');if(send({type:'rename',name})){storage.set('seasons-name',name);toast('旅人名字已保存。');}};
$('export-token').onclick=()=>token?copyText(token,'恢复口令已复制，请自己妥善保存。'):toast('连接营地后才能保存口令。',true);
$('import-token').onclick=()=>{const value=$('recovery-token').value.trim();if(value.length<16||value.length>256)return toast('请粘贴完整的恢复口令。',true);switchIdentity(value);};$('new-profile').onclick=()=>switchIdentity(null);
const DEV_PASSWORD=globalThis.SEASONS_DEV_CODE || '';
$('dev-enter').onclick=()=>{if(DEV_PASSWORD && $('dev-password').value.trim()===DEV_PASSWORD){$('dev-gate').classList.add('hidden');$('dev-panel').classList.remove('hidden');toast('已进入开发者模式。');}else{toast('密码错误。',true);}};
$('dev-password').addEventListener('keydown',event=>{if(event.key==='Enter')$('dev-enter').click();});
$('unlock-all-btn').onclick=()=>{if(send({type:'unlock',password:DEV_PASSWORD}))toast('已解锁全部关卡与装备，回到营地即可选择任意关卡、穿戴任意装备。');};
$('choice-cards').addEventListener('click',event=>{const button=event.target.closest('[data-choice]');if(button)chooseCard(button.dataset.choice);});
$('reroll-choice').onclick=()=>{if(!$('reroll-choice').disabled&&choiceWaitMs()===0){choiceSignature='';send({type:'rerollChoice'});}};
document.querySelectorAll('[data-close]').forEach(button=>button.onclick=()=>closeDialog(button.dataset.close));
document.querySelector('.brand').onclick=event=>{event.preventDefault();scrollTo({top:0,behavior:'smooth'});};
document.querySelectorAll('.modal').forEach(modal=>modal.addEventListener('click',event=>{if(event.target===modal&&['settings-modal','help-modal','game-menu-modal','skill-guide-modal','bestiary-modal','controls-modal','shop-modal'].includes(modal.id))closeDialog(modal.id);}));
function unlockAudio(){if(!audioContext){const Audio=window.AudioContext||window.webkitAudioContext;if(Audio)audioContext=new Audio();}if(audioContext&&!combatAudio)combatAudio=new CombatAudio(audioContext,()=>({enabled:soundOn,volume:soundVolume,hidden:document.hidden,paused:!!state?.paused}));if(audioContext&&!music)music=createMusic(audioContext,()=>({season:musicSeason(),enabled:musicOn,volume:musicVolume,hidden:document.hidden,playing:state?.status==='playing',rest:!!state?.paused,camp:!!me()?.inCamp,stage:state?.stage??selectedStage,boss:state?.status==='playing'?nearbyBoss():null}));if(audioContext?.state==='suspended')audioContext.resume().then(()=>music?.update()).catch(()=>{});}
function tone(frequency,duration,type='sine',volume=.04){if(!soundOn||!audioContext||audioContext.state!=='running')return;const osc=audioContext.createOscillator(),gain=audioContext.createGain(),now=audioContext.currentTime;osc.type=type;osc.frequency.setValueAtTime(frequency,now);osc.frequency.exponentialRampToValueAtTime(Math.max(40,frequency*.6),now+duration);gain.gain.setValueAtTime(Math.max(.0001,volume*soundVolume),now);gain.gain.exponentialRampToValueAtTime(.001,now+duration);osc.connect(gain);gain.connect(audioContext.destination);osc.start(now);osc.stop(now+duration);}
$('sound-btn').onclick=()=>{soundOn=!soundOn;storage.set('seasons-sound',soundOn?'on':'off');$('sound-btn').textContent=soundOn?'♫':'♪';$('sound-btn').style.opacity=soundOn?'1':'.4';renderSoundSettings();toast(soundOn?'音效已开启':'音效已关闭');};document.addEventListener('pointerdown',unlockAudio);document.addEventListener('keydown',unlockAudio);
function renderSoundSettings(){$('combat-sound-toggle').textContent=soundOn?'攻击音效：开':'攻击音效：关';$('combat-sound-toggle').setAttribute('aria-pressed',String(soundOn));$('combat-volume').value=Math.round(soundVolume*100);$('combat-volume-label').textContent=Math.round(soundVolume*100)+'%';}
 $('combat-sound-toggle').onclick=()=>{$('sound-btn').click();unlockAudio();};$('combat-volume').oninput=e=>{soundVolume=Number(e.target.value)/100;storage.set('seasons-sound-volume',String(Math.round(soundVolume*100)));renderSoundSettings();};renderSoundSettings();
function isTyping(event){return /^(INPUT|TEXTAREA|SELECT)$/.test(event.target?.tagName||'');}
const gamepadModalIds=['shop-modal','controls-modal','skill-guide-modal','bestiary-modal','settings-modal','help-modal','game-menu-modal'];
function activeGamepadModal(){return gamepadModalIds.map($).find(modal=>!modal.classList.contains('hidden'))||null;}
function visibleGamepadFocusables(scope=activeGamepadModal()){const root=scope||document;return [...root.querySelectorAll('button:not(:disabled),a[href],select:not(:disabled),input:not(:disabled),[tabindex="0"]')].filter(el=>el.getClientRects().length&&!el.closest('.hidden'));}
function gamepadFocusTarget(node){document.querySelectorAll('.gamepad-focused').forEach(item=>item.classList.remove('gamepad-focused'));if(!node)return;node.classList.add('gamepad-focused');node.focus();}
function focusModalInitial(modal){if(!gamepadConnected||!modal)return;const items=visibleGamepadFocusables(modal),preferred=items.find(item=>!item.matches('.close-button'))||items[0];if(preferred)gamepadFocusTarget(preferred);}
function captureModalFocus(modal){const items=visibleGamepadFocusables(modal),index=items.indexOf(document.activeElement),node=index>=0?document.activeElement:null;return{active:index>=0,index:Math.max(0,index),key:node?Object.entries(node.dataset).sort(([a],[b])=>a.localeCompare(b)).map(([key,value])=>`${key}=${value}`).join('&'):''};}
function restoreModalFocus(modal,saved){if(!gamepadConnected||!saved?.active||!modal||modal.classList.contains('hidden'))return;const items=visibleGamepadFocusables(modal);if(!items.length)return;const keyed=saved.key&&items.find(item=>Object.entries(item.dataset).sort(([a],[b])=>a.localeCompare(b)).map(([key,value])=>`${key}=${value}`).join('&')===saved.key);gamepadFocusTarget(keyed||items[Math.min(saved.index,items.length-1)]);}
function moveGamepadFocus(direction,scope=activeGamepadModal()){const items=visibleGamepadFocusables(scope);if(!items.length)return;const current=items.indexOf(document.activeElement),index=current<0?0:current,next=Math.max(0,Math.min(index+direction,items.length-1));gamepadFocusTarget(items[next]);}
function gamepadConfirm(scope=activeGamepadModal()){const items=visibleGamepadFocusables(scope);let active=items.includes(document.activeElement)?document.activeElement:items[0];if(!active)return;gamepadFocusTarget(active);if(active.matches('button,a[href]'))active.click();}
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
    if(frame.pressed.has(GAMEPAD_BUTTONS.confirm)){cards[homePadCharacterIndex].click();homePadPhase='action';homePadActionIndex=0;focusHomePadTarget(actions[0]);$('gamepad-menu-hint').textContent='已选角色。再次按 A 创建双人旅程；向下可选独自练习；按 B 返回选人。';}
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
  const cards=[...$('choice-cards').querySelectorAll('[data-choice]')];if(!cards.length)return;
  choiceGamepadIndex=Math.min(choiceGamepadIndex,cards.length-1);
  const wasLocked=cards[choiceGamepadIndex].disabled;refreshChoiceGate();
  const selected=cards[choiceGamepadIndex];if(wasLocked&&!selected.disabled)gamepadFocusTarget(selected);
  const input=choiceFrameInput(frame,previousChoiceNavigation,choiceGamepadIndex,cards.length,selected.disabled);previousChoiceNavigation=input.previousNavigation;
  if(input.selection!==choiceGamepadIndex){choiceGamepadIndex=input.selection;const next=cards[choiceGamepadIndex];if(!next.disabled)gamepadFocusTarget(next);cards.forEach((card,index)=>{card.setAttribute('aria-pressed',String(index===choiceGamepadIndex));card.classList.toggle('gamepad-focused',index===choiceGamepadIndex);});}
  cards.forEach((card,index)=>{card.setAttribute('aria-pressed',String(index===choiceGamepadIndex));card.classList.toggle('gamepad-focused',gamepadConnected&&index===choiceGamepadIndex);});
  if(input.confirm){const choice=cards[choiceGamepadIndex];if(choice&&!choice.disabled)chooseCard(choice.dataset.choice);}
}
let previousModalNavigation={},gamepadModalOwner=null;
let choiceGamepadIndex=0,previousChoiceNavigation={};
function pollGamepad(){
  const frame=readGamepadFrame(navigator.getGamepads?.()||[],gamepadButtons);lastGamepadFrame=frame;
  gamepadButtons=frame.buttons;
  const pad=frame.pad;
  if(!pad){gamepadMove={x:0,y:0};if(gamepadConnected||gamepadStatus!=='未连接手柄'){gamepadConnected=false;gamepadAimVector=null;gamepadStatus='未连接手柄';lastGamepadButtonDiagnostic='';renderGamepadStatus();if(state)updateHud();sendInput(true);}return;}
  const mapping=pad.mapping==='standard'?'标准按键布局':`原始布局 · mapping=${pad.mapping||'空'} · 按钮按序号读取`;
  const status=`已连接：${pad.id||'游戏手柄'} · ${mapping}`;if(status!==gamepadStatus||!gamepadConnected){const firstConnect=!gamepadConnected;gamepadConnected=true;gamepadStatus=status;renderGamepadStatus();if(state)updateHud();if(firstConnect&&pad.mapping!=='standard')toast('手柄未报告标准布局：按键按浏览器序号识别。可在按键与声音设置查看按键8、9及最近输入诊断。',true);}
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
  const gameplayActive=state?.status==='playing'&&online&&!me()?.dead&&!me()?.choices?.length;
  if(gameplayActive){
    if(frame.pressed.has(GAMEPAD_BUTTONS.attack))sendInput(true,{attack:true});
    if(frame.pressed.has(GAMEPAD_BUTTONS.dodge)){inputDash=true;sendInput(true);}
    if(frame.pressed.has(GAMEPAD_BUTTONS.target))gamepadTarget();
    if(frame.pressed.has(GAMEPAD_BUTTONS.abilityPrimary))useAbility('primary');
    if(frame.pressed.has(GAMEPAD_BUTTONS.abilitySecondary))useAbility('secondary');
    if(frame.pressed.has(GAMEPAD_BUTTONS.abilityUtility))useAbility('utility');
    if(frame.pressed.has(GAMEPAD_BUTTONS.campTrade)){const action=selectButtonAction(me(),{shopReady:state.shopReady,cooldown:state.shopCooldowns?.[playerId]||0});if(action==='open-trade'){clearControls();send({type:'campVisit',open:true});}else if(action==='return-to-camp')toast('请先回到中央营地圈内，再按 View/Select 打开商人与锻造。',true);else if(action==='wait-party')toast('请等待所有旅人存活并回到中央营地后再交易。',true);else if(action==='cooldown')toast(`商店仍在冷却 ${state.shopCooldowns[playerId]} 秒，请稍后再试。`,true);}
  }else if(frame.pressed.has(GAMEPAD_BUTTONS.confirm)){gamepadConfirm();}
  if(frame.pressed.has(GAMEPAD_BUTTONS.pause)&&state?.status==='playing'){if($('game-menu-modal').classList.contains('hidden'))openRest();else closeRest();}
  if(frame.pressed.has(GAMEPAD_BUTTONS.cancel)&&!gameplayActive)gamepadCloseOrSignal();
  sendInput();
}
window.addEventListener('gamepadconnected',()=>pollGamepad());
window.addEventListener('gamepaddisconnected',()=>pollGamepad());
setInterval(pollGamepad,33);
document.addEventListener('keydown',event=>{
  if(isTyping(event))return;
  if(event.code==='Escape'){
    for(const id of ['shop-modal','controls-modal','skill-guide-modal','bestiary-modal','settings-modal','help-modal'])if(!$(id).classList.contains('hidden')){event.preventDefault();closeDialog(id);clearControls();return;}
  }
  if(['shop-modal','controls-modal','skill-guide-modal','bestiary-modal','settings-modal','help-modal'].some(id=>!$(id).classList.contains('hidden')))return;
  if(state&&['Space','ArrowUp','ArrowDown','ArrowLeft','ArrowRight',...Object.values(bindings)].includes(event.code))event.preventDefault();
  if(event.code===bindings.pause&&state&&room?.status==='playing'&&!me()?.choices?.length){
    if(event.repeat)return;if($('game-menu-modal').classList.contains('hidden'))openRest();else closeRest();clearControls();return;
  }
  if(state&&me()?.choices?.length){if(['Digit1','Digit2','Digit3'].includes(event.code))chooseCard(me().choices[Number(event.code.slice(-1))-1]?.id);return;}
  const abilitySlot=Object.keys(abilityBindings).find(slot=>event.code===bindings[abilityBindings[slot]]);if(abilitySlot&&!event.repeat){useAbility(abilitySlot);return;}if(event.code===bindings.signal&&!event.repeat){signalHere();return;}
  if(event.repeat)return;if(event.code===bindings.dash)inputDash=true;keys.add(event.code);sendInput(true);
});
document.addEventListener('keyup',event=>{keys.delete(event.code);sendInput(true);});window.addEventListener('blur',()=>{keys.clear();joystickInput={x:0,y:0};gamepadMove={x:0,y:0};gamepadButtons.clear();inputDash=false;sendInput(true);});document.addEventListener('visibilitychange',()=>{if(document.hidden){keys.clear();inputDash=false;gamepadMove={x:0,y:0};gamepadButtons.clear();sendInput(true);}});
let joystickPointer=null,joystickOrigin={x:0,y:0};const joystick=$('joystick');joystick.addEventListener('pointerdown',event=>{event.preventDefault();joystickPointer=event.pointerId;joystick.setPointerCapture(event.pointerId);const box=joystick.getBoundingClientRect();joystickOrigin={x:box.x+box.width/2,y:box.y+box.height/2};moveJoystick(event);});joystick.addEventListener('pointermove',event=>{if(event.pointerId===joystickPointer)moveJoystick(event);});function moveJoystick(event){const x=event.clientX-joystickOrigin.x,y=event.clientY-joystickOrigin.y,length=Math.hypot(x,y),factor=length>37?37/length:1;joystickInput={x:x*factor/37,y:y*factor/37};$('joystick-thumb').style.transform=`translate(${x*factor}px,${y*factor}px)`;sendInput();}function clearJoystick(){joystickPointer=null;joystickInput={x:0,y:0};$('joystick-thumb').style.transform='';sendInput(true);}joystick.addEventListener('pointerup',clearJoystick);joystick.addEventListener('pointercancel',clearJoystick);$('touch-dash').addEventListener('pointerdown',event=>{event.preventDefault();inputDash=true;sendInput(true);});
let lastInput='';function sendInput(force=false,extra={}){
  if(!state||state.status!=='playing'||!online)return;let x=0,y=0;
  const blocked=!$('shop-modal').classList.contains('hidden')||!$('controls-modal').classList.contains('hidden')||state.paused&&state.pauseReason!=='camp'||me()?.dead||me()?.choices?.length||!$('skill-guide-modal').classList.contains('hidden')||!$('game-menu-modal').classList.contains('hidden')||document.hidden;
  if(!blocked){x=(held('right')?1:0)-(held('left')?1:0)+joystickInput.x+gamepadMove.x;y=(held('down')?1:0)-(held('up')?1:0)+joystickInput.y+gamepadMove.y;}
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
for(const char of ['shade','bloom','gale','blade'])loadImage(`hero-${char}`,`/assets/hero-${char}.png`);
fetch('/assets/manifest.json').then(r=>r.json()).then(data=>{assets.manifest=data;}).catch(()=>{});
loadImage('cursor-normal','/assets/cursor-normal.png');
loadImage('cursor-aim','/assets/cursor-aim.png');
fetch('/assets/cursor-manifest.json').then(r=>r.json()).then(data=>{assets.cursorManifest=data;}).catch(()=>{});
const decorations=WORLD_DECORATIONS;
const decorationTileSize=512,decorationBuckets=new Map(),decorationOrder=new Map();let terrainDecorationView=null;
for(const [index,d] of decorations.entries()){const key=`${Math.floor(d.x/decorationTileSize)},${Math.floor(d.y/decorationTileSize)}`;let bucket=decorationBuckets.get(key);if(!bucket)decorationBuckets.set(key,bucket=[]);bucket.push(d);decorationOrder.set(d,index);}
function decorationsForTile(bounds,padding=160){const found=[];for(let y=Math.floor((bounds.y-padding)/decorationTileSize);y<=Math.floor((bounds.y+bounds.height+padding)/decorationTileSize);y++)for(let x=Math.floor((bounds.x-padding)/decorationTileSize);x<=Math.floor((bounds.x+bounds.width+padding)/decorationTileSize);x++){const bucket=decorationBuckets.get(`${x},${y}`);if(bucket)found.push(...bucket);}found.sort((a,b)=>decorationOrder.get(a)-decorationOrder.get(b));return found;}
function resize(){viewport={w:innerWidth,h:innerHeight,dpr:Math.min(devicePixelRatio||1,performanceMode?1:2),scale:clamp(innerWidth/1300,.72,1.2)};canvas.width=Math.round(viewport.w*viewport.dpr);canvas.height=Math.round(viewport.h*viewport.dpr);ctx.setTransform(viewport.dpr,0,0,viewport.dpr,0,0);}
window.addEventListener('resize',resize);resize();
function circle(x,y,r,fill,stroke,width=1){ctx.beginPath();ctx.arc(x,y,r,0,TAU);if(fill){ctx.fillStyle=fill;ctx.fill();}if(stroke){ctx.strokeStyle=stroke;ctx.lineWidth=width;ctx.stroke();}}
function ellipse(x,y,rx,ry,fill){ctx.beginPath();ctx.ellipse(x,y,rx,ry,0,0,TAU);ctx.fillStyle=fill;ctx.fill();}
function line(x,y,x2,y2,color,width=1){ctx.strokeStyle=color;ctx.lineWidth=width;ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(x2,y2);ctx.stroke();}
function diamond(x,y,r,color){ctx.fillStyle=color;ctx.beginPath();ctx.moveTo(x,y-r);ctx.lineTo(x+r*.65,y);ctx.lineTo(x,y+r);ctx.lineTo(x-r*.65,y);ctx.closePath();ctx.fill();}
function star(x,y,r,color,points=4,rotation=0){ctx.fillStyle=color;ctx.beginPath();for(let i=0;i<points*2;i++){const angle=i*Math.PI/points+rotation-Math.PI/2,dist=i%2?r*.3:r;const px=x+Math.cos(angle)*dist,py=y+Math.sin(angle)*dist;i?ctx.lineTo(px,py):ctx.moveTo(px,py);}ctx.closePath();ctx.fill();}
function movementInput(){
  if(!state||state.paused&&state.pauseReason!=='camp'||document.hidden||!online||me()?.dead||['controls-modal','skill-guide-modal','bestiary-modal','game-menu-modal','shop-modal'].some(id=>!$(id).classList.contains('hidden')))return{x:0,y:0};
  let x=(held('right')?1:0)-(held('left')?1:0)+joystickInput.x+gamepadMove.x,y=(held('down')?1:0)-(held('up')?1:0)+joystickInput.y+gamepadMove.y;const length=Math.hypot(x,y);if(length>1){x/=length;y/=length;}return{x,y};
}
function position(entity,dt){const local=entity.id===playerId;return motion.sample(entity,previousFrame,dt,{local,input:local?frameInput:{x:0,y:0},paused:!online||state.paused&&state.pauseReason!=='camp'});}

function inView(x,y,padding=120){return Math.abs(x-camera.x)<viewport.w/viewport.scale/2+padding&&Math.abs(y-camera.y)<viewport.h/viewport.scale/2+padding;}
function spawnParticles(x,y,color,count){for(let i=0;i<count&&particles.length<(performanceMode?140:350);i++){const angle=Math.random()*TAU,speed=20+Math.random()*65;particles.push({x,y,vx:Math.cos(angle)*speed,vy:Math.sin(angle)*speed-12,life:.35+Math.random()*.35,max:.7,color,r:1.5+Math.random()*3});}}
function canvasSurface(w,h){const c=document.createElement('canvas');c.width=w;c.height=h;return c;}
function terrainVisible(x,y,padding=160){return !terrainBounds||x>=terrainBounds.x-padding&&x<=terrainBounds.x+terrainBounds.width+padding&&y>=terrainBounds.y-padding&&y<=terrainBounds.y+terrainBounds.height+padding;}
function getGroundTexture(){if(groundTexture)return groundTexture;groundTexture=canvasSurface(300,200);const c=groundTexture.getContext('2d'),pixels=c.createImageData(300,200),colors=REGIONS.map(r=>r.color);
 for(let y=0;y<200;y++)for(let x=0;x<300;x++){const hex=mixColor(x/299*WORLD.width,y/199*WORLD.height,colors),i=(y*300+x)*4;for(let k=0;k<3;k++)pixels.data[i+k]=parseInt(hex.slice(1+k*2,3+k*2),16);pixels.data[i+3]=255;}c.putImageData(pixels,0,0);return groundTexture;}
function drawCachedWorld(){
 if(!terrainTiles){terrainCache=canvasSurface(300,200);terrainCache.getContext('2d').drawImage(getGroundTexture(),0,0,300,200);terrainTiles=new TerrainTiles({width:WORLD.width,height:WORLD.height,createSurface:canvasSurface,paint:(surface,bounds)=>{
  const saved=ctx;try{ctx=surface.getContext('2d');ctx.translate(-bounds.x,-bounds.y);buildingTerrain=true;terrainBounds=bounds;terrainDecorationView=decorationsForTile(bounds);drawTerrain(0);drawScenery(0);if(terrainVisible(CAMP.x,CAMP.y,250))drawCamp();}finally{ctx=saved;buildingTerrain=false;terrainBounds=null;terrainDecorationView=null;}
 }});}
 ctx.drawImage(getGroundTexture(),0,0,WORLD.width,WORLD.height);
 const hw=viewport.w/viewport.scale/2,hh=viewport.h/viewport.scale/2;terrainTiles.draw(ctx,{left:camera.x-hw,top:camera.y-hh,right:camera.x+hw,bottom:camera.y+hh},2);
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
 const art=campArt();
 if(art){const height=236,width=art.crop[2]/art.crop[3]*height;ctx.drawImage(art.image,...art.crop,-width/2,-height/2-2,width,height);}
 else{
  // Asset-load fallback keeps the camp usable on old or incomplete installs.
  ctx.fillStyle='#746650';ctx.fillRect(-105,-63,7,53);ctx.fillRect(-40,-63,7,53);ctx.fillStyle='#6c967f';ctx.beginPath();ctx.moveTo(-122,-62);ctx.lineTo(-72,-107);ctx.lineTo(-22,-62);ctx.closePath();ctx.fill();
  ctx.fillStyle='#dcc99b';ctx.fillRect(-108,-22,74,14);ellipse(76,-31,34,17,'#726954');ctx.fillStyle='#4b5759';ctx.fillRect(58,-49,36,17);ctx.fillRect(69,-35,15,20);
 }
 ctx.textAlign='center';ctx.font='bold 15px sans-serif';ctx.fillStyle='#364b40';ctx.fillText('中央营地',0,-139);ctx.font='12px sans-serif';ctx.fillText('商人',-73,84);ctx.fillText('锻造师',76,84);ctx.fillText('踏入此圈 · 全场时间暂停',0,119);ctx.restore();
}
function drawExplorationSites(t){
 const own=me();if(!own)return;
 for(const site of catalog.explorationSites||[]){
  if(!inView(site.x,site.y,130))continue;
  const status=state.monuments?.find(item=>item.id===site.id)||{},ready=!status.active&&!status.cooldown,progress=clamp((own.explorationProgress?.[site.id]||0)/2,0,1),color=REGIONS.find(r=>r.id===site.season)?.color||'#d9d2a7';
  ctx.save();ctx.translate(site.x,site.y);ellipse(0,31,55,16,'#24392945');ctx.globalAlpha=ready?1:.62;const art=explorationArt(site.season);if(art){const height=125,width=art.crop[2]/art.crop[3]*height;ctx.drawImage(art.image,...art.crop,-width/2,-height+35,width,height);}else{ctx.fillStyle=ready?'#8d8269':'#7f9279';ctx.beginPath();ctx.moveTo(-17,19);ctx.lineTo(-13,-31);ctx.lineTo(0,-44);ctx.lineTo(14,-30);ctx.lineTo(18,19);ctx.closePath();ctx.fill();ctx.strokeStyle=ready?color:'#dce8c5';ctx.lineWidth=3;ctx.stroke();}ctx.globalAlpha=1;
  if(progress>0&&ready){ctx.strokeStyle='#f5efc8';ctx.lineWidth=5;ctx.beginPath();ctx.arc(0,0,45,-Math.PI/2,-Math.PI/2+TAU*progress);ctx.stroke();ctx.font='bold 12px sans-serif';ctx.textAlign='center';ctx.fillStyle='#fff4cf';ctx.fillText(`${Math.ceil((2-progress*2)*10)/10}s`,0,-61);}
  const note=status.active?'守卫战斗中':status.cooldown?`${Math.floor(status.cooldown/60)}:${String(status.cooldown%60).padStart(2,'0')} 后刷新`:'停留2秒召唤Boss';ctx.font='bold 12px "Microsoft YaHei"';ctx.textAlign='center';ctx.fillStyle=ready?'#fff0c7':'#d5dfbd';ctx.shadowColor='#243929';ctx.shadowBlur=5;ctx.fillText(`${site.name} · ${note}`,0,49);ctx.shadowBlur=0;ctx.restore();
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
  if(e.hp<e.maxHp&&!boss){ctx.fillStyle='#203f324d';ctx.fillRect(-r,-r-10,r*2,3);ctx.fillStyle='#e0c59b';ctx.fillRect(-r,-r-10,r*2*clamp(e.hp/e.maxHp,0,1),3);}if(e.fieldBoss)star(0,-r-17,7,'#ffd36b',4);ctx.restore();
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
function drawPlayer(p,t,dt){const pos=position(p,dt),self=p.id===playerId,floral=p.character==='bloom',color=floral?'#e5c5ab':'#dce3bd';ctx.save();ctx.translate(pos.x,pos.y);ellipse(0,9,18,7,'#223d2e50');circle(0,4,21,null,self?'#edf0beaa':'#ead4b38a',1.4);if(p.dead){circle(0,0,29,'#1c382329','#e6d2b76b');ctx.font='25px Georgia';ctx.fillStyle='#ece4c5';ctx.textAlign='center';ctx.fillText('☾',0,7);if(p.reviveProgress){ctx.beginPath();ctx.arc(0,0,32,-Math.PI/2,-Math.PI/2+TAU*clamp(p.reviveProgress/(p.reviveRequired||200),0,1));ctx.strokeStyle='#def0b3';ctx.lineWidth=3;ctx.stroke();}ctx.font='9px sans-serif';ctx.fillText(self?'等待队友攻击救援':'点击锁定 · 攻击救援',0,-53);ctx.fillText(`${Math.floor(p.reviveProgress||0)}/${p.reviveRequired||200} · 难度${p.downCount||1}/10`,0,-39);ctx.restore();return;}
  if(p.shield>0){const color=floral?'#dfecb2':'#cdbfea';circle(0,-20,34,null,color+'aa',2);circle(0,-20,37,null,color+'35',1);for(let i=0;i<3;i++){const angle=t*1.5+i*TAU/3;star(Math.cos(angle)*33,-20+Math.sin(angle)*33,4,color,floral?5:4,angle);}}
  if(p.invulnerable>0){ctx.globalAlpha=.6+Math.sin(t*40)*.25;circle(0,-15,30,'#e1e7bd19','#e3eec275');}
  const moving=pos.blend>.05,phase=pos.phase,bob=heroPose(p,pos,t,presentationOptions).bob,redrawn=heroArt(p.character),image=redrawn?.image||assets[`hero-${p.character}`];
  if(image){drawHeroSprite(ctx,image,redrawn?.crop||heroCrop(p.character,image),p,pos,t,{...presentationOptions,artFacing:redrawn?.facing});}
  else{ctx.fillStyle=floral?'#ede7d5':'#6d7264';ctx.beginPath();ctx.moveTo(-10,-25+bob);ctx.quadraticCurveTo(-18,-10,-13,5);ctx.quadraticCurveTo(0,11,13,5);ctx.quadraticCurveTo(18,-10,10,-25+bob);ctx.fill();circle(0,-29+bob,10,floral?'#f3eddc':'#e6dec7');ctx.fillStyle=floral?'#dce4da':'#d7dbc6';ctx.beginPath();ctx.arc(0,-33+bob,11,Math.PI,TAU);ctx.fill();line(-4,-29+bob,-3,-29+bob,'#5f6052',2);line(3,-29+bob,4,-29+bob,'#5f6052',2);if(floral)star(-9,-37+bob,5,'#a7c7cd',5);else star(9,-38+bob,4,'#d3c193');}
  ctx.globalAlpha=1;ctx.font='10px "Microsoft YaHei",sans-serif';ctx.textAlign='center';ctx.shadowColor='#1a3029';ctx.shadowBlur=4;ctx.fillStyle=color;ctx.fillText(`${p.name}${self?' · 你':''}`,0,-99+bob);ctx.shadowBlur=0;
  ctx.fillStyle='#152923e6';ctx.fillRect(-30,-91+bob,60,9);ctx.fillStyle=self?'#43d675':'#49a5ff';ctx.fillRect(-29,-90+bob,58*clamp(p.hp/p.maxHp,0,1),7);ctx.strokeStyle='#f4f4e077';ctx.lineWidth=.7;ctx.strokeRect(-30,-91+bob,60,9);ctx.font='8px sans-serif';ctx.fillStyle='#ffffff';ctx.shadowColor='#10251f';ctx.shadowBlur=2;ctx.fillText(`${Math.ceil(p.hp)}/${Math.ceil(p.maxHp)}`,0,-83+bob);ctx.shadowBlur=0;
  if(p.shield>0&&p.shieldTime>0){ctx.fillStyle='#252a30e6';ctx.fillRect(-30,-78+bob,60,7);ctx.fillStyle='#a9adb5';ctx.fillRect(-29,-77+bob,58*clamp(p.shield/(p.shieldMax||p.shield),0,1),5);ctx.font='8px sans-serif';ctx.fillStyle='#ffffff';ctx.fillText(`护盾 ${Math.ceil(p.shield)}`,0,-71+bob);}
  if(self&&p.dashCd<=.05){circle(0,5,24,null,'#dae8b636',1);}
  const orbit=p.skills.find(s=>s.id==='orbit');if(orbit){const count=2+(orbit.level>=2?1:0)+(orbit.branch==='guardian'?2:0),rad=orbit.branch==='reaper'?105:75;for(let i=0;i<count;i++){const a=t*2.9+i*TAU/count;ctx.save();ctx.translate(Math.cos(a)*rad,Math.sin(a)*rad);ctx.rotate(a);star(0,0,8,'#e5e7b9');ctx.restore();}}
  ctx.restore();
}
function drawProjectile(p,t,dt){const pos=position(p,dt);p={...p,x:pos.x,y:pos.y};if(!inView(p.x,p.y))return;const r=p.radius||4,a=p.angle??Math.atan2(p.vy||0,p.vx||1);ctx.save();ctx.translate(p.x,p.y);ctx.rotate(a);if(p.enemy||p.kind==='enemy'){circle(0,0,r+3,'#a4574422');circle(0,0,r,'#bd634d','#ecd196',1);circle(-1,-1,r*.4,'#eddba9');}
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
  else if(p.kind==='seed'){circle(0,0,r+4,'#dae8aa33');ellipse(0,0,r+2,r,'#dbe7a8');line(-10,-2,0,0,'#a1c487',2);star(1,-1,3,'#f3eac2',5,t*4);}
  else if(p.kind==='wind'){ctx.strokeStyle='#edf2c6';ctx.lineWidth=2.5;ctx.beginPath();ctx.arc(-6,0,12,-1.1,1.1);ctx.stroke();ctx.strokeStyle='#d5e6b366';ctx.lineWidth=5;ctx.beginPath();ctx.arc(-9,0,13,-1,1);ctx.stroke();}
  else if(p.kind==='frost'){star(0,0,r+3,'#def7ee',6,t);}
  else{const grad=ctx.createLinearGradient(-22,0,5,0);grad.addColorStop(0,'#f3edb600');grad.addColorStop(1,'#f6eabda8');ctx.fillStyle=grad;ctx.beginPath();ctx.moveTo(-24,-2);ctx.lineTo(2,-4);ctx.lineTo(6,0);ctx.lineTo(2,4);ctx.lineTo(-24,2);ctx.fill();star(0,0,r+2,p.gilded?'#ffdb75':'#fff4c8',4,t*4);}
  ctx.restore();}
function drawArena(){const a=state.arena;if(!a||!a.progress)return;ctx.save();ctx.fillStyle='#432f5966';ctx.fillRect(0,0,state.world.width,a.top);ctx.fillRect(0,a.bottom,state.world.width,state.world.height-a.bottom);ctx.fillRect(0,a.top,a.left,a.bottom-a.top);ctx.fillRect(a.right,a.top,state.world.width-a.right,a.bottom-a.top);ctx.strokeStyle='#e9bcff';ctx.lineWidth=4;ctx.setLineDash([18,12]);ctx.strokeRect(a.left,a.top,a.right-a.left,a.bottom-a.top);ctx.restore();}
function drawEffect(e,t){
  if(drawDangerTelegraph(ctx,e,t,presentationOptions))return;
  if(['slamWarning','waveWarning','shockwave'].includes(e.kind)){
    ctx.save();const q=clamp(1-e.ttl/(e.maxTtl||1.4),0,1);
    if(e.kind==='shockwave'){circle(e.x,e.y,e.radius,null,'#ffcc9677',48);circle(e.x,e.y,e.radius,null,'#fff0ce',4);}
    else{circle(e.x,e.y,e.radius,'#d54d3933','#ffb491',3);circle(e.x,e.y,e.radius*q,null,'#ffe4c2',4);ctx.font='bold 18px sans-serif';ctx.textAlign='center';ctx.fillStyle='#fff0d7';ctx.fillText(e.kind==='slamWarning'?'飞天下砸 · 离开红圈':'全屏波 · 波纹到达时闪避',e.x,e.y-25);}
    ctx.restore();return;
  }
  if(['poisonPool','laserBeam','venomToss','petFlame','petBite','petWind','windRecall'].includes(e.kind)){
    ctx.save();
    if(e.kind==='poisonPool'){circle(e.x,e.y,e.radius,'#7cb53b55','#c6e26b',2);for(let i=0;i<5;i++){const a=t+i*TAU/5;circle(e.x+Math.cos(a)*e.radius*.55,e.y+Math.sin(a)*e.radius*.55,4,'#d3ed80');}}
    else if(e.kind==='laserBeam'){line(e.x,e.y,e.x2,e.y2,'#63e8f855',e.radius*2);line(e.x,e.y,e.x2,e.y2,'#e3ffff',5);}
    else if(e.kind==='venomToss'){const q=clamp(1-e.ttl,0,1);circle(e.x+(e.x2-e.x)*q,e.y+(e.y2-e.y)*q-Math.sin(q*Math.PI)*50,8,'#b4d65a');}
    else if(e.kind==='windRecall')circle(e.x,e.y,e.radius*(1-e.ttl/.6),null,'#b9f0e5',3);
    else {const color=e.kind==='petFlame'?'#ffbd64':e.kind==='petBite'?'#ffe5be':'#a9f4e8';line(e.x,e.y,e.x2,e.y2,color,e.kind==='petFlame'?7:2);star(e.x2,e.y2,12,color,4,t);}
    ctx.restore();return;
  }
if(!inView(e.x,e.y,250))return;const ratio=clamp(e.ttl/(e.maxTtl||.4),0,1),r=e.radius||25;ctx.save();ctx.globalAlpha=ratio;
  if(e.kind==='flower'){ctx.globalAlpha=Math.min(1,e.ttl/.6);circle(e.x,e.y,r,'#dd98c121','#f1beda99',1.5);circle(e.x,e.y,r*(.82+.07*Math.sin(t*5)) ,null,'#f5d4d855',1);for(let i=0;i<8;i++){const a=i*TAU/8;star(e.x+Math.cos(a)*r*.82,e.y+Math.sin(a)*r*.82,4,'#f6d9b5',5,a+t*.25);}ctx.translate(e.x,e.y);for(let i=0;i<6;i++){ctx.save();ctx.rotate(i*TAU/6+Math.sin(t*2)*.04);ellipse(0,-16,10,22,i%2?'#e8a9ca':'#f9d3e4');ctx.restore();}circle(0,0,10,'#fae7a5','#b89663',1.5);}
  else if(['shadowShield','petalShield'].includes(e.kind)){const color=e.kind==='petalShield'?'#dfedba':'#cfbdec',spread=r*(1.3-ratio*.3);circle(e.x,e.y,spread,color+'15',color+'99',2);for(let i=0;i<7;i++){const a=i*TAU/7+t;star(e.x+Math.cos(a)*spread,e.y+Math.sin(a)*spread,6*ratio,color,e.kind==='petalShield'?5:4,a);}}
  else if(e.kind==='shadowFan'){const angle=e.angle||0;ctx.strokeStyle='#decdf4';ctx.lineWidth=3*ratio;ctx.beginPath();ctx.arc(e.x,e.y,r*(1.4-ratio*.5),angle-.65,angle+.65);ctx.stroke();for(let i=0;i<5;i++){const a=angle-.65+i*.325;line(e.x+Math.cos(a)*r*.2,e.y+Math.sin(a)*r*.2,e.x+Math.cos(a)*r,e.y+Math.sin(a)*r,'#c9b5ea88',2);}}
  else if(e.kind==='bladeSlash'){const angle=e.angle||0,spread=r*(1.12-ratio*.12);ctx.strokeStyle='#f4d29a';ctx.lineWidth=7*ratio;ctx.beginPath();ctx.arc(e.x,e.y,spread,angle-1.25,angle+1.25);ctx.stroke();ctx.strokeStyle='#fff0ca';ctx.lineWidth=2;ctx.beginPath();ctx.arc(e.x,e.y,spread-7,angle-1.18,angle+1.18);ctx.stroke();}
  else if(['seedBurst','thornPulse','thorns'].includes(e.kind)){const spread=e.kind==='thorns'?r:r*(1.3-ratio*.4);circle(e.x,e.y,spread,'#90b65c22','#c6dd9a88',1.5);for(let i=0;i<(performanceMode?7:12);i++){const a=i*TAU/(performanceMode?7:12)+e.x;const x=e.x+Math.cos(a)*spread*.7,y=e.y+Math.sin(a)*spread*.7;line(x,y,x+Math.cos(a+.6)*9,y-12,'#bed59b',2);star(x,y-12,4,'#e7e2af',e.kind==='seedBurst'?5:3,a);}}
  else if(['enemyCast','enemyHeal','landing','gearFrost'].includes(e.kind)){
    const color=e.kind==='gearFrost'?'#c3edf4':e.kind==='enemyHeal'?'#b6d57c':'#f0bc87';circle(e.x,e.y,r*(1.3-ratio*.5),null,color,2);for(let i=0;i<6;i++){const a=i*TAU/6;star(e.x+Math.cos(a)*r*(1-ratio),e.y+Math.sin(a)*r*(1-ratio),4*ratio,color,e.kind==='gearFrost'?6:4,t);}
  }else if(e.kind==='garden'||e.kind==='bloomCast'){
    const grow=e.kind==='bloomCast'?1-ratio*.55:1;circle(e.x,e.y,r*grow,'#d6de9b16','#d9e7b578',2);
    for(let i=0;i<(performanceMode?7:12);i++){const a=i*TAU/(performanceMode?7:12)+t*.15;star(e.x+Math.cos(a)*r*grow*.82,e.y+Math.sin(a)*r*grow*.82,6,'#e8dcab',5,a);}
    circle(e.x,e.y,r*.5,null,'#e5d9b53d',1);
  }else if(e.kind==='corridor'){
    ctx.lineCap='round';line(e.x,e.y,e.x2,e.y2,'#d3dda526',r*2);line(e.x,e.y,e.x2,e.y2,'#efe6b688',2);
    for(let i=0;i<7;i++){const fraction=(i/7+t*.18)%1;star(e.x+(e.x2-e.x)*fraction,e.y+(e.y2-e.y)*fraction,5,'#e1dab4',5,t);}
  }else if(e.kind==='shadowStep'){
    for(let i=0;i<5;i++){const f=i/5;circle(e.x+(e.x2-e.x)*f,e.y+(e.y2-e.y)*f,r*(1-f*.5),'#b9a7d522','#d8cbe544',1);}line(e.x,e.y,e.x2,e.y2,'#d9c4f488',3);
  }else if(e.kind==='decoy'){
    ellipse(e.x,e.y+4,20,7,'#b6a6cd33');ctx.fillStyle='#a899c955';ctx.beginPath();ctx.moveTo(e.x,e.y-57);ctx.quadraticCurveTo(e.x-24,e.y-30,e.x-15,e.y);ctx.lineTo(e.x+15,e.y);ctx.quadraticCurveTo(e.x+24,e.y-30,e.x,e.y-57);ctx.fill();star(e.x,e.y-36,5,'#e4d5ef');
  }else if(e.kind==='combo'){
    const color=e.ice?'#c6f0f2':'#f0dfaf',spread=r*(1.5-ratio*.6);circle(e.x,e.y,spread,null,color,3*ratio);circle(e.x,e.y,spread*.7,null,color+'66',2);
    for(let i=0;i<(performanceMode?8:16);i++){const a=i*TAU/(performanceMode?8:16);star(e.x+Math.cos(a)*spread,e.y+Math.sin(a)*spread,6*ratio,color,e.ice?6:5,a+t);}
    ctx.font='600 16px "Microsoft YaHei"';ctx.textAlign='center';ctx.fillStyle=color;ctx.shadowColor='#243929';ctx.shadowBlur=5;ctx.fillText(e.label||'协作技',e.x,e.y-r*.6-(1-ratio)*22);
  }else if(e.kind==='enemyLink'){
    ctx.setLineDash([6,6]);line(e.x,e.y,e.x2,e.y2,'#e8a78e',2);ctx.setLineDash([]);ctx.font='11px "Microsoft YaHei"';ctx.textAlign='center';ctx.fillStyle='#ffe0b3';ctx.fillText(e.label,(e.x+e.x2)/2,(e.y+e.y2)/2-15);
  }else if(e.kind==='shieldBlock'||e.kind==='guardBreak'){
    const broken=e.kind==='guardBreak';circle(e.x,e.y,r*(1.3-ratio*.3),null,broken?'#f2ce93':'#b7dadd',2);for(let i=0;i<5;i++){const a=i*TAU/5;line(e.x+Math.cos(a)*r*.5,e.y+Math.sin(a)*r*.5,e.x+Math.cos(a)*r,e.y+Math.sin(a)*r,'#ebdcae',2);}
    if(broken){ctx.font='12px sans-serif';ctx.textAlign='center';ctx.fillStyle='#f3d5a0';ctx.fillText('破盾',e.x,e.y-r);}
  }else if(e.kind==='signal'){
    circle(e.x,e.y,r+Math.sin(t*5)*5,null,'#f2e5a3',2);line(e.x,e.y,e.x,e.y-48,'#f2e5a3',2);ctx.fillStyle='#eddf9e';ctx.beginPath();ctx.moveTo(e.x,e.y-48);ctx.lineTo(e.x+24,e.y-39);ctx.lineTo(e.x,e.y-30);ctx.fill();ctx.font='11px sans-serif';ctx.fillText(e.label,e.x+8,e.y+24);
  }else if(e.kind==='explore'){
    for(let i=0;i<12;i++){const a=i*TAU/12+t*.7,spread=r*(1-ratio*.55);star(e.x+Math.cos(a)*spread,e.y+Math.sin(a)*spread,4*ratio,e.color||'#f2e5a3',4,a);}
    circle(e.x,e.y,r*(1.15-ratio*.15),null,e.color||'#f2e5a3',3);ctx.font='bold 13px "Microsoft YaHei"';ctx.textAlign='center';ctx.fillStyle='#fff3cc';ctx.fillText(e.label||'探索完成',e.x,e.y-r-14);
  }else if(e.kind==='muzzle'){
    const x=e.x+Math.cos(e.angle)*24,y=e.y+Math.sin(e.angle)*24-10;star(x,y,r*ratio,e.floral?'#e6efd0':'#f6e6b2',e.floral?5:4,e.angle);
  }else if(e.kind==='hit'){
    const color=e.enemy?'#e4a685':e.death?'#d8deb1':'#fff0bd';star(e.x,e.y,r*.5*ratio+2,color,4,e.x);for(let i=0;i<(performanceMode?3:5);i++){const a=i*TAU/5+e.x,spread=(1-ratio)*r*1.4;line(e.x+Math.cos(a)*spread,e.y+Math.sin(a)*spread,e.x+Math.cos(a)*(spread+7*ratio),e.y+Math.sin(a)*(spread+7*ratio),color,1.5);}
  }else if(e.kind==='telegraph'&&e.x2!==undefined){ctx.strokeStyle='#ebad82';ctx.lineWidth=r*2;ctx.globalAlpha=ratio*.22;ctx.beginPath();ctx.moveTo(e.x,e.y);ctx.lineTo(e.x2,e.y2);ctx.stroke();ctx.globalAlpha=ratio;line(e.x,e.y,e.x2,e.y2,'#f2c099',2);star(e.x2,e.y2,10,'#f2c099');}
  else if(e.kind==='summon'){const spirit=petArt('spirit',3);if(spirit){const height=58*(1.15-ratio*.15),width=spirit.crop[2]/spirit.crop[3]*height;ctx.drawImage(spirit.image,...spirit.crop,e.x-width/2,e.y-height*.62,width,height);}else circle(e.x,e.y,r*(1.3-ratio*.3),null,'#e6d6a8',2);}
  else if(e.kind==='telegraph'){circle(e.x,e.y,r,'#b2473522','#eab591a8',2);ctx.setLineDash([8,7]);circle(e.x,e.y,r*.8,null,'#ebc7a861',1);ctx.setLineDash([]);star(e.x,e.y,10,'#dfab88');}
  else if(e.kind==='frost'){circle(e.x,e.y,r,'#c4e9e332','#d0eee479',1);for(let i=0;i<6;i++){const a=i*TAU/6+t*.15;line(e.x,e.y,e.x+Math.cos(a)*r*.75,e.y+Math.sin(a)*r*.75,'#dbf1e885',1);}star(e.x,e.y,15,'#e2f3e799',6);}
  else if(e.kind==='moon'){circle(e.x,e.y,r*(1.05-ratio*.05),'#e8dfaf1f','#efe7c692',2);star(e.x,e.y,r*.45,'#eee7c557',8,t*.4);circle(e.x,e.y,r*.6,null,'#ecedc754',1);}
  else if(e.kind==='lightning'){const endX=e.x2??e.x+25,endY=e.y2??e.y-50;ctx.strokeStyle='#f7f1c7';ctx.lineWidth=2.5;ctx.beginPath();ctx.moveTo(e.x,e.y);for(let i=1;i<6;i++)ctx.lineTo(e.x+(endX-e.x)*i/6+Math.sin(i*27+e.x)*11,e.y+(endY-e.y)*i/6+Math.cos(i*14)*9);ctx.lineTo(endX,endY);ctx.stroke();circle(endX,endY,6,'#f5edbf');}
  else if(e.kind==='heal'||e.kind==='revive'){circle(e.x,e.y,r*(1.3-ratio*.4),null,'#dcefb5',2);star(e.x,e.y,9,'#e8f1ca');}
  else if(e.kind==='dash'){circle(e.x,e.y,r*(1.4-ratio*.5),null,'#e3e8bc',1.5);}
  else if(e.kind==='spawn'){circle(e.x,e.y,r*(1.7-ratio*.7),null,'#e7c89e',2);}
  else if(e.kind==='slash'){ctx.strokeStyle='#edf0c3';ctx.lineWidth=4*ratio;ctx.beginPath();ctx.arc(e.x,e.y,r,-.9,.9);ctx.stroke();}
  else{star(e.x,e.y,(r*.5+3)*(1.2-ratio*.4),e.color||'#f4eec7',5,e.x);}
  ctx.restore();}
function drawWeather(t){ctx.save();const weights=seasonWeights(camera.x,camera.y);for(const [n,r] of REGIONS.entries()){if(weights[n]<.02)continue;const season=r.id,count=Math.round((season==='winter'?65:30)*(performanceMode?.4:1));for(let i=0;i<count;i++){const x=((i*127.13+t*17)%(viewport.w+70))-35,y=((i*97.71+t*24)%(viewport.h+70))-35;ctx.globalAlpha=(.18+(Math.sin(i*11.3)+1)*.14)*weights[n];if(season==='summer'||season==='winter')circle(x,y,1+(i%3)*.5,season==='winter'?'#f4f7ee':'#f4e3a7');else{ctx.save();ctx.translate(x,y);ctx.rotate(t*.6+i);ellipse(0,0,4,1.5,season==='spring'?'#f1cec4':'#edbb78');ctx.restore();}}}ctx.restore();}
function drawMinimap(){
 if(!state)return;const c=miniCtx,w=156,h=104,sx=w/state.world.width,sy=h/state.world.height;c.clearRect(0,0,w,h);
 if(terrainCache)c.drawImage(terrainCache,0,0,w,h);else{c.fillStyle='#233b2aca';c.fillRect(0,0,w,h);}
 c.fillStyle='#fbedd0';c.font='9px sans-serif';c.textAlign='center';for(const r of REGIONS)c.fillText(r.name,r.x*sx,r.y*sy);
 const campIcon=uiArt('camp'),campX=CAMP.x*sx,campY=CAMP.y*sy;if(campIcon)c.drawImage(campIcon.image,...campIcon.crop,campX-7,campY-7,14,14);else c.fillText('⌂',campX,campY+3);
 if(state.arena){const a=state.arena;c.strokeStyle='#efbdff';c.lineWidth=1.5;c.strokeRect(a.left*sx,a.top*sy,(a.right-a.left)*sx,(a.bottom-a.top)*sy);}
 c.strokeStyle='#bed2a523';c.lineWidth=1;c.strokeRect((camera.x-viewport.w/viewport.scale/2)*sx,(camera.y-viewport.h/viewport.scale/2)*sy,viewport.w/viewport.scale*sx,viewport.h/viewport.scale*sy);
 for(const enemy of state.enemies){if(enemy.fieldBoss){c.fillStyle='#ffd36b';c.save();c.translate(enemy.x*sx,enemy.y*sy);c.rotate(Math.PI/4);c.fillRect(-3,-3,6,6);c.restore();continue;}c.fillStyle=enemy.kind==='boss'||enemy.kind==='mini'?'#eed0a0':'#c18e6766';const r=enemy.kind==='boss'||enemy.kind==='mini'?3:1;c.beginPath();c.arc(enemy.x*sx,enemy.y*sy,r,0,TAU);c.fill();}
 for(const site of catalog.explorationSites||[]){const status=state.monuments?.find(item=>item.id===site.id)||{},ready=!status.active&&!status.cooldown;c.save();c.translate(site.x*sx,site.y*sy);c.rotate(Math.PI/4);c.fillStyle=status.active?'#ef756d':ready?'#fff0a8':'#77896f';c.strokeStyle='#344936';c.lineWidth=1;c.fillRect(-3,-3,6,6);c.strokeRect(-3,-3,6,6);c.restore();}
 for(const p of state.players){c.fillStyle=p.id===playerId?'#e9efd0':'#e9bba1';c.beginPath();c.arc(p.x*sx,p.y*sy,p.dead?2:3,0,TAU);c.fill();}
}
function drawOffscreenFriends(){const own=me();if(!own)return;for(const p of state.players){if(p.id===playerId)continue;const x=(p.x-camera.x)*viewport.scale+viewport.w/2,y=(p.y-camera.y)*viewport.scale+viewport.h/2;if(x>45&&x<viewport.w-45&&y>180&&y<viewport.h-120)continue;const angle=Math.atan2(y-viewport.h/2,x-viewport.w/2),px=clamp(x,35,viewport.w-35),py=clamp(y,180,viewport.h-120);ctx.save();ctx.translate(px,py);ctx.rotate(angle);ctx.fillStyle=p.dead?'#e8b994':'#ece2be';ctx.beginPath();ctx.moveTo(11,0);ctx.lineTo(-5,-6);ctx.lineTo(-5,6);ctx.closePath();ctx.fill();ctx.restore();ctx.font='9px sans-serif';ctx.textAlign='center';ctx.fillStyle='#f0e7cb';ctx.shadowColor='#263929';ctx.shadowBlur=4;ctx.fillText(p.dead?'伙伴倒地':p.name,px,py+20);ctx.shadowBlur=0;}}
function drawCursor(){
  if(!mouseScreen||!state)return;
  if(!me())return;
  const aiming=!!mouseWorld&&state.enemies.some(e=>e.hp>0&&Math.hypot(e.x-mouseWorld.x,e.y-mouseWorld.y)<(e.radius||15)+8);
  const image=assets[aiming?'cursor-aim':'cursor-normal'],info=assets.cursorManifest?.[aiming?'aim':'normal'];
  if(!image||!info)return;
  const targetH=aiming?44:34,scale=targetH/info.h;
  ctx.drawImage(image,mouseScreen.x-info.hotX*scale,mouseScreen.y-info.hotY*scale,info.w*scale,info.h*scale);
}
function frame(now){requestAnimationFrame(frame);const frameStarted=performance.now(),frameInterval=now-previousFrame;
  if(document.hidden){previousFrame=now;return;}presentationOptions.performanceMode=performanceMode;frameInput=movementInput();
  if(state&&!document.hidden){frameCount++;if(now-fpsSince>=1000){fps=Math.round(frameCount*1000/(now-fpsSince));frameCount=0;fpsSince=now;$('fps-label').textContent=`${fps} FPS · ${performanceMode?'流畅':'精细'}`;
    if(qualityMode==='auto'){lowFrames=fps<45?lowFrames+1:0;highFrames=fps>55?highFrames+1:0;const nextMode=adaptiveQuality.update(fps,performanceMode,now);if(nextMode!==performanceMode){performanceMode=nextMode;resize();lowFrames=0;highFrames=0;}}
  }}else{frameCount=0;fpsSince=now;}
const dt=Math.min(.05,(now-previousFrame)/1000);previousFrame=now;if(!state||$('game-screen').classList.contains('hidden'))return;const t=now/1000,own=me()||state.players[0];if(!own)return;const view=position(own,dt);camera.x+=(view.x-camera.x)*(1-Math.exp(-dt*18));camera.y+=(view.y-camera.y)*(1-Math.exp(-dt*18));const halfW=viewport.w/viewport.scale/2,halfH=viewport.h/viewport.scale/2;camera.x=halfW>=state.world.width/2?state.world.width/2:clamp(camera.x,halfW,state.world.width-halfW);camera.y=halfH>=state.world.height/2?state.world.height/2:clamp(camera.y,halfH,state.world.height-halfH);
  ctx.setTransform(viewport.dpr,0,0,viewport.dpr,0,0);ctx.fillStyle=seasonFor().shadow;ctx.fillRect(0,0,viewport.w,viewport.h);ctx.save();shake=Math.max(0,shake-dt*25);ctx.translate(viewport.w/2+(screenShake&&!reducedMotion?(Math.random()-.5)*shake:0),viewport.h/2+(screenShake&&!reducedMotion?(Math.random()-.5)*shake:0));ctx.scale(viewport.scale,viewport.scale);ctx.translate(-camera.x,-camera.y);drawCachedWorld();if(inView(CAMP.x,CAMP.y,240))drawCampAtmosphere(ctx,CAMP,t,presentationOptions);drawArena();drawExplorationSites(t);for(const p of state.pickups)drawPickup(p,t);for(const e of state.effects)if(['telegraph','frost','moon','garden','flower','corridor','poisonPool','laserBeam'].includes(e.kind))drawEffect(e,t);
  renderEntities.length=0;for(const e of state.enemies)if(inView(e.x,e.y,180))renderEntities.push(e);for(const p of state.pets||[])if(p.hp>0&&inView(p.x,p.y,120))renderEntities.push(p);for(const p of state.players)renderEntities.push(p);renderEntities.sort((a,b)=>a.y-b.y);for(const e of renderEntities)e.character?drawPlayer(e,t,dt):e.ownerId?drawPet(e,t,dt):drawEnemy(e,t,dt);for(const p of state.projectiles)drawProjectile(p,t,dt);for(const e of state.effects)if(!['telegraph','frost','moon','garden','flower','corridor','poisonPool','laserBeam'].includes(e.kind))drawEffect(e,t);
  for(let i=particles.length-1;i>=0;i--){const p=particles[i];p.life-=dt;if(p.life<=0){particles.splice(i,1);continue;}p.x+=p.vx*dt;p.y+=p.vy*dt;p.vy+=28*dt;ctx.globalAlpha=p.life/p.max;circle(p.x,p.y,p.r*p.life/p.max,p.color);}ctx.globalAlpha=1;
  for(let i=floatingTexts.length-1;i>=0;i--){const text=floatingTexts[i];text.ttl-=dt;if(text.ttl<=0){floatingTexts.splice(i,1);continue;}text.y-=dt*22;ctx.globalAlpha=Math.min(1,text.ttl*3);ctx.font='11px Georgia';ctx.textAlign='center';ctx.fillStyle='#fff0bf';ctx.fillText(text.amount,text.x,text.y);}ctx.globalAlpha=1;
  ctx.restore();drawWeather(t);drawOffscreenFriends();damageFlash=Math.max(0,damageFlash-dt);if(damageFlash>0){ctx.fillStyle=`rgba(135,54,40,${damageFlash*.28})`;ctx.fillRect(0,0,viewport.w,viewport.h);}$('game-notice').classList.toggle('visible',now<noticeUntil);if(now-lastSnapshotAt>2200&&online&&state.status==='playing'){$('pause-banner').textContent='正在等待营地同步…';show('pause-banner');}if(now-lastMinimap>=100){drawMinimap();lastMinimap=now;}drawCursor();frameStats.add(frameInterval,performance.now()-frameStarted);
  if(interpolated.size>900){const ids=new Set([...state.players,...state.enemies].map(e=>e.id));for(const id of interpolated.keys())if(!ids.has(id))interpolated.delete(id);}
}
const invitedRoom=new URLSearchParams(location.search).get('room');if(invitedRoom)$('room-code').value=invitedRoom.toUpperCase().slice(0,8);
$('sound-btn').textContent=soundOn?'♫':'♪';$('sound-btn').style.opacity=soundOn?'1':'.4';renderBindings();renderMusicSettings();renderMenu();connect();requestAnimationFrame(frame);
