import * as THREE from '../vendor/three.module.js';
import { P, buildTerrain, buildPaths } from './terrain.js';
import { World } from './world.js';
import { Player } from './player.js';
import { OrbitCamera } from './camera.js';
import { Rain } from './rain.js';
import { Sound } from './audio.js';
import { UI } from './ui.js';
import { GameState } from './state.js';
import { Interactions } from './interact.js';

// ---------- renderer / scene ----------
const app = document.getElementById('app');
const renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
renderer.setSize(window.innerWidth, window.innerHeight);
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.26;
app.appendChild(renderer.domElement);

const scene = new THREE.Scene();
const nightBg = new THREE.Color('#10161f');
const dawnBg = new THREE.Color('#22303c');
scene.background = nightBg.clone();
scene.fog = new THREE.FogExp2(nightBg.clone(), 0.021);

const camera = new THREE.PerspectiveCamera(55, window.innerWidth / window.innerHeight, 0.1, 300);

const hemi = new THREE.HemisphereLight('#54657c', '#262219', 0.82);
scene.add(hemi);

const moon = new THREE.DirectionalLight('#9db2cc', 1.15);
moon.position.set(-32, 46, -22);
moon.castShadow = true;
moon.shadow.mapSize.set(2048, 2048);
moon.shadow.camera.left = -50;
moon.shadow.camera.right = 50;
moon.shadow.camera.top = 50;
moon.shadow.camera.bottom = -50;
moon.shadow.camera.near = 2;
moon.shadow.camera.far = 130;
moon.shadow.bias = -0.0004;
moon.shadow.normalBias = 0.03;
moon.target.position.set(0, 0, 8);
scene.add(moon, moon.target);

// ---------- world ----------
buildTerrain(scene);
buildPaths(scene);
const world = new World(scene);
const rain = new Rain(scene);

// ---------- systems ----------
const state = new GameState();
const ui = new UI();
const audio = new Sound();
const player = new Player(scene, world);
const camCtrl = new OrbitCamera(camera, renderer.domElement);
camCtrl.setOccluders(world.occluders);
const interactions = new Interactions(ui);

let started = false;
let endingBlend = 0;
const endFlags = {};
let followTarget = null;
let autoCam = false;

function lerpAngle(a, b, t) {
  let d = b - a;
  while (d > Math.PI) d -= Math.PI * 2;
  while (d < -Math.PI) d += Math.PI * 2;
  return a + d * t;
}

// ---------- helpers ----------
function refreshObjective() {
  ui.setObjective(state.objectiveText());
}

function awardClue(key, name) {
  if (state.clues[key]) return;
  state.clues[key] = true;
  ui.setClues(state.clues);
  ui.toast(`发现线索 · ${name}`);
  audio.blip(780);
  refreshObjective();
}

// ---------- interactables ----------
const D = (lines, onEnd) => ui.dialog(lines, onEnd);
const OBS = '（观察）';

interactions.add({
  id: 'villager', x: P.villager[0], z: P.villager[1], radius: 2.8,
  label: '和阿岚交谈',
  onUse() {
    if (state.restored) {
      D([{ name: '阿岚', text: '你听——水车声！渠里来水了！谢谢你，今晚村子能磨面了。' }]);
      return;
    }
    if (state.talkedVillager) {
      D([{ name: '阿岚', text: '老周应该还在磨坊屋。西边的水闸平台，沿渠堤一直走就到。' }]);
      return;
    }
    D([
      { name: '阿岚', text: '学徒？……太好了，看你的围裙就知道，你是磨坊学徒吧！' },
      { name: '阿岚', text: '雨下了四天，河水涨得吓人。我们村的水车磨坊停了两天，渠里没水，磨不出面，存粮撑不了几天。' },
      { name: '阿岚', text: '磨坊主老周前天夜里去查看水闸，到现在都没回来。他腿脚本就不好……' },
      { name: '阿岚', text: '求你去看看。磨坊屋在村子东边，上游河滩在北头，引水渠往西通到水闸平台。雨大路滑，当心脚下！' },
    ], () => {
      state.talkedVillager = true;
      refreshObjective();
      ui.toast('新目标 · 修好磨坊');
    });
  },
});

interactions.add({
  id: 'miller', x: -6.95, z: 9.15, radius: 2.6,
  label: '和老周谈谈',
  onUse() {
    if (state.restored) {
      D([{ name: '老周', text: '听见了，轮子转得可稳。好手艺啊，后生。' }]);
      return;
    }
    if (state.metMiller) {
      D([{ name: '老周', text: '照规程来：截流、清障、开闸。慢慢来，别跟水较劲。' }]);
      return;
    }
    D([
      { name: '老周', text: '（炉火边，老人抱着脚踝缩在草席上）谁……哦，过路的学徒？快进来烤烤火。' },
      { name: '老周', text: '前夜雨大，我上渠堤看水闸，滑了一跤，脚崴了，走不动路，只能先窝在这里。' },
      { name: '老周', text: '轮子是被上游冲下来的桥板卡死的。看墙上那张检修规程——水还在往轮子上冲的时候，千万别直接伸手拽木头，水压会把手带进轮辐里！' },
      { name: '老周', text: '先去水闸平台，把绞盘扳到检修挡，把水引开；再清掉轮辐里的断木；最后扳开闸门恢复引水。轮子一转，渠就通了。' },
      { name: '老周', text: '断木可能不止一块。拜托你了，后生。' },
    ], () => {
      state.metMiller = true;
      awardClue('procedure', '检修规程');
    });
  },
});

interactions.add({
  id: 'upstream', x: P.upstream[0], z: P.upstream[1], radius: 3.2,
  label: '查看断桥残桩',
  onUse() {
    if (state.clues.driftwood) {
      D([{ name: OBS, text: '断桥的残桩立在浑水里，剩下的桥板都被冲到下游去了。' }]);
      return;
    }
    D([
      { name: OBS, text: '断桥的残桩还拴着半截麻绳，桥板被洪水整片冲走了。' },
      { name: OBS, text: '下游卡住水车的，多半就是这些桥板。水太急，不能再往前走。' },
    ], () => awardClue('driftwood', '断桥漂木'));
  },
});

interactions.add({
  id: 'platformView', x: P.platformView[0], z: P.platformView[1], radius: 3.0,
  label: '查看水车与水闸',
  onUse() {
    if (state.clues.pressure) {
      D([{ name: OBS, text: '断板还死死卡在轮辐里。先截流，再清障。' }]);
      return;
    }
    D([
      { name: OBS, text: '水车的轮辐间卡着断桥板，被水流顶得死死的，徒手根本抽不动。' },
      { name: OBS, text: '旁边立着闸门绞盘。也许该先把水引开，才有力气清障。' },
    ], () => awardClue('pressure', '水压困局'));
  },
});

interactions.add({
  id: 'winch', x: P.winch[0], z: P.winch[1], radius: 3.2,
  label: '扳动闸门绞盘',
  onUse() {
    if (state.gate === 'restored') {
      D([{ name: '你', text: '（水车转得很稳。）' }]);
      return;
    }
    if (state.gate === 'intake') {
      D([
        { name: '你', text: '（你扳动绞盘。闸门哐当一声落下，水流哗地转向了泄洪道。）' },
        { name: '你', text: '（轮子上的水压卸掉了。现在能把断木抽出来了。）' },
      ], () => {
        state.gate = 'maintenance';
        world.applyState(state);
        ui.toast('闸门已切到检修挡 · 水流已引开');
        refreshObjective();
      });
      return;
    }
    if (!state.logCleared) {
      audio.blip(300);
      D([{ name: '你', text: '（你试着开闸，水刚冲上轮叶，断板就被顶得更深了。得先清掉断木。）' }]);
      return;
    }
    D([
      { name: '你', text: '（你扳动绞盘。闸门缓缓升起，水重新冲上轮叶——）' },
      { name: '你', text: '（水车吃上了力，吱呀作响，慢慢转了起来！）' },
    ], () => {
      state.gate = 'restored';
      state.restored = true;
      world.applyState(state);
      refreshObjective();
      ui.toast('水车重新转动了！');
      rain.target = 0.18;
      audio.creak();
    });
  },
});

interactions.add({
  id: 'driftwood', x: P.driftwood[0], z: P.driftwood[1], radius: 3.0,
  label: '抽出轮辐间的断木',
  onUse() {
    if (state.logCleared) {
      D([{ name: '你', text: '（轮辐里已经清干净了。）' }]);
      return;
    }
    if (state.gate === 'intake') {
      audio.blip(300);
      D([{ name: '你', text: '（水流顶着，断木死死在轮辐里抽不动。也许该先扳闸门绞盘，把水引开。）' }]);
      return;
    }
    D([
      { name: '你', text: '（你拽住一块断板，用力往外抽——木板松动了，哗啦一声落在堤上。）' },
      { name: '你', text: '（还有一块小的，也清出来了。轮子一下轻快了许多。）' },
    ], () => {
      state.logCleared = true;
      world.clearDriftwood();
      ui.toast('断木已清出 · 可以恢复引水了');
      refreshObjective();
    });
  },
});

interactions.add({
  id: 'signpost', x: P.signpost[0], z: P.signpost[1], radius: 2.6,
  label: '查看路牌',
  onUse() {
    D([
      { name: '（路牌）', text: '木牌上写着：← 水闸平台 · 磨坊屋 →' },
      { name: '（路牌）', text: '下一行：↑ 上游河滩 · 村口 ↓' },
    ]);
  },
});

interactions.add({
  id: 'millstone', x: -6.8, z: 9.8, radius: 2.4,
  label: '看看磨盘',
  enabled: () => state.restored,
  onUse() {
    D([{ name: OBS, text: '磨盘咕隆隆地转着，麦香混着雨气。' }]);
  },
});

// ---------- input ----------
const held = new Set();
const input = { forward: 0, right: 0, run: false };

window.addEventListener('keydown', (e) => {
  if (['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'Space'].includes(e.code)) e.preventDefault();
  if (e.repeat) return;
  held.add(e.code);
  if (e.code === 'KeyE') onInteractKey();
});
window.addEventListener('keyup', (e) => held.delete(e.code));

function readInput() {
  const f = (held.has('KeyW') || held.has('ArrowUp') ? 1 : 0) - (held.has('KeyS') || held.has('ArrowDown') ? 1 : 0);
  const r = (held.has('KeyD') || held.has('ArrowRight') ? 1 : 0) - (held.has('KeyA') || held.has('ArrowLeft') ? 1 : 0);
  input.forward = f;
  input.right = r;
  input.run = held.has('ShiftLeft') || held.has('ShiftRight');
}

function onInteractKey() {
  if (!started) return;
  if (ui.isDialogOpen()) {
    ui.advanceDialog();
    return;
  }
  if (ui.isVictoryOpen()) return;
  if (interactions.use()) audio.blip(640);
}

// ---------- start / restart / victory ----------
function startGame() {
  if (started) return;
  started = true;
  ui.hideTitle();
  ui.showHUD();
  audio.ensure();
  ui.setObjective(state.objectiveText());
  ui.setClues(state.clues);
  ui.toast('雨夜 · 云溪村', 3000);
}

function restartGame() {
  state.reset();
  world.resetVisuals();
  player.reset();
  camCtrl.reset();
  rain.reset();
  audio.reset();
  endingBlend = 0;
  followTarget = null;
  for (const k of Object.keys(endFlags)) delete endFlags[k];
  refreshObjective();
  ui.reset(state.objectiveText(), state.clues);
  scene.fog.color.copy(nightBg);
  scene.background.copy(nightBg);
  scene.fog.density = 0.021;
  hemi.intensity = 0.82;
  moon.intensity = 1.15;
  ui.toast('故事重新开始', 2200);
}

ui.bindStart(startGame);
ui.bindRestart(restartGame);
ui.bindRestartV(restartGame);
ui.bindRoam(() => ui.hideVictory());
ui.bindSound(() => {
  audio.ensure();
  audio.setEnabled(!audio.enabled);
  ui.setSoundLabel(audio.enabled);
});

// ---------- ending timeline ----------
function tickEnding(dt) {
  if (!state.restored || state.ended) return;
  state.tRestored += dt;
  if (state.tRestored > 1.0 && !endFlags.chime) {
    endFlags.chime = true;
    audio.chime();
    audio.setEnding();
  }
  if (state.tRestored > 5.4) {
    state.ended = true;
    ui.showVictory(`线索 ${state.clueCount()}/3 · 操作：截流 → 清障 → 开闸`);
  }
}

function lerpAtmosphere(dt) {
  if (state.restored) endingBlend = Math.min(1, endingBlend + dt * 0.1);
  const b = endingBlend;
  scene.fog.color.copy(nightBg).lerp(dawnBg, b);
  scene.background.copy(scene.fog.color);
  scene.fog.density = 0.021 - 0.007 * b;
  hemi.intensity = 0.82 + 0.22 * b;
  moon.intensity = 1.15 + 0.15 * b;
}

// ---------- resize ----------
window.addEventListener('resize', () => {
  camera.aspect = window.innerWidth / window.innerHeight;
  camera.updateProjectionMatrix();
  renderer.setSize(window.innerWidth, window.innerHeight);
});

// ---------- main loop ----------
const clock = new THREE.Clock();

function animate() {
  requestAnimationFrame(animate);
  const dt = Math.min(clock.getDelta(), 0.05);
  const t = clock.elapsedTime;

  readInput();
  if (started) {
    const locked = ui.isDialogOpen() || ui.isVictoryOpen();
    let moveDir = null;
    if (followTarget && !locked) {
      const dx = followTarget.x - player.pos.x;
      const dz = followTarget.z - player.pos.z;
      const d = Math.hypot(dx, dz);
      if (d < 0.7) followTarget = null;
      else moveDir = [dx / d, dz / d];
    }
    player.update(dt, input, camCtrl.yaw, locked, moveDir);
    if (autoCam && followTarget) {
      camCtrl.yaw = lerpAngle(camCtrl.yaw, player.yaw + Math.PI, Math.min(1, dt * 1.8));
    }
    camCtrl.update(dt, player.pos);
    interactions.setLocked(locked);
    interactions.update(player.pos.x, player.pos.z);
    tickEnding(dt);
  } else {
    camCtrl.update(dt, player.pos, true);
  }

  world.update(dt, t, state);
  rain.update(dt, player.pos);
  ui.update(dt);
  lerpAtmosphere(dt);

  renderer.render(scene, camera);
  window.__test.ready = true;
}

// ---------- test hooks (harmless in production) ----------
window.__test = {
  ready: false,
  start: startGame,
  restart: restartGame,
  teleport(x, z) {
    player.pos.set(x, player.groundY(x, z), z);
    player.vel.set(0, 0);
  },
  hold(code) { held.add(code); },
  release(code) { held.delete(code); },
  pressE() { onInteractKey(); },
  walkTo(x, z) { followTarget = { x, z }; },
  stopWalk() { followTarget = null; },
  autoCam(on) { autoCam = !!on; },
  setCam(yaw, pitch, dist) {
    if (yaw !== null && yaw !== undefined) camCtrl.yaw = yaw;
    if (pitch !== null && pitch !== undefined) camCtrl.pitch = pitch;
    if (dist !== null && dist !== undefined) camCtrl.dist = dist;
  },
  interactId(id) {
    const it = interactions.items.find(i => i.id === id);
    if (it && it.enabled()) { it.onUse(); return true; }
    return false;
  },
  state() {
    return {
      started,
      gate: state.gate,
      logCleared: state.logCleared,
      restored: state.restored,
      ended: state.ended,
      clues: { ...state.clues },
      talkedVillager: state.talkedVillager,
      metMiller: state.metMiller,
      pos: [player.pos.x, player.pos.z],
      dialog: ui.isDialogOpen(),
      victory: ui.isVictoryOpen(),
      prompt: interactions.current ? interactions.current.id : null,
      cam: { yaw: camCtrl.yaw, pitch: camCtrl.pitch, dist: camCtrl.dist },
      tRestored: state.tRestored,
    };
  },
};

animate();
