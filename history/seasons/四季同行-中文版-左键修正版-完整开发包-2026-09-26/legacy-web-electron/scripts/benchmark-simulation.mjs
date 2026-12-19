import { performance } from 'node:perf_hooks';
import { pathToFileURL, fileURLToPath } from 'node:url';
import { resolve } from 'node:path';

// Deterministic, in-memory load fixture. It never reads or writes player saves.
export function createScenario(engine, load = 'high', seed = 20260921) {
  const high = load === 'high';
  const g = engine.createGame({ seed, players: [{ id: 'one', character: 'gale' }, { id: 'two', character: 'bloom' }] });
  g.time = g.elapsed = 600;
  g.fieldBossCount = 10;
  g.bossSpawnCount = 3;
  for (const [i, p] of g.players.entries()) {
    p.x = 1500 + i * 90; p.y = 1200;
    p.invulnerable = 10000; p.nextXp = 1e12;
    p.petLevels = { dragon: high ? 5 : 1, dog: high ? 5 : 1, spirit: 1 };
    p.spiritCount = 1;
    p.skills = [{ id: i ? 'flower' : 'bat', level: 5, branch: i ? 'garden' : 'enduring', cooldown: .1 }];
  }
  for (let i = 0; i < (high ? 240 : 70); i++) {
    const e = engine.spawnEnemy(g, ['grunt', 'ranged', 'tank', 'fast'][i % 4]);
    // Production difficulty caps may intentionally reject additional spawns.
    if (!e) break;
    const angle = i * 2.399963229728653;
    const range = 130 + Math.sqrt(i / (high ? 240 : 70)) * 650;
    e.x = 1550 + Math.cos(angle) * range; e.y = 1200 + Math.sin(angle) * range;
    e.hp = e.maxHp = e.baseMaxHp = 1e8;
  }
  for (let i = 0; i < (high ? 420 : 80); i++) {
    const angle = i * 2.399963229728653;
    g.projectiles.push({ id: `bench-${i}`, x: 1550 + Math.cos(angle) * (100 + i % 600), y: 1200 + Math.sin(angle) * (100 + i % 600),
      vx: Math.cos(angle) * 180, vy: Math.sin(angle) * 180, angle, damage: 8, radius: 8, kind: 'wind', enemy: i % 3 === 0,
      ownerId: g.players[i % 2].id, ttl: 30, pierce: Infinity, hit: new Set(), homing: i % 5 === 0 });
  }
  return g;
}

function summarize(values) {
  const sorted = [...values].sort((a, b) => a - b);
  return { meanMs: values.reduce((a, b) => a + b, 0) / values.length,
    medianMs: sorted[Math.floor(sorted.length / 2)], p95Ms: sorted[Math.floor(sorted.length * .95)],
    p99Ms: sorted[Math.floor(sorted.length * .99)], worstMs: sorted.at(-1), samples: values.length };
}

function sample(engine, load, frames, measured) {
  const g = createScenario(engine, load), ticks = [], snapshots = [];
  let enemies = 0, projectiles = 0, pets = 0;
  for (let frame = 0; frame < frames; frame++) {
    // Keep the fixture alive without introducing a production testing mode.
    for (const p of g.players) { p.choices = []; p.hp = p.maxHp; }
    const start = performance.now();
    engine.tick(g, 1 / 30);
    const afterTick = performance.now();
    // Snapshot cost is measured independently; no WebSocket/JSON serialization here.
    if (frame % 3 !== 2) {
      engine.snapshot(g);
      if (measured) snapshots.push(performance.now() - afterTick);
    }
    if (measured) ticks.push(afterTick - start);
    enemies += g.enemies.length; projectiles += g.projectiles.length; pets += g.pets.length;
  }
  return { ticks, snapshots, meanEntities: { enemies: enemies / frames, projectiles: projectiles / frames, pets: pets / frames } };
}

export async function benchmark(roots, rounds = 5, frames = 180) {
  const engines = await Promise.all(roots.map(async root => ({ root, engine: await import(pathToFileURL(resolve(root, 'game.js')).href) })));
  const results = engines.map(({ root }) => ({ root, scenarios: {} }));
  for (const load of ['typical', 'high']) {
    for (const { engine } of engines) sample(engine, load, 120, false);
    const aggregate = engines.map(() => ({ ticks: [], snapshots: [], meanEntities: null }));
    for (let round = 0; round < rounds; round++) {
      const order = [...engines.keys()];
      if (round % 2) order.reverse();
      for (const index of order) {
        const result = sample(engines[index].engine, load, frames, true);
        aggregate[index].ticks.push(...result.ticks);
        aggregate[index].snapshots.push(...result.snapshots);
        aggregate[index].meanEntities = result.meanEntities;
      }
    }
    for (const [index, result] of aggregate.entries()) results[index].scenarios[load] = {
      tick: summarize(result.ticks), snapshot: summarize(result.snapshots), meanEntities: result.meanEntities };
  }
  return { node: process.version, at: new Date().toISOString(), rounds, framesPerRound: frames,
    note: 'CPU simulation only, not rendered FPS. Alternating order; seeded in-memory fixtures; wall clock includes GC and OS scheduling.', results };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const roots = process.argv.slice(2);
  console.log(JSON.stringify(await benchmark(roots.length ? roots : [resolve(fileURLToPath(new URL('..', import.meta.url)))]), null, 2));
}
