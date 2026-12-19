import test from 'node:test';
import assert from 'node:assert/strict';
import { performance } from 'node:perf_hooks';
import { catalog, createGame as createWorld, tick, setInput, choose, snapshot, activateAbility } from '../game.js';
import { CAMP } from '../public/world.js';
function createGame(options){const g=createWorld(options);g.players.forEach((p,i)=>{p.x=1155+i*90;p.y=800;});for(const site of catalog.explorationSites)g.monumentCooldowns[site.id]=9999;return g;}

const party = count => Array.from({ length: count }, (_, i) => ({ id: `hero${i}`, name: i ? '春芽' : '夜行', character: i ? 'bloom' : 'shade', metaLevel: 1 }));
const create = (count = 1, extra = {}) => createGame({ players: party(count), seed: 4096, ...extra });
function settleChoices(g) {
  for (let i = 0; i < 200 && g.players.some(p => p.choices.length); i++) {
    for (const p of g.players) {
      if (!p.choices.length) continue;
      const priority = c => {
        if (c.id.startsWith('branch:')) return 100 + (c.id.includes('guardian') ? 5 : 0);
        if (c.id.startsWith('level:')) return 80;
        if (c.id === 'learn:frost' || c.id === 'learn:orbit') return 90;
        if (c.id.startsWith('learn:')) return 60;
        return c.id === 'perk:power' ? 50 : 20;
      };
      const best = [...p.choices].sort((a, b) => priority(b) - priority(a))[0];
      assert.equal(choose(g, p.id, best.id), true);
    }
  }
  assert.equal(g.players.some(p => p.choices.length), false, 'pending level-ups must eventually drain');
}
function grantXp(g, value) {
  g.pickups.push({ id: 'test-xp', x: g.players[0].x, y: g.players[0].y, kind: 'xp', value, age: 0 });
  tick(g, .01);
}
function runBot(difficulty, count = 2, stage = 0, seed = 203, wind = false) {
  const g = create(count, { difficulty, stage, seed, ...(wind?{players:party(count).map((p,i)=>({...p,character:i?'bloom':'gale'}))}:{}) });
  // Keep the survival simulation in the field; these bots are not testing camp recovery.
  for(const [i,p] of g.players.entries()){p.x=CAMP.x+800;p.y=CAMP.y+150+i*70;}
  let miniAt = null, finalAt = null, miniDefeatedAt = null;const levelsAtMinutes={};
  const wallStart = performance.now();
  // A reproducible perimeter circuit that reacts to visible warning circles.
  // No health/damage/spawn overrides or knowledge of hidden future attacks.
  // Upgrade choices are instant in simulated time, just as a paused room behaves.
  for (let step = 0; step < 30000 && g.status === 'playing'; step++) {
    settleChoices(g);
    if(wind)for(const p of g.players)for(const slot of ['utility','secondary','primary'])activateAbility(g,p.id,slot);
    for (let i = 0; i < g.players.length; i++) {
      const p = g.players[i];
      let targetX = 1200 + Math.cos(g.elapsed * .205) * 580 + i * 45;
      let targetY = 800 + Math.sin(g.elapsed * .205) * 370 + i * 35;
      const downed = g.players.find(other => other.id !== p.id && other.dead);
      if (downed) { targetX = downed.x; targetY = downed.y; }
      const dx = targetX - p.x, dy = targetY - p.y, distance = Math.hypot(dx, dy);
      const warnings = g.effects.filter(e => e.kind === 'telegraph' && e.enemy && e.x2 === undefined);
      if (warnings.some(e => Math.hypot(p.x - e.x, p.y - e.y) < e.radius + 45)) {
        // Compare legal movement directions using only the circles sent to the client.
        // Move promptly out of overlapping warnings, then resume the circuit/revive.
        let best = null;
        for (let direction = 0; direction < 24; direction++) {
          const angle = direction * Math.PI * 2 / 24;
          const x = Math.cos(angle), y = Math.sin(angle);
          const future = { x: Math.max(22, Math.min(2378, p.x + x * p.speed * .65)), y: Math.max(22, Math.min(1578, p.y + y * p.speed * .65)) };
          const clearance = Math.min(...warnings.map(e => Math.hypot(future.x - e.x, future.y - e.y) - e.radius - 16));
          const score = Math.min(60, clearance) + (x * dx + y * dy) / Math.max(1, distance) * 5;
          if (!best || score > best.score) best = { x, y, score };
        }
        setInput(g, p.id, { x: best.x, y: best.y, dash: p.dashCd <= 0 && step % 2 === 0 });
        continue;
      }
      const danger = g.enemies.some(e => e.hp > 0 && (e.x - p.x) ** 2 + (e.y - p.y) ** 2 < (e.radius + 48) ** 2);
      setInput(g, p.id, { x: dx / Math.max(50, distance), y: dy / Math.max(50, distance), dash: danger && step % 2 === 0 });
    }
    tick(g, .05);
    for(const minute of [1,3,6,12])if(g.time>=minute*60&&!levelsAtMinutes[minute])levelsAtMinutes[minute]=g.players.map(p=>p.level);
    if (g.miniSpawned && miniAt === null) miniAt = g.time;
    if (g.finalSpawned && finalAt === null) finalAt = g.time;
    if (g.miniKilled && miniDefeatedAt === null) miniDefeatedAt = g.elapsed;
  }
  return { g, report: { difficulty, players: count, stage, status: g.status, levelsAtMinutes, activeSeconds: Math.round(g.elapsed * 10) / 10, miniAt: miniAt && Math.round(miniAt * 10) / 10, finalAt: finalAt && Math.round(finalAt * 10) / 10, miniDefeatedAt: miniDefeatedAt && Math.round(miniDefeatedAt * 10) / 10, levels: g.players.map(p => p.level), hp: g.players.map(p => Math.round(p.hp)), kills: g.kills, coins: g.coins, reward: g.reward, maxEnemies: g.stats.maxEnemies, computationMs: Math.round(performance.now() - wallStart) } };
}

test('single world schedules bosses every 75 seconds and queues later waves behind the cap',()=>{
 const g=create(2);g.spawnBudget=-9999;g.fieldBossCount=100;g.time=74.8;tick(g,.1);assert.equal(g.bossSpawnCount,0);tick(g,.1);assert.equal(g.bossSpawnCount,1);
 g.time=599.9;tick(g,.1);assert.equal(g.bossSpawnCount,2);assert.equal(g.enemies.filter(e=>e.scheduledBoss).length,2);assert.equal(g.status,'playing');assert.equal(catalog.stages.length,1);
});

test('shared XP makes individual three-way choices; paused time cannot advance; forged choices fail', () => {
  const g = create(2);
  grantXp(g, g.players[0].nextXp);
  assert.ok(g.players.every(p => p.level === 2 && p.choices.length === 3));
  const stopped = g.time, prior = JSON.stringify(g.players[0].skills);
  assert.equal(choose(g, 'hero0', 'learn:admin'), false);
  assert.equal(choose(g, 'intruder', g.players[0].choices[0].id), false);
  assert.equal(JSON.stringify(g.players[0].skills), prior);
  tick(g, .1); assert.equal(g.time, stopped);
  choose(g, 'hero0', g.players[0].choices[0].id);
  tick(g, .1); assert.equal(g.time, stopped, 'waiting teammate still pauses the room');
  choose(g, 'hero1', g.players[1].choices[0].id);
  tick(g, .1); assert.ok(g.time > stopped);
});

test('branch selection is explicit at level 3, skill cap is 5, and overflow XP is preserved', () => {
  const g = create();
  g.players[0].skills = catalog.skills.filter(s=>!s.character).map(s => ({ id: s.id, level: 2, branch: null, cooldown: 0 }));
  grantXp(g, g.players[0].nextXp);
  assert.ok(g.players[0].choices.filter(c=>c.kind!=='pet').every(c => c.id.startsWith('branch:')));
  const offered = g.players[0].choices.find(c=>c.kind==='branch'), skillId = offered.skillId;
  choose(g, 'hero0', offered.id);
  assert.equal(g.players[0].skills.find(s => s.id === skillId).level, 3);
  assert.equal(g.players[0].skills.find(s => s.id === skillId).branch, offered.branch);
  grantXp(g, 100000); settleChoices(g);
  assert.equal(g.players[0].skills.length, 6);
  assert.ok(g.players[0].skills.every(s => s.level === 5 && s.branch));
  assert.ok(g.players[0].xp < g.players[0].nextXp);
});

test('six skills and both branches deal real damage with distinct mechanics', () => {
  for (const definition of catalog.skills) for (const branch of definition.branches) {
    const g = create();
    const p = g.players[0];
    p.skills = [{ id: definition.id, level: 5, branch: branch.id, cooldown: 0 }];
    g.spawnBudget = -10000;
    g.enemies.push(...[0, 1, 2].map(i => ({ id: `fixture${i}`, x: p.x + 90 + i * 35, y: p.y + i * 12, hp: 100000, maxHp: 100000, radius: 23, kind: 'tank', season: 'spring', speed: 0, damage: 0, xp: 0, attackCd: 100, phase: 0, slow: 0, frozen: 0, vulnerable: 0, angle: 0, orbitHits: {} })));
    for (let step = 0; step < 80; step++) tick(g, .05);
    assert.ok(g.stats.damage > 0, `${definition.id}/${branch.id} must hit enemies`);
    if (definition.id === 'lightning') assert.ok(g.enemies.filter(e => e.hp < e.maxHp).length >= 2);
  }
});

test('frost branches apply control and damage during their lifetime, then expire', () => {
  const outcomes = {};
  for (const branch of ['glacier', 'winter']) {
    const g = create(), p = g.players[0];
    p.skills = [{ id: 'frost', level: 5, branch, cooldown: 0 }];
    g.spawnBudget = -10000;
    const enemy = { id: 'frost-target', x: p.x + 90, y: p.y, hp: 100000, maxHp: 100000, radius: 23, kind: 'tank', season: 'spring', speed: 0, damage: 0, xp: 0, attackCd: 100, phase: 0, slow: 0, frozen: 0, vulnerable: 0, angle: 0, orbitHits: {} };
    g.enemies.push(enemy);
    tick(g, .05);
    assert.ok(enemy.slow > 0, `${branch} slows on its first pulse`);
    assert.equal(enemy.frozen > 0, branch === 'glacier');
    assert.equal(enemy.vulnerable > 0, branch === 'winter');
    p.skills = []; // Observe one cast through expiry without refreshing the zone.
    for (let step = 0; step < 60; step++) tick(g, .05);
    outcomes[branch] = { damage: g.stats.damage, radius: g.zones[0].radius };
    assert.ok(enemy.slow > 0, `${branch} refreshes slow while the field is active`);
    for (let step = 0; step < 20; step++) tick(g, .05);
    assert.equal(g.zones.length, branch === 'glacier' ? 1 : 0);
    assert.equal(enemy.slow > 0, branch === 'glacier', 'winter slow naturally ends between casts');
    for (let step = 0; step < 60; step++) tick(g, .05);
    assert.equal(g.zones.length, 0);
    assert.equal(enemy.slow, 0); assert.equal(enemy.frozen, 0); assert.equal(enemy.vulnerable, 0);
  }
  assert.ok(outcomes.glacier.radius > outcomes.winter.radius);
  assert.ok(outcomes.winter.damage > outcomes.glacier.damage * 1.9, 'winter damage includes its advertised vulnerability');
});

test('temporary notices expire in active time after the final scheduled boss appears', () => {
  const g = create();
  g.time = 599.9; g.elapsed = 599.9; g.bossSpawnCount=7;g.fieldBossCount=100;g.miniSpawned = true; g.spawnBudget = -10000;
  tick(g, .1);
  assert.ok(g.time >= 600); assert.match(g.notice, /第8\/8只Boss/);
  g.enemies = [];
  grantXp(g, g.players[0].nextXp);
  const pausedAt = g.elapsed;
  for (let step = 0; step < 150; step++) tick(g, .1);
  assert.equal(g.elapsed, pausedAt); assert.match(g.notice, /第8\/8只Boss/);
  settleChoices(g);
  for (let step = 0; step < 99; step++) tick(g, .1);
  assert.match(g.notice, /第8\/8只Boss/, 'announcement retains its full active duration');
  for (let step = 0; step < 3; step++) tick(g, .1);
  assert.ok(g.time >= 610); assert.equal(g.notice, '');
});

test('nearby standing does not revive; both down ends run once', () => {
  const g=create(2);g.spawnBudget=-10000;g.players.forEach(p=>p.skills=[]);const p=g.players[1];p.dead=true;p.hp=0;
  for(let i=0;i<50;i++)tick(g,.1);assert.equal(p.dead,true);assert.equal(p.reviveProgress,0);
  for (const player of g.players) { player.dead = true; player.hp = 0; }
  g.coins = 101; tick(g, .1);
  assert.equal(g.status, 'defeat');
  const reward = g.reward, time = g.time;
  tick(g, .1); assert.equal(g.reward, reward); assert.equal(g.time, time);
});

test('mini grants experience and healing without gold; all eight boss kills settle victory once', () => {
  const g = create(2, { stage: 0 });g.fieldBossCount=100;
  g.time = 360; tick(g, .01);
  for (const p of g.players) p.hp = 10;
  g.enemies.find(e => e.scheduledBoss && e.kind === 'mini').hp = 0;
  tick(g, .01);
  assert.equal(g.coins,0); assert.ok(g.players.every(p => p.hp > 45)); assert.equal(g.miniKilled, true);
  const bounty = g.coins;
  settleChoices(g); tick(g, .01); assert.equal(g.coins, bounty);
  g.time = 600;
  while(g.bossKills<8){tick(g,.01);for(const e of g.enemies.filter(e=>e.scheduledBoss&&e.hp>0))e.hp=0;tick(g,.01);settleChoices(g);}
  assert.equal(g.status, 'victory'); assert.ok(g.reward >= g.coins + 250);
  const reward = g.reward; tick(g, .1); assert.equal(g.reward, reward);
});

test('inputs cannot teleport, diagonal speed is normalized, dash is edge-triggered and bounded', () => {
  const g = create(); g.spawnBudget = -10000;g.players[0].hp=g.players[0].maxHp=1e9;
  const p = g.players[0], x = p.x, y = p.y;
  setInput(g, p.id, { x: 99999, y: 99999, dash: false }); tick(g, .1);
  assert.ok(Math.hypot(p.x - x, p.y - y) <= 23.001);
  setInput(g, p.id, { x: Infinity, y: NaN, dash: true }); tick(g, .1);
  assert.ok(Number.isFinite(p.x) && Number.isFinite(p.y)); assert.ok(p.invulnerable > 0);
  for (let i = 0; i < 60; i++) tick(g, .1);
  assert.equal(p.dashCd, 0, 'holding dash cannot automatically retrigger');
  setInput(g, p.id, { x: 1, y: 0, dash: false });
  setInput(g, p.id, { x: 1, y: 0, dash: true }); tick(g, .1);
  assert.ok(p.dashCd > 1.7 && p.dashCd <= 1.9);
});

test('production entity caps hold under a crowded late-stage battle and snapshots contain no control state', () => {
  const g = create(2, { stage: 0, difficulty: 'hard' });
  for (const p of g.players) { p.skills = []; p.hp = 1e8; p.maxHp = 1e8; }
  g.time = 1100;
  for (let i = 0; i < 2400; i++) tick(g, .05);
  assert.ok(g.stats.maxEnemies <= 240); assert.ok(g.enemies.length <= 240);
  assert.ok(g.projectiles.length <= 420); assert.ok(g.pickups.length <= 180); assert.ok(g.effects.length <= 160);
  const state = snapshot(g);
  assert.ok(JSON.stringify(state).length < 220000);
  assert.equal('input' in state.players[0], false);
  state.players[0].x = -999; assert.notEqual(g.players[0].x, -999);
});

test('unprepared bots cannot survive dense waves without buying elemental equipment',t=>{
 const {g,report}=runBot('normal');t.diagnostic(JSON.stringify(report));assert.equal(g.status,'defeat');assert.ok(g.time<720);
});

test('slower growth preserves shared XP but reduces interruptions for the same experience', () => {
  const g=create(2);g.spawnBudget=-10000;
  grantXp(g,10000);settleChoices(g);
  assert.ok(g.players.every(p=>p.level>=12&&p.level<=16), 'ten thousand XP yields a mid-run build, not a finished build');
  assert.equal(g.players[0].level,g.players[1].level);
  assert.equal(g.players[0].xp,g.players[1].xp);
});

function encounter(kind) {
  const stage=catalog.stages.find(s=>s.roster.includes(kind))?.id||0;const g=create(1,{stage});g.time=240;g.miniSpawned=true;
  g.players[0].skills=[];g.players[0].hp=g.players[0].maxHp=100000;
  let enemy;
  for(let step=0;step<2000&&!enemy;step++){tick(g,.05);enemy=g.enemies.find(e=>e.kind===kind);}
  assert.ok(enemy, `${kind} occurs naturally in the early encounter pool`);
  g.enemies=[enemy];g.projectiles=[];g.effects=[];g.spawnBudget=-10000;
  enemy.x=1000;enemy.y=800;enemy.attackCd=0;g.players[0].x=1300;g.players[0].y=800;
  return {g,enemy,p:g.players[0]};
}

test('charger warns along a locked route before rushing and respects freeze', () => {
  const {g,enemy,p}=encounter('charger');tick(g,.05);
  const warning=snapshot(g).effects.find(e=>e.kind==='telegraph'&&e.x2!==undefined);
  assert.ok(warning&&warning.enemy);assert.ok(enemy.charge.wait>.8);
  const x=enemy.x,y=enemy.y;enemy.frozen=.5;tick(g,.1);assert.equal(enemy.x,x);assert.equal(enemy.charge,null);
  assert.ok(!g.effects.some(e=>e.sourceId===enemy.id),'freeze clears the interrupted warning');
  enemy.frozen=0;enemy.attackCd=0;tick(g,.01);p.y+=300;
  for(let i=0;i<12;i++)tick(g,.1);
  assert.ok(enemy.x>x+60);assert.ok(Math.abs(enemy.y-y)<1,'charge does not track a dodging player');
});

test('bomber gives an escape window and explodes locally without farming XP', () => {
  const {g,enemy,p}=encounter('bomber');p.x=enemy.x+100;tick(g,.05);
  assert.ok(enemy.fuse>1);assert.ok(snapshot(g).effects.some(e=>e.kind==='telegraph'&&e.radius===100));
  p.regen=0;const hp=p.hp;p.x+=250;
  for(let i=0;i<15;i++)tick(g,.1);
  assert.equal(p.hp,hp);assert.ok(!g.enemies.includes(enemy));assert.equal(g.pickups.length,0);
  const near=encounter('bomber');near.p.x=near.enemy.x+100;near.p.regen=0;
  const before=near.p.hp;for(let i=0;i<15;i++)tick(near.g,.1);
  assert.ok(near.p.hp<before,'remaining in the warning takes real damage');
});

test('summoner has at most two living minions and minions cannot farm rewards', () => {
  const {g,enemy}=encounter('summoner');tick(g,.05);
  assert.equal(g.enemies.filter(e=>e.summonerId===enemy.id).length,2);
  enemy.attackCd=0;tick(g,.05);assert.equal(g.enemies.filter(e=>e.summonerId===enemy.id).length,2);
  g.enemies.filter(e=>e.summonerId===enemy.id).forEach(e=>e.hp=0);tick(g,.05);
  assert.equal(g.pickups.length,0);assert.equal(g.coins,0);
  enemy.attackCd=0;tick(g,.05);assert.equal(g.enemies.filter(e=>e.summonerId===enemy.id).length,2);
});

if(process.env.WIND_BALANCE==='1')test('wind traveler full-run observation',t=>{const {g,report}=runBot('normal',2,0,203,true);t.diagnostic(JSON.stringify(report));assert.ok(['victory','defeat','playing'].includes(g.status));});
