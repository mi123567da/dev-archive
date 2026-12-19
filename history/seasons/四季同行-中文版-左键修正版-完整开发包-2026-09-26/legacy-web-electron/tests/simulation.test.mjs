import test from 'node:test';
import assert from 'node:assert/strict';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';
import * as engine from '../game.js';
import { syncPets, updatePets } from '../pets.js';
import { campAction, CAMP_RULES } from '../campaign.js';
import { playerArena, CAMP } from '../public/world.js';
import { resolveBodies, segmentBlockedByObstacle } from '../public/collision.js';
import { createScenario } from '../scripts/benchmark-simulation.mjs';

function game(characters = ['shade', 'bloom']) {
  const g = engine.createGame({ seed: 4721, players: characters.map((character, i) => ({ id: `p${i}`, character })) });
  for (const p of g.players) { p.skills = []; p.nextXp = 1e12; }
  return g;
}
function outside(g) { for (const [i, p] of g.players.entries()) { p.x = 1200 + i * 80; p.y = 1100; } return g; }
function projectile(g, props = {}) {
  const p = g.players[0];
  return { id: 'test-bullet', x: p.x, y: p.y, vx: 0, vy: 0, angle: 0, radius: 8, damage: 50,
    ttl: 3, kind: 'wind', ownerId: p.id, enemy: false, pierce: 1, hit: new Set(), ...props };
}

test('creation, normalized input, dash distance, cooldown and invulnerability', () => {
  const g = outside(game(['shade'])), p = g.players[0], x = p.x;
  assert.equal(engine.setInput(g, p.id, { x: 1, y: 1, dash: true, aimX: Infinity }), true);
  assert.ok(Math.abs(Math.hypot(p.input.x, p.input.y) - 1) < 1e-12);
  engine.tick(g, 1 / 30);
  assert.ok(p.x > x + 20); assert.equal(p.dashCd, 1.9); assert.ok(p.invulnerable > 0);
  engine.setInput(g, p.id, { x: 1, y: 0, dash: false });
  engine.tick(g, 1 / 30);
  engine.setInput(g, p.id, { x: 1, y: 0, dash: true });
  engine.tick(g, 1 / 30);
  assert.ok(p.dashCd < 1.9); assert.ok(p.dashCd > 1.8);
});

test('all character abilities obey cooldowns and paused upgrade state', () => {
  for (const character of ['shade', 'bloom', 'gale']) {
    const g = outside(game([character])), p = g.players[0];
    assert.equal(engine.activateAbility(g, p.id, 'utility'), true);
    for (const slot of ['primary', 'secondary']) assert.equal(engine.activateAbility(g, p.id, slot), true, `${character} ${slot}`);
    for (const slot of ['primary', 'secondary', 'utility']) assert.equal(engine.activateAbility(g, p.id, slot), false);
    for (const slot of Object.keys(p.abilityCooldowns)) p.abilityCooldowns[slot] = 0;
    p.choices = [{ id: 'pending' }];
    const time = g.time;
    assert.equal(engine.activateAbility(g, p.id, 'primary'), false);
    engine.tick(g, 1 / 30); assert.equal(g.time, time);
  }
});

test('high speed projectiles hit swept targets and preserve pierce array order', () => {
  const g = outside(game(['shade'])), p = g.players[0];
  const first = engine.spawnEnemy(g, 'grunt'), second = engine.spawnEnemy(g, 'grunt');
  for (const [i, e] of [first, second].entries()) { e.x = p.x + 150 - i * 80; e.y = p.y; e.frozen = 100; }
  const hp = first.hp;
  g.projectiles = [projectile(g, { vx: 9000 })];
  engine.tick(g, 1 / 30);
  assert.ok(first.hp < hp); assert.equal(second.hp, second.maxHp);
  assert.equal(g.projectiles.length, 0);
});

test('enemy projectile hits the swept player and live pets, missing off-path targets', () => {
  const g = outside(game(['gale'])), p = g.players[0]; p.y = 900; p.regen = 0;
  p.petLevels.dog = 1; syncPets(g, p);
  const pet = g.pets[0]; pet.x = p.x + 120; pet.y = p.y - 100;
  g.projectiles = [projectile(g, { enemy: true, x: p.x - 120, vx: 7200, damage: 1 })];
  engine.tick(g, 1 / 30); assert.ok(p.hp < p.maxHp); assert.equal(pet.hp, pet.maxHp);
  p.hurtCd = 0;
  const hp = p.hp;
  g.projectiles = [projectile(g, { enemy: true, x: pet.x - 120, y: pet.y, vx: 7200, damage: 1 })];
  engine.tick(g, 1 / 30); assert.equal(p.hp, hp); assert.ok(pet.hp < pet.maxHp);
});

test('swept hit broadphase agrees with exact distance for tangents, stationary and 512 varied paths', () => {
  const paths = [
    [976, 1000, 976, 1000], [976.001, 1000, 976.001, 1000],
    [1024, 1000, 1024, 1000], [1023.999, 1000, 1023.999, 1000],
    [700, 1024, 1300, 1024], [1000, 1300, 1000, 700],
    [1300, 700, 700, 1300], [700, 700, 1300, 1300],
  ];
  let seed = 491;
  const random = () => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed / 2 ** 32; };
  const clearPaths = paths.filter(([x,y,x2,y2]) => !segmentBlockedByObstacle({x,y},{x:x2,y:y2},8));
  while (clearPaths.length < 520) {
    const path = Array.from({ length: 4 }, () => 650 + random() * 700);
    if (!segmentBlockedByObstacle({x:path[0],y:path[1]},{x:path[2],y:path[3]},8)) clearPaths.push(path);
  }
  for (const [x, y, x2, y2] of clearPaths) {
    const g = outside(game(['shade'])), e = engine.spawnEnemy(g, 'grunt');
    e.x = e.y = 1000; e.frozen = 100;
    const dx = x2 - x, dy = y2 - y, t = Math.max(0, Math.min(1, ((e.x - x) * dx + (e.y - y) * dy) / (dx * dx + dy * dy || 1)));
    const expected = Math.hypot(e.x - x - t * dx, e.y - y - t * dy) < e.radius + 8;
    g.projectiles = [projectile(g, { x, y, vx: dx * 30, vy: dy * 30, damage: 1 })];
    engine.tick(g, 1 / 30);
    assert.equal(e.hp < e.maxHp, expected, `path ${x},${y} -> ${x2},${y2}`);
  }
});

test('damage rescues a downed teammate and stops targeting them after revival', () => {
  const g = outside(game()), [owner, ally] = g.players;
  ally.dead = true; ally.hp = 0; ally.downCount = 2; ally.reviveProgress = 295;
  g.projectiles = [projectile(g, { x: ally.x, y: ally.y, damage: 5 }), projectile(g, { id: 'second', x: ally.x, y: ally.y, damage: 999 })];
  engine.tick(g, 1 / 30);
  assert.equal(ally.dead, false); assert.equal(ally.hp, ally.maxHp * .55);
  assert.equal(ally.invulnerable, 3); assert.equal(ally.reviveProgress, 0);
  assert.equal(g.projectiles.length, 1); assert.equal(g.projectiles[0].hit.has(ally.id), false);
  assert.equal(engine.rescueRequirement(2), 300); assert.equal(owner.dead, false);
});

test('pet nearest targeting preserves ties, living filters, range and corpse priority', () => {
  const g = outside(game(['gale', 'shade'])), [p, ally] = g.players;
  p.petLevels.spirit = 1; syncPets(g, p);
  const pet = g.pets[0]; pet.x = p.x; pet.y = p.y; pet.cooldown = 0;
  const first = engine.spawnEnemy(g, 'grunt'), second = engine.spawnEnemy(g, 'grunt');
  first.x = p.x + 80; first.y = p.y; second.x = p.x - 80; second.y = p.y;
  const hits = [], hooks = { hurtEnemy(_g, target) { hits.push(target.id); }, effect() {} };
  updatePets(g, 0, hooks); assert.equal(hits.pop(), first.id);
  first.hp = 0; pet.cooldown = 0; updatePets(g, 0, hooks); assert.equal(hits.pop(), second.id);
  ally.dead = true; ally.hp = 0; p.targetId = ally.id; pet.cooldown = 0;
  updatePets(g, 0, hooks); assert.equal(hits.pop(), ally.id);
  ally.dead = false; p.targetId = null; second.x = p.x + 650; pet.cooldown = 0;
  updatePets(g, 0, hooks); assert.equal(hits.length, 0);
});

test('camp purchases, forge, upgrades and teammate location rules stay compatible', () => {
  const g = game(), [p, ally] = g.players, start = p.gold;
  assert.equal(campAction(g, p.id, { action: 'buy', itemId: 'boots-spring' }), null);
  assert.equal(p.gold, start - 45); assert.equal(p.speed, 255);
  assert.equal(campAction(g, p.id, { action: 'forge', slot: 'boots', season: 'winter' }), null);
  assert.equal(p.runGear.boots.season, 'winter'); assert.equal(p.gold, start - 45 - CAMP_RULES.forgeCost);
  assert.equal(campAction(g, p.id, { action: 'upgrade', slot: 'boots' }), null);
  assert.equal(p.runGear.boots.level, 2); assert.equal(p.speed, 262.5);
  ally.x = 100; const gold = p.gold;
  assert.match(campAction(g, p.id, { action: 'buy', itemId: 'head-spring' }), /所有旅人/); assert.equal(p.gold, gold);
});

test('accelerated boss schedule, arena shrink, victory and reward settlement', () => {
  const g = outside(game(['shade']));g.fieldBossCount=100;
  // Jump the test clock directly; no time-acceleration hook is exposed in production.
  g.time = g.elapsed = 600 - 1 / 30; g.fieldBossCount = 24;
  engine.tick(g, 1 / 30);
  while(g.bossSpawnCount<8){for(const e of g.enemies.filter(e=>e.scheduledBoss&&e.hp>0))e.hp=0;engine.tick(g,1/30);}
  assert.equal(g.bossSpawnCount, 8); assert.equal(g.bossLog.length, 8);
  assert.deepEqual(g.bossLog.map(b => b.at), [75, 150, 225, 300, 375, 450, 525, 600]);
  assert.ok(g.enemies.filter(e => e.scheduledBoss).length<=2);
  assert.equal(g.status, 'playing'); assert.equal(g.finalSpawned, true);
  assert.deepEqual(engine.snapshot(g).arena, playerArena(g.time));
  for (const e of g.enemies) if (e.scheduledBoss) e.hp = 0;
  engine.tick(g, 1 / 30);
  assert.equal(g.status, 'victory'); assert.equal(g.bossKills, 8); assert.equal(g.reward, 300);
  assert.ok(g.bossLog.every(b => b.defeated));
  const time = g.time; engine.tick(g, 1 / 30); assert.equal(g.time, time);
});

test('Boss slam and wave retain full warning before damage', () => {
  for (const [phase, kind, warning] of [[3, 'bossSlam', 'slamWarning'], [4, 'bossWave', 'waveWarning']]) {
    const g = outside(game(['shade'])), p = g.players[0]; p.invulnerable = 100;
    const boss = engine.spawnEnemy(g, 'boss'); boss.x = p.x + 300; boss.y = p.y; boss.phase = phase; boss.attackCd = 0;
    engine.tick(g, 1 / 30);
    const hazard = g.hazards.find(h => h.kind === kind); assert.ok(hazard); assert.ok(hazard.ttl > 1.3);
    assert.ok(g.effects.some(e => e.kind === warning)); assert.equal(p.hp, p.maxHp);
    for (let i = 0; i < 43; i++) engine.tick(g, 1 / 30);
    assert.ok(!g.hazards.some(h => h.kind === kind));
    if (kind === 'bossWave') assert.ok(g.zones.some(z => z.kind === 'shockwave'));
    else assert.ok(g.effects.some(e => e.kind === 'landing'));
  }
});

test('last player death produces defeat; simultaneous final kill wins', () => {
  const g = game(['shade']); g.players[0].dead = true; g.players[0].hp = 0; g.coins = 100;
  engine.tick(g, 1 / 30); assert.equal(g.status, 'defeat'); assert.equal(g.reward, 65);
  const simultaneous = game(['shade']); simultaneous.players[0].dead = true; simultaneous.finalKilled = true;
  engine.tick(simultaneous, 1 / 30); assert.equal(simultaneous.status, 'victory');
});

test('dense body collision separates actors and keeps enemies outside the camp', () => {
  const g = game(['shade']);
  for (let i = 0; i < 60; i++) { const e = engine.spawnEnemy(g, 'grunt'); e.x = CAMP.x + 280; e.y = CAMP.y; }
  resolveBodies(g);
  for (const e of g.enemies) assert.ok(Math.hypot(e.x - CAMP.x, e.y - CAMP.y) >= CAMP.wardRadius + e.radius - 1e-9);
  const bodies = [...g.players, ...g.enemies];
  for (let i = 0; i < bodies.length; i++) for (let j = i + 1; j < bodies.length; j++) {
    assert.ok(Math.hypot(bodies[i].x - bodies[j].x, bodies[i].y - bodies[j].y) >= bodies[i].radius + bodies[j].radius);
  }
});

function legacyComparable(gameState){
  const copy=structuredClone(gameState);delete copy.noticePriority;delete copy.monumentCooldowns;
  for(const player of copy.players)for(const key of ['starterGold','earnedGold','recoveryTraining','discoveries','explorationProgress'])delete player[key];
  return copy;
}

test('seeded states keep legacy combat behavior until the intentional difficulty density cap', { skip: !process.env.SIMULATION_BASELINE }, async () => {
  const original = await import(pathToFileURL(resolve(process.env.SIMULATION_BASELINE, 'game.js')).href);
  for (const load of ['typical', 'high']) for (const seed of [17, 2741]) {
    const before = createScenario(original, load, seed), after = createScenario(engine, load, seed);
    for (let frame = 0; frame < 180; frame++) {
      original.tick(before, 1 / 30); engine.tick(after, 1 / 30);
      if((before.stats?.maxEnemies||0)<112&&(after.stats?.maxEnemies||0)<112)assert.deepEqual(legacyComparable(after),legacyComparable(before), `${load} seed=${seed} tick=${frame}`);
    }
  }
});
