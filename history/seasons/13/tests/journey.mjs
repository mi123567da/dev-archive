// node work/w5/tests/journey.mjs [normal|beginner|both]  (Node.js 20+)
// 本地引擎模拟，能读战场状态，非人工通关。只操控影猎，花医由引擎控制。
// 不启动服务器或客户端，不读写存档。战斗按固定步长离线运行，选卡等真实时钟。
import assert from 'node:assert/strict';
import { setTimeout as sleep } from 'node:timers/promises';
import { activateAbility, catalog, choose, createGame, lockTarget, setInput, tick } from '../source/app/game.js';
import { buySeasonSet, campAction, reforgeAllEquipment } from '../source/app/campaign.js';
import { CAMP, REGIONS, inCamp, playerArena } from '../source/app/public/world.js';

const seed = 20261213;
const hz = 30;
const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
const round = n => Math.round(n * 100) / 100;
const directions = [{ x: 0, y: 0 }];
for (let x = -1; x <= 1; x++) for (let y = -1; y <= 1; y++) {
  if (x || y) directions.push({ x, y });
}

// Only rank the cards actually dealt. Prefer piercing arrows and single-target damage.
const priority = ['branch:shadowOrb:echo', 'shadowOrb', 'hunt', 'star', 'lightning', 'wind',
  'frost', 'moon', 'dragon', 'spirit', 'dog', 'perk:haste', 'perk:power', 'perk:vitality'];
function rank(card) {
  const index = priority.findIndex(key => [card.id, card.skillId, card.pathId, card.petId].includes(key));
  const preferred = ['seeker', 'thunder', 'gale', 'winter', 'eclipse'].includes(card.branch);
  return (index < 0 ? priority.length : index) - (preferred ? .25 : 0);
}
async function pick(g, p) {
  const ready = Math.max(p.choicesReadyAt, Date.now() + 650);
  while (Date.now() < ready) await sleep(ready - Date.now());
  const card = [...p.choices].sort((a, b) => rank(a) - rank(b))[0];
  assert.ok(choose(g, p.id, card.id, Date.now()), `选卡失败 ${card.id}`);
}

// Spend only the run wallet. Save enough for the next change of season.
function shop(g, p, season) {
  assert.ok(inCamp(p) && !p.dead && !p.choices.length && !p.isBot);
  const { forgeCost, upgradeCosts, healPrice } = catalog.campRules;
  const setCost = catalog.slots.length * forgeCost;
  if (!Object.keys(p.runGear).length) assert.equal(buySeasonSet(g, p.id, season), null);
  if (p.runGear.weapon.season !== season && p.gold >= setCost) {
    assert.equal(reforgeAllEquipment(g, p.id, season), null);
  }
  if (p.hp < .65 * p.maxHp && p.gold >= healPrice) {
    assert.equal(campAction(g, p.id, { action: 'heal' }), null);
  }
  const reserve = g.bossKills + 1 < g.rules.bossCount ? setCost : 0;
  for (const slot of ['weapon', 'head', 'chest', 'charm', 'legs', 'boots']) {
    const cost = upgradeCosts[p.runGear[slot].level - 1];
    if (cost != null && p.gold >= cost + reserve) {
      assert.equal(campAction(g, p.id, { action: 'upgrade', slot }), null);
    }
  }
}

function lineDistance(p, h) {
  if (!Number.isFinite(h.x2)) return dist(p, h);
  const dx = h.x2 - h.x, dy = h.y2 - h.y;
  const t = Math.max(0, Math.min(1, ((p.x - h.x) * dx + (p.y - h.y) * dy) / (dx * dx + dy * dy || 1)));
  return Math.hypot(p.x - h.x - t * dx, p.y - h.y - t * dy);
}

// Compare ordinary keyboard directions a short distance ahead. No simulated state is written back.
function steer(g, p, goal, range) {
  const arena = playerArena(g.time);
  const near = g.enemies.filter(e => e.hp > 0 && dist(p, e) < 260);
  const danger = g.hazards.filter(h => !h.ownerId && h.kind !== 'bossWave' && h.ttl < .95)
    .concat(g.zones.filter(z => z.kind === 'laserBeam' || z.kind === 'poisonPool'));
  const shots = g.projectiles.filter(b => b.enemy && dist(b, p) < 180)
    .map(b => ({ x: b.x + b.vx * .25, y: b.y + b.vy * .25, radius: b.radius }));
  let best, min = Infinity;
  for (const dir of directions) {
    const step = p.speed * .25 / (Math.hypot(dir.x, dir.y) || 1);
    const q = { x: p.x + dir.x * step, y: p.y + dir.y * step };
    if (q.x < arena.left + 22 || q.x > arena.right - 22 || q.y < arena.top + 22 || q.y > arena.bottom - 22) continue;
    let cost = Math.abs(dist(q, goal) - range);
    if (goal !== CAMP && dist(goal, CAMP) > 0 && dist(p, goal) < 470) {
      cost += 3 * Math.max(0, CAMP.radius + 45 - dist(q, CAMP));
    }
    for (const e of near) cost += 1.6 * Math.max(0, e.radius + (e.fuse != null ? 130 : 54) - dist(q, e));
    for (const h of danger) cost += 2.5 * Math.max(0, (h.radius || 12) + 38 - lineDistance(q, h));
    for (const b of shots) cost += 2 * Math.max(0, b.radius + 32 - dist(q, b));
    if (cost < min) { min = cost; best = dir; }
  }
  return best || directions[0];
}

function playInput(g, state) {
  const [p, ally] = g.players;
  if (p.dead) return;
  const season = REGIONS[g.bossKills % REGIONS.length].id;
  const site = catalog.explorationSites.find(s => s.season === season);
  const boss = g.enemies.find(e => e.scheduledBoss && e.hp > 0);
  const side = g.enemies.find(e => (e.fieldBoss || e.monumentSiteId) && e.hp > 0);
  const target = ally.dead ? ally : boss || side;
  const shopping = state.prepared !== g.bossKills;
  if (inCamp(p)) {
    if (shopping) {
      shop(g, p, season);
      state.prepared = g.bossKills;
      state.camp.push({ at: round(g.time), season: p.runGear.weapon.season, gold: p.gold });
    }
    const exit = target || site;
    setInput(g, p.id, { x: Math.sign(exit.x - p.x), y: Math.sign(exit.y - p.y) });
    return;
  }
  // Return between main encounters. Explore a seasonal tablet once, then clear nearby packs.
  let goal = shopping && !ally.dead ? CAMP : target;
  let range = goal === CAMP ? 0 : 185;
  if (!goal) {
    if (!p.discoveries.includes(site.id) && !g.monumentCooldowns[site.id]) {
      goal = site;
      range = 0;
    } else {
      goal = g.enemies.reduce((best, e) => !best || dist(p, e) < dist(p, best) ? e : best, null) || site;
      range = 150;
    }
  }
  const input = steer(g, p, goal, range);
  const lock = target && dist(p, target) <= 680 ? target.id : null;
  if (lock !== p.targetId) lockTarget(g, p.id, lock);
  setInput(g, p.id, input);
  if (p.abilityCooldowns.utility <= 0 && p.shield < 12 && g.enemies.some(e => dist(p, e) < 450)) {
    activateAbility(g, p.id, 'utility');
  }
  if (p.abilityCooldowns.secondary <= 0 && (lock || g.enemies.some(e => dist(p, e) < 480))) {
    activateAbility(g, p.id, 'secondary');
  }
}

// bossLog.at is the planned wave time. Observe the actual spawn and death ticks instead.
// Only a defeated flag counts. A disappearing enemy or an optional encounter earns no credit.
function observeBosses(g, observed) {
  for (const b of g.bossLog) {
    if (!observed.has(b.id)) {
      observed.set(b.id, { wave: b.wave, id: b.id, name: b.name, spawned: round(g.time), firstDamage: null, killed: null });
    }
    const record = observed.get(b.id);
    if (record.killed !== null) continue;
    if (record.firstDamage === null) {
      const enemy = g.enemies.find(e => e.id === b.id);
      if (b.defeated || (enemy && enemy.hp < enemy.maxHp)) record.firstDamage = round(g.time);
    }
    if (b.defeated) {
      record.killed = round(g.time);
      record.playerHp = round(g.players[0].hp);
    }
  }
}

async function journey(difficulty) {
  const g = createGame({ seed, preset: 'standard', difficulty, players: [
    { id: 'player', name: '影猎', character: 'shade' },
    { id: 'bot-companion', name: '花医', character: 'bloom', isBot: true },
  ] });
  for (const a of g.players) {
    assert.ok(a.level === 1 && a.metaLevel === 1 && !a.stars && !a.recoveryTraining);
    assert.ok(!a.equipment.length && !Object.keys(a.runGear).length && a.gold === catalog.campRules.startingGold);
  }
  const [p] = g.players;
  const state = { prepared: -1, camp: [] };
  const observed = new Map();
  const downs = [];
  let frames = 0, rest = 0, choices = 0, low = 1, lowAt = 0;
  while (g.status === 'playing') {
    if (p.choices.length) { await pick(g, p); choices++; continue; }
    if (frames % 6 === 0) playInput(g, state); // five input decisions per simulated second
    const before = g.time;
    const alive = g.players.map(a => !a.dead);
    tick(g, 1 / hz);
    frames++;
    if (g.time === before) rest++;
    // A navigation bug must never be reported as an in-game timeout or a win.
    assert.ok(rest < 120 * hz, `营地累计暂停超过 120 秒，模拟未完成，战斗时间 ${round(g.time)}`);
    for (const [i, a] of g.players.entries()) {
      if (alive[i] && a.dead) downs.push({ at: round(g.time), who: a.character, enemies: g.enemies.length });
    }
    if (p.hp / p.maxHp < low) { low = p.hp / p.maxHp; lowAt = round(g.time); }
    observeBosses(g, observed);
  }
  const bosses = [...observed.values()];
  const confirmed = bosses.filter(b => b.killed !== null);
  assert.equal(confirmed.length, g.bossLog.filter(b => b.defeated).length);
  assert.equal(confirmed.length, g.bossKills);
  assert.equal(g.status === 'victory', confirmed.length === g.rules.bossCount);
  assert.ok(['defeat', 'victory'].includes(g.status));
  assert.ok(Math.abs((frames - rest) / hz - g.time) <= 1 / hz + 1e-7);
  const result = g.status === 'victory' ? 'victory' : g.time >= g.rules.duration ? 'timeout' : 'death';
  if (result === 'death') assert.ok(p.dead);
  return {
    scope: '本地引擎读战场状态，非人工通关', preset: g.preset, difficulty, seed, hz,
    result, status: g.status, seconds: round(g.time), limit: g.rules.duration, frames, campSeconds: round(rest / hz),
    kills: g.kills, bossKills: g.bossKills, required: g.rules.bossCount, bosses,
    remaining: g.enemies.filter(e => e.scheduledBoss).map(e => ({ id: e.id, hp: round(e.hp), maxHp: e.maxHp })),
    lowHpPercent: round(low * 100), lowHpAt: lowAt, downs, choices, camp: state.camp,
    team: g.players.map(a => ({
      character: a.character, bot: a.isBot, level: a.level, hp: round(a.hp), maxHp: round(a.maxHp),
      path: a.characterPath, skills: a.skills.map(s => [s.id, s.level, s.branch]),
    })),
  };
}

const mode = process.argv[2] || 'normal';
assert.ok(['normal', 'beginner', 'both'].includes(mode), '用法 node journey.mjs [normal|beginner|both]');
for (const difficulty of mode === 'both' ? ['normal', 'beginner'] : [mode]) {
  console.log(JSON.stringify(await journey(difficulty)));
}
