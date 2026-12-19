// Run with Node.js 22+ from the project root: node tests/contract.mjs
import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import { on, once } from 'node:events';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmdirSync, rmSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import test from 'node:test';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { isDeepStrictEqual } from 'node:util';
import { createService } from '../source/app/server.js';
import { activateAbility, choose, createGame, directorAction, setInput, spawnEnemy, tick } from '../source/app/game.js';
import { buySeasonSet, incoming, outgoing } from '../source/app/campaign.js';
import { StateDecoder } from '../source/app/public/state-codec.js';
import { inCamp, regionAt, REGIONS } from '../source/app/public/world.js';

const app = new URL('../source/app/', import.meta.url);
const { WebSocket } = createRequire(new URL('package.json', app))('ws');
const scratch = fileURLToPath(new URL('../.contract-runs/', import.meta.url));
const host = '127.0.0.1';
const hotkeys = {
  F1: 'teleportSeason', F2: 'grantLevel', F3: 'equipSeasonSet', F4: 'summonSeasonBoss',
  F5: 'triggerCoopCombo', F6: 'toggleGod', F7: 'showcaseVictory',
};

function near(value, expected, label) {
  assert.ok(Math.abs(value - expected) < 1e-9, `${label}，实测 ${value}，预期 ${expected}`);
}

function summerSet(player) {
  assert.deepEqual(Object.keys(player.runGear).sort(), ['boots', 'charm', 'chest', 'head', 'legs', 'weapon']);
  for (const item of Object.values(player.runGear)) {
    assert.equal(item.season, 'summer');
    assert.equal(item.level, 1);
  }
  assert.equal(player.affinities.winter.bossAttack, 0.65);
  assert.equal(player.affinities.summer.bossAttack, 2);
  assert.equal(player.affinities.summer.mitigation, 0.48);
}

test('原版寒潮套 · 同一招命中首领和精英，比较实际扣血与同护甲下的减伤', () => {
  for (const kind of ['boss', 'mini']) {
    const taken = {};
    for (const season of ['winter', 'summer']) {
      // Same seed, weapon, ability and armor. Only the target season changes.
      const id = randomUUID();
      const g = createGame({ seed: 31, players: [{ id, character: 'blade' }] });
      const p = g.players[0];
      assert.equal(buySeasonSet(g, id, 'summer'), null);
      setInput(g, id, { x: 0, y: -1 });
      for (let i = 0; i < 20 && inCamp(p); i++) tick(g, 0.1);
      assert.ok(!inCamp(p));
      setInput(g, id, { x: 0, y: 0 });
      const region = REGIONS.find(r => r.id === season);
      const enemy = spawnEnemy(g, kind, { region, x: p.x + 10, y: p.y });
      assert.equal(enemy.season, season);
      const multiplier = season === 'summer' ? 2 : 0.65;
      assert.equal(outgoing(p, enemy), multiplier);
      const before = enemy.hp;
      assert.ok(activateAbility(g, id, 'primary'));
      const hit = g.effects.find(e => e.kind === 'hit' && e.source === 'bladeAbility');
      assert.equal(hit?.critical, false);
      assert.equal(!!hit.counter, season === 'summer');
      near((before - enemy.hp) / (46 * 1.3 * p.power), multiplier, `${kind} ${season} 输出倍率`);
      const health = p.hp;
      tick(g, 0.01);
      taken[season] = (health - p.hp) / enemy.damage;
      near(taken[season], incoming(p, season), `${kind} ${season} 接触伤害`);
    }
    near(1 - taken.summer / taken.winter, 0.48, `${kind} 寒潮减伤`);
  }
});

test('标准局 · 从营地出发，自动战斗、拾取、升级选卡，直到自然结算', () => {
  const id = randomUUID();
  const g = createGame({ seed: 31, players: [{ id, character: 'shade' }] });
  const p = g.players[0];
  assert.equal(g.rules.duration, 720);
  assert.equal(g.persistProgress, true);
  tick(g, 0.1);
  assert.equal(g.time, 0);
  setInput(g, id, { x: 0, y: -1 });
  for (let i = 0; i < 10; i++) tick(g, 0.1);
  setInput(g, id, { x: 0, y: 0 });
  for (let i = 0; i < 7300 && g.status === 'playing'; i++) {
    if (p.choices.length) {
      const before = g.time;
      tick(g, 0.1);
      assert.equal(g.time, before);
      const card = p.choices[0].id;
      assert.equal(choose(g, id, card, p.choicesReadyAt - 1), false);
      assert.ok(choose(g, id, card, p.choicesReadyAt));
    }
    tick(g, 0.1);
  }
  assert.equal(g.status, 'defeat');
  assert.ok(p.dead && p.hp === 0 && g.time > 0 && g.time < 720);
  assert.ok(g.kills > 0 && g.coins > 0 && p.level > 1 && g.reward > 0);
  assert.equal(p.earnedGold, g.coins);
  assert.equal(g.persistProgress, true);
});

test('舞台 · 未击败全部首领时在第 210 秒结束，结束后时间冻结', () => {
  const id = randomUUID();
  const g = createGame({ seed: 31, preset: 'stage', players: [{ id, character: 'shade' }] });
  const p = g.players[0];
  assert.equal(g.rules.duration, 210);
  assert.equal(g.persistProgress, false);
  // Stay alive and away from the camp. Simulate every active second without F7 or a clock jump.
  assert.ok(directorAction(g, id, 'toggleGod').godMode);
  assert.ok(directorAction(g, id, 'teleportSeason', { season: 'winter' }).ok);
  const select = () => {
    if (p.choices.length) assert.ok(choose(g, id, p.choices[0].id, p.choicesReadyAt));
  };
  for (let i = 0; i < 210 * 16 - 1; i++) {
    select();
    tick(g, 1 / 16);
  }
  assert.equal(g.status, 'playing');
  assert.equal(g.time, 209.9375);
  assert.deepEqual(g.bossLog.map(b => b.at), [28, 73, 118, 163]);
  assert.ok(!g.finalKilled && !p.dead);
  select();
  tick(g, 0.1);
  assert.equal(g.time, 210);
  assert.equal(g.status, 'defeat');
  tick(g, 0.1);
  assert.equal(g.time, 210);
});

test('舞台 · 四职业两两组合，回廊连到另一名玩家，角色身份保持不变', () => {
  const roles=['shade','bloom','gale','blade'];
  for (const a of roles) for (const b of roles) {
    const g=createGame({seed:31,preset:'stage',players:[{id:'one',character:a},{id:'two',character:b}]});
    assert.ok(directorAction(g,'one','teleportSeason',{season:'summer'}).ok);
    assert.ok(directorAction(g,'one','triggerCoopCombo').ok);
    const zone=g.zones.find(z=>z.kind==='corridor'),beam=g.comboBeams.find(b=>b.title==='花影回廊');
    assert.ok(zone&&beam);
    assert.ok(Math.hypot(zone.x2-zone.x,zone.y2-zone.y)>75);
    assert.deepEqual(g.players.map(p=>p.character),[a,b]);
    for (const p of g.players) {
      assert.ok((zone.x===p.x&&zone.y===p.y)||(zone.x2===p.x&&zone.y2===p.y));
    }
    assert.ok(Math.abs(Math.hypot(beam.toX-beam.fromX,beam.toY-beam.fromY)-Math.hypot(zone.x2-zone.x,zone.y2-zone.y))<2);
  }
});

test('客户端 F1–F7 与原版指令一一对应', () => {
  const script = readFileSync(new URL('public/app.js', app), 'utf8');
  const map = script.match(/\bDIRECTOR_HOTKEYS\s*=\s*\{([^}]*)\}/)?.[1];
  assert.ok(map, '未找到客户端快捷键表');
  const pairs = [...map.matchAll(/['"]?(F[1-7])['"]?\s*:\s*['"](\w+)['"]/g)];
  assert.deepEqual(Object.fromEntries(pairs.map(([, key, action]) => [key, action])), hotkeys);
});

// Keep one ordered reader. An action can synchronously emit several messages, and
// F7 sends the final state, room and settlement BEFORE its directorResult.
function protocol(ws) {
  const decoder = new StateDecoder();
  const abort = new AbortController();
  const messages = on(ws, 'message', { close: ['close'], signal: abort.signal });
  const send = (type, fields = {}) => ws.send(JSON.stringify({ type, ...fields }));
  let delivery = 0;
  async function receive(expected, matches = () => true) {
    const timer = setTimeout(() => abort.abort(), 12000);
    try {
      for (;;) {
        const { value, done } = await messages.next();
        assert.ok(!done, `等待 ${expected} 时连接已关闭`);
        let packet;
        try { packet = JSON.parse(value[0]); } catch { assert.fail('WebSocket 返回了无效 JSON'); }
        if (packet.type === 'stateFrame') {
          assert.equal(packet.deliveryId, ++delivery);
          assert.equal(packet.metaDelta, packet.base !== null, '应使用 delta-v2 状态协议');
          if (delivery === 1) assert.equal(packet.base, null);
          if (delivery === 2) assert.equal(packet.base, 1);
          const state = decoder.decode(packet);
          assert.ok(state, '增量帧缺少可用基线');
          send('stateAck', { deliveryId: packet.deliveryId });
          if (expected === 'state' && matches(state)) return state;
          continue;
        }
        // Never include a raw packet, profile or login value in diagnostic output.
        assert.ok(packet.type === expected && expected !== 'state', `等待 ${expected} 时收到非预期控制消息`);
        return packet;
      }
    } catch (error) {
      if (abort.signal.aborted) assert.fail(`等待 ${expected} 超时`);
      throw error;
    } finally {
      clearTimeout(timer);
    }
  }
  return { send, receive, state: matches => receive('state', matches) };
}

async function withService(root, mode, run) {
  const directory = join(root, mode);
  const directorToken = randomBytes(32).toString('hex');
  const service = createService({
    buildMode: mode, directorToken, host, port: 0,
    dataFile: join(directory, 'profiles.json'), runtimeFile: join(directory, 'runtime.json'),
  });
  let ws;
  try {
    const { address, port } = await service.listen(0, host);
    assert.equal(address, host);
    assert.ok(port > 0);
    const origin = `http://${host}:${port}`;
    const response = await fetch(`${origin}/api/health`, { signal: AbortSignal.timeout(5000), redirect: 'error' });
    assert.equal(response.status, 200);
    const health = await response.json();
    assert.ok(health.ok && health.game === 'seasons-together' && health.buildMode === mode);
    ws = new WebSocket(`ws://${host}:${port}/ws`, { origin, handshakeTimeout: 5000 });
    await once(ws, 'open');
    const client = protocol(ws);
    await run({ ...client, port, directorToken });
  } finally {
    ws?.terminate();
    await service.close();
  }
}

async function login(client, mode, token) {
  const demo = mode === 'demo';
  client.send('hello', { stateProtocol: 'delta-v2', token, ...(demo ? { directorToken: client.directorToken } : {}) });
  const welcome = await client.receive('welcome');
  assert.equal(welcome.buildMode, mode);
  assert.equal(welcome.directorAllowed, demo);
  assert.ok(welcome.token && welcome.playerId && welcome.activeRoomCode === null);
  return welcome;
}

async function createRoom(client, preset) {
  const stage = preset === 'stage';
  client.send('create', { stage: 0, difficulty: 'normal', character: stage ? 'shade' : 'blade',
    preset, aiCompanion: stage, companionCharacter: 'bloom' });
  const { room } = await client.receive('room');
  assert.equal(room.status, 'lobby');
  assert.equal(room.preset, preset);
  assert.equal(room.aiCompanion, stage);
  assert.ok(room.code);
  return room;
}

async function start(client, room) {
  client.send('start', { preset: room.preset, aiCompanion: room.aiCompanion, companionCharacter: room.companionCharacter });
  assert.equal((await client.receive('room')).room.status, 'playing');
  const s = await client.state();
  assert.equal(s.status, 'playing');
  assert.equal(s.preset, room.preset);
  assert.equal(s.time, 0);
  assert.ok(s.players[0].id === room.hostId);
  return s;
}

async function stageRun(client, devRoom, directory) {
  const { send, receive, state } = client;
  const welcome = await login(client, 'demo');
  assert.equal(welcome.profile.name, '旅人甲');
  send('unlock');
  assert.match((await receive('error')).message, /已停用/);
  send('join', { code: devRoom.code, character: 'shade' });
  assert.match((await receive('error')).message, /没有找到/);
  send('rename', { name: '舞台测试' });
  const { profile } = await receive('profile');
  assert.equal(profile.name, '舞台测试');
  assert.ok(!existsSync(directory), 'demo 登录或改名创建了存档目录');
  const room = await createRoom(client, 'stage');
  const first = await start(client, room);
  assert.equal(first.rules.duration, 210);
  assert.equal(first.persistProgress, false);
  assert.equal(first.players[0].level, 2);
  assert.equal(first.players.length, 2);
  assert.ok(first.players[1].isBot && first.players[1].character === 'bloom');
  assert.ok(!first.players[0].inCamp && first.enemies.length > 0);
  send('pause', { paused: true });
  await state(s => s.pauseReason === 'manual');
  send('director', { action: 'addGold', payload: {} });
  assert.equal((await receive('directorResult')).ok, false);
  await receive('error');

  async function receipt(key) {
    const reply = await receive('directorResult');
    assert.equal(reply.action, hotkeys[key]);
    assert.equal(reply.ok, true, `${key} 被拒绝`);
    return reply;
  }
  async function press(key) {
    send('director', { action: hotkeys[key], payload: {} });
    const reply = await receipt(key);
    return [reply, await state()];
  }
  let seq = 0;
  for (const season of ['summer', 'autumn', 'winter', 'spring', 'summer']) {
    const [reply, s] = await press('F1');
    assert.equal(reply.season, season);
    assert.equal(s.tpSeq, ++seq);
    for (const p of s.players) assert.equal(regionAt(p.x, p.y).id, season);
  }
  const [level, cards] = await press('F2');
  assert.equal(level.level, 3);
  assert.equal(cards.players[0].level, 3);
  const choices = cards.players[0].choices;
  assert.equal(new Set(choices.map(c => c.id)).size, 3);
  const path = choices.find(c => c.kind === 'characterPath');
  assert.ok(path?.pathId, '三级时应提供角色路线');
  const deadline = cards.choiceDeadlines[welcome.playerId];
  assert.equal(cards.rules.choicesLockMs, 150);
  assert.ok(Number.isFinite(deadline) && deadline > 0 && deadline <= Date.now() + 150);
  while (Date.now() < deadline) await delay(Math.max(1, deadline - Date.now()));
  send('choose', { choiceId: path.id });
  const chosen = await state(s => !s.players[0].choices.length);
  assert.equal(chosen.players[0].characterPath, path.pathId);
  assert.equal(chosen.players[0].pathLevel, 1);
  const [gear, equipped] = await press('F3');
  assert.equal(gear.season, 'summer');
  assert.equal(gear.bossAttack, 2);
  summerSet(equipped.players[0]);
  const [summon, battle] = await press('F4');
  const bosses = battle.enemies.filter(e => e.isShowcaseBoss);
  assert.equal(bosses.length, 1);
  assert.ok(bosses[0].id === summon.bossId && bosses[0].kind === 'boss' && bosses[0].hp > 0);
  assert.equal(bosses[0].season, 'summer');
  assert.equal(battle.bossSpawnCount, 0);
  const [combo, together] = await press('F5');
  assert.ok(combo.comboBeams > 0);
  assert.ok(together.comboBeams.some(b => b.title === '花影回廊'));
  assert.ok(together.effects.some(e => e.kind === 'corridor'));
  for (const enabled of [true, false]) {
    const [toggle, s] = await press('F6');
    assert.equal(toggle.godMode, enabled);
    assert.equal(s.players[0].godMode, enabled);
    if (enabled) assert.equal(s.players[0].hp, s.players[0].maxHp);
  }
  send('director', { action: hotkeys.F7, payload: {} });
  const final = await state(s => s.status === 'victory');
  assert.ok(final.stageComplete && !final.persistProgress && !final.paused);
  assert.equal((await receive('room')).room.status, 'ended');
  const settled = await receive('result');
  const r = settled.result;
  assert.ok(r.victory && r.stageComplete && r.sandboxRun);
  assert.deepEqual(r.showcase, {stops:['summer','autumn','winter','spring'], bosses:['summer'], combos:1});
  assert.equal(final.reward, 0);
  assert.equal(r.runCoins,final.coins);
  assert.doesNotMatch(final.notice, /全部击败|通关/);
  assert.equal(r.preset, 'stage');
  assert.equal(r.settlement, 'victory');
  for (const key of ['coins', 'bankedCoins', 'runes', 'experience']) assert.equal(r[key], 0);
  assert.ok(isDeepStrictEqual(settled.profile, profile), '舞台结算改变了玩家档案');
  assert.equal((await receipt('F7')).status, 'victory');
  assert.ok(!existsSync(directory), 'demo 结算创建了存档目录');
}

async function standardRun(client, room) {
  const { send, receive, state } = client;
  const first = await start(client, room);
  assert.equal(first.rules.duration, 720);
  assert.equal(first.persistProgress, true);
  assert.equal(first.pauseReason, 'camp');
  assert.equal(first.players.length, 1);
  assert.equal(first.players[0].gold, 420);
  send('director', { action: hotkeys.F6, payload: {} });
  assert.equal((await receive('directorResult')).ok, false);
  await receive('error');
  send('campVisit', { open: true });
  await state(s => s.pauseReason === 'shop');
  send('buySeasonSet', { season: 'summer' });
  await receive('campResult');
  const bought = await state();
  assert.equal(bought.players[0].gold, 0);
  summerSet(bought.players[0]);
  send('campVisit', { open: false });
  await state(s => s.pauseReason === 'camp');
  send('input', { x: 0, y: -1, seq: 1 });
  const outside = await state(s => s.players[0].inputAck === 1 && !s.players[0].inCamp);
  assert.ok(!outside.paused && outside.players[0].y < first.players[0].y);
  send('input', { x: 0, y: 0, seq: 2 });
  await state(s => s.players[0].inputAck === 2);
  send('ability', { slot: 'primary' });
  await state(s => s.players[0].abilityCooldowns.primary > 0);
  // The wire clock is rounded. Nine displayed seconds guarantees at least one
  // experience point from eight active seconds, even if no enemy dropped gold.
  const active = await state(s => s.time >= 9 && s.enemies.length > 0);
  assert.ok(active.persistProgress && !active.players[0].godMode);
  send('abandon');
  const final = await state(s => s.status === 'defeat');
  assert.equal((await receive('room')).room.status, 'ended');
  const { result, profile } = await receive('result');
  assert.equal(result.settlement, 'abandoned');
  assert.equal(result.preset, 'standard');
  assert.equal(result.sandboxRun, false);
  assert.equal(result.bankRate, 0.5);
  assert.equal(result.bankedCoins, Math.round(final.coins * 0.5 * 100) / 100);
  assert.equal(profile.coins, result.bankedCoins);
  assert.ok(result.experience > 0);
  assert.equal(result.experience, Math.floor(result.time / 8 + result.kills / 20));
  assert.equal(profile.experience, result.experience);
  send('leave');
  await receive('left');
  return profile;
}

test('实机协议 · dev/demo 双开隔离，舞台 F1–F7，标准局交易与结算，重启复读', async () => {
  const created = mkdirSync(scratch, { recursive: true });
  const root = mkdtempSync(join(scratch, 'run-'));
  const devDir = join(root, 'dev');
  const demoDir = join(root, 'demo');
  const save = join(devDir, 'profiles.json');
  let original, settled;
  try {
    await withService(root, 'dev', async dev => {
      original = await login(dev, 'dev');
      dev.send('unlock');
      assert.match((await dev.receive('error')).message, /已停用/);
      dev.send('rename', { name: '开发测试' });
      assert.equal((await dev.receive('profile')).profile.name, '开发测试');
      const room = await createRoom(dev, 'standard');
      const before = readFileSync(save);
      await withService(root, 'demo', async demo => {
        assert.notEqual(dev.port, demo.port);
        await stageRun(demo, room, demoDir);
      });
      assert.ok(!existsSync(demoDir), 'demo 关闭时写入了数据');
      assert.ok(before.equals(readFileSync(save)), 'demo 影响了开发版存档');
      settled = await standardRun(dev, room);
    });
    assert.deepEqual(readdirSync(devDir), ['profiles.json']);
    const profiles = JSON.parse(readFileSync(save, 'utf8'));
    assert.equal(Object.keys(profiles).length, 1);
    assert.ok(profiles[original.playerId]?.name === '开发测试', '开发版未保存改名');
    await withService(root, 'dev', async restarted => {
      const restored = await login(restarted, 'dev', original.token);
      assert.ok(restored.playerId === original.playerId, '重启后未恢复原玩家');
      assert.ok(isDeepStrictEqual(restored.profile, settled), '重启后档案与结算不符');
    });
  } finally {
    rmSync(root, { recursive: true, force: true, maxRetries: 3 });
    if (created) {
      try { rmdirSync(scratch); } catch (error) {
        if (!['ENOENT', 'ENOTEMPTY', 'EEXIST'].includes(error.code)) throw error;
      }
    }
  }
});
