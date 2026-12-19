// Run with node work/w5/tests/gameplay.mjs. Use --measure on either revision for the same inputs.
import assert from 'node:assert/strict';
import {
  createGame, tick, setInput, spawnEnemy, snapshot, choose, lockTarget, placeSignal,
  directorAction, EXPLORATION_SITES, rescueRequirement,
} from '../source/app/game.js';
import {
  SLOTS, merchantItems, affinity, outgoing, campAction, awardGold, buySeasonSet,
  reforgeAllEquipment, enemyGrowth, bankRunGold, runeReward,
} from '../source/app/campaign.js';
import { CAMP, REGIONS, inCamp, WORLD, TREE_OBSTACLES, ROCK_OBSTACLES } from '../source/app/public/world.js';
import { obstaclesNear, segmentBlockedByObstacle } from '../source/app/public/collision.js';

const dt = 1 / 30;
const human = { id: 'hero', character: 'shade' };
const buddy = (character = 'bloom') => ({ id: 'ally', character, isBot: true });
const gap = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
const bosses = g => g.enemies.filter(e => e.hp > 0 && ['boss', 'mini'].includes(e.kind));
function run(options = {}) {
  const g = createGame({ players: [human], seed: 71, ...options });
  // Isolate the encounters under test. Normal combat, collisions, pickups and clocks still run.
  g.spawnBudget = -10000;
  return g;
}
function isolate(g) {
  g.rules.miniAt = g.rules.duration + 1;
  g.rules.fieldBossInterval = 0;
}
function at(g, t) {
  g.time = g.elapsed = t - dt;
  tick(g, dt);
}
function steps(g, n) { for (let i = 0; i < n; i++) tick(g, dt); }
function settleChoices(g) {
  for (const p of g.players) while (p.choices.length) assert.ok(choose(g, p.id, p.choices[0].id, p.choicesReadyAt));
}
function equip(g, season, level = 1) {
  const p = g.players[0];
  assert.equal(buySeasonSet(g, p.id, season), null);
  if (level > 1) awardGold(g, 1140);
  for (const s of SLOTS) for (let i = 1; i < level; i++) {
    assert.equal(campAction(g, p.id, { action: 'upgrade', slot: s.id }), null);
  }
}
function sideRun(difficulty = 'normal') {
  const g = run({ difficulty });
  const p = g.players[0], site = EXPLORATION_SITES[0];
  Object.assign(p, { x: site.x, y: site.y, godMode: true, skills: [] });
  at(g, 60);
  steps(g, 62);
  return g;
}
function leaveWest() {
  const g = run({ players: [human, buddy()] });
  equip(g, 'winter');
  const [p, bot] = g.players;
  p.x = 2200;
  steps(g, 60);
  return { gear: Object.keys(bot.runGear).length, distance: Math.round(gap(bot, p)) };
}
function rescue(character) {
  const g = run({ players: [human, buddy(character)] });
  const [p, bot] = g.players;
  Object.assign(p, { x: 1990, y: 1350, hp: 1 });
  Object.assign(bot, { x: 2330, y: 1350 });
  placeSignal(g, p.id, 2800, 1300);
  spawnEnemy(g, 'tank', { x: p.x - 20, y: p.y });
  tick(g, dt);
  assert.ok(p.dead, 'actual contact damage must knock the human down');
  let progress = 0;
  for (let i = 0; i < 450 && p.dead && g.status === 'playing'; i++) {
    tick(g, dt);
    progress = Math.max(progress, p.reviveProgress);
  }
  return { g, p, bot, progress };
}
function duel(region, moving) {
  const g = run({ players: [{ ...human, metaLevel: 30, stars: 5, recoveryTraining: 3, equipment: ['mossCloak'] }] });
  isolate(g);
  equip(g, region.id, 4);
  const p = g.players[0];
  Object.assign(p, { x: 2110, y: 1350 });
  g.time = g.elapsed = 540;
  const boss = spawnEnemy(g, 'boss', { region, x: 2440, y: 1350 });
  let hits = 0, warnings = 0;
  for (let i = 0; i < 900; i++) {
    const hp = p.hp;
    if (moving) setInput(g, p.id, { x: Math.cos(.055 * i), y: -Math.sin(.055 * i) });
    tick(g, dt);
    if (p.hp < hp) hits++;
    warnings += g.effects.filter(f => f.enemy && f.ttl === f.maxTtl && f.kind === 'telegraph').length;
    settleChoices(g);
  }
  return { season: region.id, moving, seconds: +(g.time - 540).toFixed(2), hp: +p.hp.toFixed(2), maxHp: p.maxHp, hits, warnings, bossHp: boss.maxHp };
}
function doubleCast() {
  const g = run();
  isolate(g);
  const p = g.players[0];
  Object.assign(p, { x: 2000, y: 1400 });
  const pair = [1750, 2250].map(x => spawnEnemy(g, 'boss', { x, y: 1400 }));
  for (const boss of pair) Object.assign(boss, { phase: 3, attackCd: 0 });
  tick(g, dt);
  return { g, pair };
}
const results = REGIONS.flatMap(region => [duel(region, false), duel(region, true)]);
const preview = sideRun();
at(preview, 75);
console.log('75s', { scheduled: preview.bossSpawnCount, live: bosses(preview).length }, 'west', leaveWest(), 'slams', doubleCast().g.hazards.length);
console.log('rescue', ['bloom', 'shade', 'gale', 'blade'].map(character => {
  const { g, p } = rescue(character);
  return [character, g.status, p.dead ? 'down' : +g.time.toFixed(2)];
}));
console.table(results);
if (process.argv.includes('--measure')) process.exit(0);

let failed = 0, passed = 0;
function check(name, fn) {
  try { fn(); passed++; }
  catch (error) { failed++; console.error(name, error.stack); }
}
check('scheduled bosses preempt optional encounters without free kills or lost guardians', () => {
  const g = sideRun(), field = bosses(g).find(e => e.fieldBoss), guardian = bosses(g).find(e => e.monumentSiteId);
  assert.ok(field && guardian);
  guardian.hp *= .4;
  at(g, 75);
  assert.equal(g.bossSpawnCount, 1);
  assert.equal(bosses(g).length, 2);
  assert.ok(bosses(g).includes(guardian));
  at(g, 150);
  assert.equal(g.bossSpawnCount, 2);
  assert.equal(bosses(g).filter(e => e.scheduledBoss).length, 2);
  assert.equal(g.kills, 0);
  assert.equal(g.coins, 0);
  assert.equal(snapshot(g).monuments[0].active, true);
  for (const e of bosses(g)) e.hp = 0;
  tick(g, dt);
  settleChoices(g);
  tick(g, dt);
  assert.equal(g.bossKills, 2);
  assert.ok(bosses(g).includes(guardian) && bosses(g).includes(field));
  assert.ok(Math.abs(guardian.hp / guardian.maxHp - .4) < .0001);
  assert.equal(g.fieldBossCount, 1);
  assert.equal(g.bossLog.length, 2);
  assert.ok(g.bossLog.every(e => e.defeated));
});
for (const [difficulty, cap] of [['normal', 2], ['nightmare', 3]]) {
  check(`${difficulty} eight waves, hard cap, no skipped wave or extra runes`, () => {
    const g = sideRun(difficulty);
    for (let n = 1; n <= 8; n++) {
      at(g, n * 75);
      assert.equal(g.bossSpawnCount, n);
      assert.ok(bosses(g).length <= cap);
      const wave = bosses(g).find(e => e.wave === n);
      assert.equal(wave.season, REGIONS[(n - 1) % 4].id);
      assert.equal(g.bossLog[n - 1].at, n * 75);
      wave.hp = 0;
      tick(g, dt);
      settleChoices(g);
      assert.equal(g.bossKills, n);
      assert.equal(g.status, n === 8 ? 'victory' : 'playing');
    }
    assert.equal(g.kills, 8);
    assert.equal(runeReward(g, true), 160);
    assert.equal(g.coins, 0);
    assert.ok(g.finalSpawned && g.finalKilled);
  });
}
check('missed field minutes do not spawn a backlog', () => {
  const g = run();
  Object.assign(g.players[0], { x: 2100, godMode: true, skills: [] });
  g.rules.miniAt = 999;
  at(g, 60);
  at(g, 120);
  at(g, 300);
  for (const boss of bosses(g)) boss.hp = 0;
  tick(g, dt);
  settleChoices(g);
  steps(g, 2);
  assert.equal(bosses(g).length, 0);
  assert.equal(g.fieldBossCount, 1);
  at(g, 360);
  assert.equal(g.fieldBossCount, 2);
});
check('side kills pay once, no boss kill credit or starter gold banked', () => {
  const g = sideRun(), p = g.players[0];
  for (const boss of bosses(g)) Object.assign(boss, { x: p.x, y: p.y, hp: 0 });
  tick(g, dt);
  settleChoices(g);
  tick(g, dt);
  assert.equal(g.kills, 2);
  assert.equal(g.bossKills, 0);
  assert.equal(g.miniKilled, false);
  assert.equal(g.coins, 140);
  assert.equal(runeReward(g, false), 0);
  const profile = { coins: 10 };
  assert.equal(bankRunGold(profile, p), 140);
  assert.equal(bankRunGold(profile, p), 0);
  assert.equal(profile.coins, 150);
});
check('gear copied on exit, no shared slots, free stats, gold or growth', () => {
  const g = run({ players: [human, buddy()] });
  const [p, bot] = g.players;
  assert.equal(outgoing(p, { kind: 'boss', season: 'winter' }), .65);
  equip(g, 'winter');
  assert.equal(affinity(p, 'winter').mitigation, .48);
  assert.equal(outgoing(p, { kind: 'boss', season: 'winter' }), 2);
  const humanStats = () => [p.maxHp, p.power, p.speed, p.armor, p.gold, p.earnedGold, enemyGrowth(g, 'boss').gearRank];
  const before = humanStats();
  setInput(g, p.id, { x: -1 });
  steps(g, 30);
  assert.deepEqual(bot.runGear, p.runGear);
  assert.notEqual(bot.runGear.head, p.runGear.head);
  assert.equal(bot.power, p.power);
  assert.deepEqual(humanStats(), before);
  setInput(g, p.id, {});
  Object.assign(p, { x: CAMP.x, y: CAMP.y });
  awardGold(g, 83);
  assert.equal(reforgeAllEquipment(g, p.id, 'summer'), null);
  assert.equal(campAction(g, p.id, { action: 'upgrade', slot: 'head' }), null);
  assert.equal(bot.runGear.head.season, 'winter');
  const after = humanStats();
  bot.hp = bot.maxHp / 2;
  p.x -= 300;
  tick(g, dt);
  assert.deepEqual(bot.runGear, p.runGear);
  assert.equal(bot.runGear.head.id, 'head-summer');
  assert.equal(bot.runGear.head.level, 2);
  // Bloom may cast a garden on the first tick. Account for actual healing and regeneration.
  assert.ok(Math.abs(bot.hp - (bot.maxHp / 2 + bot.regen * dt + g.stats.healing)) < 1e-8);
  assert.deepEqual(humanStats(), after);
  assert.ok(Math.abs(bot.power - p.power) < 1e-9);
  assert.ok(merchantItems.some(item => item.id === bot.runGear.head.id));
});
check('opposite camp exit does not strand companion', () => assert.ok(leaveWest().distance < 255));
for (const role of ['bloom', 'shade', 'gale', 'blade']) {
  check(`${role} attacks a downed human despite an old signal`, () => {
    const { g, p, bot, progress } = rescue(role);
    assert.equal(g.status, 'playing');
    assert.ok(progress > 0 && progress < rescueRequirement(1));
    assert.ok(!p.dead && p.invulnerable >= 2.9);
    assert.equal(p.reviveProgress, 0);
    assert.equal(p.downCount, 1);
    tick(g, dt);
    assert.notEqual(bot.targetId, p.id);
  });
}
check('shade moves to a clear shot when cover blocks rescue', () => {
  const cover = obstaclesNear(1300, 1050, 400).filter(o => Math.abs(o.x - 1300) < 400 && Math.abs(o.y - 1050) < 400);
  assert.ok(cover.length > 0);
  const stress = process.argv.includes('--stress');
  const directions = stress ? 8 : 4, rates = stress ? [10, 20, 30, 60] : [30];
  const missed = [];
  for (const rate of rates) for (const obstacle of cover) for (let i = 0; i < directions; i++) {
    const angle = i * 2 * Math.PI / directions, dx = Math.cos(angle), dy = Math.sin(angle);
    const g = run({ players: [{ ...human, character: 'bloom' }, buddy('shade')] });
    const [p, bot] = g.players, offset = obstacle.radius + p.radius + 2;
    Object.assign(p, { x: obstacle.x + dx * offset, y: obstacle.y + dy * offset, dead: true, hp: 0, downCount: 1 });
    Object.assign(bot, { x: obstacle.x - dx * 240, y: obstacle.y - dy * 240 });
    assert.ok(segmentBlockedByObstacle(bot, p, 14));
    let best = 0;
    for (let frame = 0; frame < 13 * rate && p.dead && g.status === 'playing'; frame++) {
      tick(g, 1 / rate);
      best = Math.max(best, p.reviveProgress);
    }
    if (p.dead || !best || g.status !== 'playing') missed.push([obstacle.id, rate, i]);
  }
  console.log('obstructed rescue', { cases: cover.length * directions * rates.length, missed: missed.length });
  assert.deepEqual(missed, []);
});
check('team wipe still ends the run', () => {
  const g = run({ players: [human, buddy()] });
  for (const p of g.players) Object.assign(p, { hp: 0, dead: true });
  tick(g, dt);
  assert.equal(g.status, 'defeat');
});
check('independent special cooldowns and intact warnings', () => {
  const { g, pair } = doubleCast();
  assert.equal(g.hazards.filter(h => h.kind === 'bossSlam').length, 2);
  assert.equal(new Set(snapshot(g).effects.filter(f => f.kind === 'slamWarning').map(f => f.sourceId)).size, 2);
  pair[0].hp = 0;
  tick(g, dt);
  assert.equal(g.hazards.length, 1);
  assert.equal(g.hazards[0].sourceId, pair[1].id);
});
check('matched gear preserves room for movement in each season', () => {
  for (let i = 0; i < results.length; i += 2) {
    const [still, mobile] = results.slice(i, i + 2);
    assert.equal(still.seconds, 30);
    assert.equal(mobile.seconds, 30);
    assert.equal(still.bossHp, mobile.bossHp);
    assert.ok(still.hp < mobile.hp && mobile.hp > mobile.maxHp * .6);
    // Recorded with this seed and these same controls before adding aftershocks.
    const baseline = { spring: [269.55, 503.68], summer: [210.23, 507], autumn: [261.68, 478.24], winter: [221.60, 465.59] }[still.season];
    assert.ok(still.hp < baseline[0] - 10, still.season + ' stationary pressure');
    assert.ok(mobile.hp >= baseline[1] - 1, still.season + ' moving should remain effective');
  }
});
check('permanent and mixed gear never copies legacy items, stars or training; downed ally stays down', () => {
  const g = run({ players: [{ ...human, permanentGear: { head: 'winter' }, stars: 4, recoveryTraining: 3, equipment: ['mossCloak'] }, buddy()] });
  const [p, bot] = g.players;
  Object.assign(bot, { dead: true, hp: 0, x: 2050, y: 1400, downCount: 1 });
  assert.equal(campAction(g, p.id, { action: 'buy', itemId: 'boots-spring' }), null);
  assert.equal(campAction(g, p.id, { action: 'upgrade', slot: 'head' }), null);
  tick(g, dt);
  assert.equal(g.time, 0);
  assert.deepEqual(bot.runGear, {});
  Object.assign(p, { x: 1950, y: 1400 });
  tick(g, dt);
  assert.deepEqual(bot.runGear, p.runGear);
  assert.equal(bot.hp, 0);
  assert.equal(bot.stars, 0);
  assert.equal(bot.recoveryTraining, 0);
  assert.deepEqual(bot.equipment, []);
  assert.ok(bot.dead && lockTarget(g, p.id, bot.id));
  steps(g, 120);
  assert.ok(!bot.dead && bot.hp > 0);
  assert.equal(p.targetId, null);
  assert.equal(rescueRequirement(2), 300);
  assert.equal(rescueRequirement(12), 1100);
});
check('camp, signal and obstacle navigation never trigger an AI-only monument', () => {
  const g = run({ players: [human, buddy()] });
  const [p, bot] = g.players, site = EXPLORATION_SITES[0];
  Object.assign(bot, { x: site.x, y: site.y, input: { x: -1, y: 0 } });
  const oldGap = gap(bot, p);
  steps(g, 20);
  assert.ok(inCamp(p) && gap(bot, p) < oldGap);
  Object.assign(p, { x: site.x + 400, y: site.y });
  Object.assign(bot, { x: site.x, y: site.y });
  placeSignal(g, p.id, site.x, site.y);
  steps(g, 75);
  assert.equal(bosses(g).length, 0);
  assert.equal(g.monumentCooldowns[site.id], 0);
});
check('no mid-fight equipment duplication or AI perks applied to the hero', () => {
  const g = run({ players: [human, buddy()] });
  const [p, bot] = g.players;
  equip(g, 'summer', 4);
  const stats = a => [a.power, a.armor, a.maxHp, a.crit, a.speed, a.castSpeed, a.regen].map(v => +v.toFixed(8));
  const start = stats(p);
  for (let i = 0; i < 5; i++) {
    p.x = CAMP.x;
    tick(g, dt);
    p.x = CAMP.x - 350;
    steps(g, 3);
    assert.deepEqual(stats(p), start);
    assert.deepEqual(stats(bot), start);
  }
  assert.notEqual(bot.runGear.head.bias, p.runGear.head.bias);
  assert.equal(bot.gold - p.gold, 1560);
});
function opening({ difficulty = 'normal', preset = 'standard', time = 540, geared = true, kind = 'boss', veteran = true } = {}) {
  const g = run({ preset, difficulty, players: [veteran ? { ...human, metaLevel: 30, stars: 5 } : human] });
  g.enemies.length = 0;
  isolate(g);
  const p = g.players[0];
  Object.assign(p, { x: CAMP.x, y: CAMP.y });
  if (geared) equip(g, 'spring', 4);
  Object.assign(p, { x: 2040, y: 1390 });
  g.time = g.elapsed = time;
  const boss = spawnEnemy(g, kind, { region: REGIONS[0], x: 2560, y: 1390 });
  boss.attackCd = 0;
  tick(g, dt);
  return { g, p, boss, mark: snapshot(g).effects.find(e => e.enemy && e.kind === 'telegraph' && e.sourceId === boss.id) };
}
check('late ground warning is fixed, cancellable, walkable and preserves existing HP', () => {
  for (const mode of ['stand', 'walk', 'kill']) {
    const { g, p, boss, mark } = opening();
    assert.ok(mark && mark.ttl >= 1.2 && gap(mark, p) < 1);
    assert.equal(boss.maxHp, 52093);
    const hazard = g.hazards.find(h => h.sourceId === boss.id);
    assert.equal(hazard.radius, mark.radius);
    assert.ok(hazard.damage <= boss.damage);
    if (mode === 'walk') setInput(g, p.id, { y: -1 });
    if (mode === 'kill') boss.hp = 0;
    const frames = Math.floor(mark.ttl / dt);
    steps(g, frames - 2);
    assert.equal(p.hp, p.maxHp);
    steps(g, 4);
    assert.equal(p.hp < p.maxHp, mode === 'stand');
    assert.ok(!g.hazards.some(h => h.sourceId === boss.id));
  }
});
check('new pressure excludes beginner, early, undergeared, mini and stage', () => {
  for (const options of [{ difficulty: 'beginner' }, { time: 375 }, { veteran: false }, { geared: false }, { kind: 'mini' }, { preset: 'stage', time: 155 }]) {
    const { mark, boss } = opening(options);
    assert.equal(boss.phase, 1);
    assert.equal(mark, undefined);
  }
});
check('stage preset, duration, choices, F1–F7 and sandbox settlement', () => {
  const g = run({ preset: 'stage' });
  assert.equal(g.rules.duration, 210);
  assert.equal(g.persistProgress, false);
  for (const action of ['teleportSeason', 'grantLevel', 'equipSeasonSet', 'summonSeasonBoss', 'triggerCoopCombo', 'toggleGod', 'showcaseVictory']) {
    assert.ok(directorAction(g, human.id, action).ok, action);
    settleChoices(g);
  }
  assert.ok(g.stageComplete && g.status === 'victory');
  const timeout = run({ preset: 'stage' });
  at(timeout, 210);
  assert.equal(timeout.status, 'defeat');
  assert.equal(timeout.fieldBossCount, 0);
});
check('all primary slots occupied: keep the next wave pending, do not displace a primary', () => {
  const g = run();
  Object.assign(g.players[0], { x: 2050, y: 1400, skills: [], godMode: true });
  at(g, 75);
  at(g, 150);
  at(g, 225);
  assert.deepEqual(bosses(g).map(e => e.wave), [1, 2]);
  assert.equal(g.bossSpawnCount, 2);
  bosses(g)[0].hp = 0;
  tick(g, dt);
  assert.deepEqual(bosses(g).map(e => e.wave), [2, 3]);
  assert.equal(g.bossKills, 1);
  assert.equal(g.bossLog.length, 3);
  assert.equal(g.bossLog.filter(e => e.defeated).length, 1);
});
check('no hanging solo game when the companion cannot make progress', () => {
  const g = run({ players: [human, buddy('blade')] });
  const [p, bot] = g.players;
  Object.assign(p, { x: 500, y: 400, hp: 0, dead: true, downCount: 1 });
  Object.assign(bot, { x: 4300, y: 2800, speed: 0, dashCd: 30 });
  steps(g, 30 * 11);
  assert.equal(g.status, 'playing');
  steps(g, 35);
  assert.equal(g.status, 'defeat');
  assert.equal(p.reviveProgress, 0);
});
check('rescue clocks and encounter queues are simulation-only', () => {
  const g = sideRun();
  at(g, 75);
  assert.equal(g.waitingBosses.length, 1);
  const s = JSON.parse(JSON.stringify(snapshot(g)));
  for (const key of ['waitingBosses', 'fieldAttempt', 'rescueUntil', 'bossSpecialReadyAt']) assert.ok(!(key in s));
  assert.ok(s.enemies.every(e => !('bossSpecialReadyAt' in e)));
  assert.equal(s.fieldBossCount, 1);
  assert.equal(s.bossSpawnCount, 1);
  assert.equal(s.bossKills, 0);
});
check('the last scheduled kill wins on the same tick as a wipe', () => {
  const g = run(), p = g.players[0];
  Object.assign(p, { x: 2000, y: 1400, skills: [] });
  for (let wave = 1; wave <= 8; wave++) {
    at(g, 75 * wave);
    bosses(g).find(e => e.wave === wave).hp = 0;
    if (wave === 8) Object.assign(p, { dead: true, hp: 0 });
    tick(g, dt);
    settleChoices(g);
  }
  assert.equal(g.status, 'victory');
  assert.equal(g.bossKills, 8);
  assert.equal(g.reward, 300);
});
check('ordinary co-op partner never inherits the host loadout', () => {
  const g = run({ players: [human, { id: 'friend', character: 'gale' }] });
  const [p, friend] = g.players;
  equip(g, 'spring');
  p.x = 2150;
  friend.x = 2020;
  tick(g, dt);
  assert.deepEqual(friend.runGear, {});
  assert.equal(friend.power, 1);
  assert.equal(friend.gold, 420);
  p.dead = true;
  tick(g, dt);
  assert.equal(g.status, 'playing');
  assert.equal(friend.targetId, null);
});
check('actual first arrow matches the catalog for zero and six matching pieces', () => {
  for (const equipped of [false, true]) {
    const g = run(), p = g.players[0];
    if (equipped) equip(g, 'spring');
    Object.assign(p, { x: 2100, y: 1400 });
    const boss = spawnEnemy(g, 'boss', { x: 2300, y: 1400, region: REGIONS[0] });
    const multiplier = equipped ? 2 : .65;
    const stats = snapshot(g).players[0].affinities.spring;
    assert.equal(stats.bossAttack, multiplier);
    assert.equal(stats.mitigation, equipped ? .48 : 0);
    for (let i = 0; i < 15 && boss.hp === boss.maxHp; i++) tick(g, dt);
    const hit = g.effects.find(f => f.kind === 'hit' && f.source === 'shadowArrow');
    assert.ok(hit && !hit.critical);
    const loss = boss.maxHp - boss.hp;
    assert.equal(hit.amount, Math.round(loss));
    assert.ok(Math.abs(loss - (equipped ? 133.92 : 31.2)) < 1e-6);
    assert.ok(Math.abs(loss / (40 * 1.2 * p.power) - multiplier) < 1e-6);
    assert.equal(!!hit.counter, equipped);
  }
});
function mapRescues() {
  const free = (x, y) => x > 22 && x < WORLD.width - 22 && y > 22 && y < WORLD.height - 22 &&
    Math.hypot(x - CAMP.x, y - CAMP.y) > CAMP.radius + 30 &&
    !obstaclesNear(x, y, 78).some(o => Math.hypot(x - o.x, y - o.y) < 22 + o.radius);
  const missed = [], clipped = [], grove = [];
  let checked = 0, slowest = 0;
  for (const o of [...TREE_OBSTACLES, ...ROCK_OBSTACLES]) {
    for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
      const x = o.x + dx * (o.radius + 24), y = o.y + dy * (o.radius + 24);
      const bx = o.x - dx * 240, by = o.y - dy * 240;
      if (!free(x, y) || !free(bx, by)) continue;
      const g = run({ players: [{ ...human, character: 'bloom' }, buddy('shade')] });
      const [p, bot] = g.players;
      Object.assign(p, { x, y, dead: true, hp: 0, downCount: 1 });
      Object.assign(bot, { x: bx, y: by });
      assert.ok(segmentBlockedByObstacle(bot, p, 14));
      checked++;
      if ((o.id === 'tree-70' && dx === 1) || (o.id === 'tree-127' && dx === -1)) grove.push(o.id);
      let hit = false, crossed = false;
      for (let i = 0; i < 20 * 30 && p.dead && g.status === 'playing'; i++) {
        const ax = bot.x, ay = bot.y;
        tick(g, dt);
        hit ||= g.projectiles.some(b => b.ownerId === bot.id && b.kind === 'shadowArrow' && b.hit.has(p.id));
        // Sweep the whole body between ticks, including diagonal cuts across a trunk.
        const vx = bot.x - ax, vy = bot.y - ay, length = Math.hypot(vx, vy);
        if (!length) continue;
        for (const obstacle of obstaclesNear(ax, ay, length + bot.radius + 24)) {
          const t = Math.max(0, Math.min(1, ((obstacle.x - ax) * vx + (obstacle.y - ay) * vy) / (length * length)));
          if (Math.hypot(ax + vx * t - obstacle.x, ay + vy * t - obstacle.y) < bot.radius + obstacle.radius - 1e-7) crossed = true;
        }
      }
      if (crossed) clipped.push([o.id, dx, dy]);
      if (p.dead || g.status !== 'playing' || !hit) missed.push([o.id, dx, dy]);
      slowest = Math.max(slowest, g.time);
    }
  }
  return { checked, missed, clipped, grove, slowest: +slowest.toFixed(3) };
}
if (process.argv.includes('--stress')) check('map-wide obstructed rescues within 20 seconds', () => {
  const result = mapRescues();
  console.log('map rescue', result);
  // The old 552 lanes plus the two newly accessible sides of the winter grove.
  assert.deepEqual(result.grove, ['tree-70','tree-127']);
  assert.equal(result.checked - result.grove.length, 552);
  assert.equal(result.checked, 554);
  assert.deepEqual(result.missed, []);
  assert.deepEqual(result.clipped, []);
});
// Optional full-clock simulation with real ambient spawns, collisions, AI and enemy limits.
// Script only the first seven primary kills. Leave the eighth alive for the timeout case.
if (process.argv.includes('--stress')) for (const allowLevelUps of [true, false]) {
  check('continuous normal run, auto-upgrades ' + allowLevelUps, () => {
    const g = createGame({ players: [human], seed: 71 });
    const p = g.players[0], site = EXPLORATION_SITES[0];
    Object.assign(p, { x: site.x, y: site.y, godMode: true, skills: [] });
    if (!allowLevelUps) p.nextXp = 1e9;
    const times = [];
    let peak = 0, last;
    for (let frame = 0; frame < 7260 && g.status === 'playing'; frame++) {
      settleChoices(g);
      tick(g, .1);
      const live = bosses(g);
      peak = Math.max(peak, live.length);
      assert.ok(live.length <= 2 && g.enemies.length <= 112);
      if (g.bossSpawnCount > times.length) times.push(+g.time.toFixed(2));
      for (const e of live) {
        if (e.wave < 8 && g.time > e.wave * 75 + 2) e.hp = 0;
        if (e.wave === 8) last = e;
      }
    }
    console.log({ allowLevelUps, times, peak, enemies: g.stats.maxEnemies, kills: g.bossKills, seconds: +g.time.toFixed(2), status: g.status });
    assert.deepEqual(times, [75, 150, 225, 300, 375, 450, 525, 600]);
    assert.equal(peak, 2);
    assert.equal(g.stats.maxEnemies, 112);
    if (allowLevelUps) {
      assert.equal(last.lastHitBy, p.id);
      assert.equal(g.status, 'victory');
      assert.equal(g.bossKills, 8);
    } else {
      assert.equal(g.time, 720);
      assert.equal(g.status, 'defeat');
      assert.equal(g.bossKills, 7);
    }
  });
}
console.log({ passed, failed });
if (failed) process.exitCode = 1;
