// DOM HUD widgets that update in place. Rebuilding innerHTML on every change would
// restart every CSS transition, so the delayed-damage bar and cooldown sweep need this.
const clamp = (value, min = 0, max = 1) => Math.max(min, Math.min(max, Number.isFinite(value) ? value : 0));
const make = (doc, tag, className) => { const node = doc.createElement(tag); if (className) node.className = className; return node; };
const setText = (node, text) => { if (node.textContent !== text) node.textContent = text; };

export const HP_HURT = .6, HP_CRITICAL = .3;

// High-contrast 28x28 vector SVG icons for all 12 hero abilities + universal dash.
const ABILITY_SVGS = {
  'shade:primary': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M18.5 5.5a8.5 8.5 0 1 0 4 15.2A7 7 0 0 1 18.5 5.5Z" fill="currentColor" fill-opacity=".2"/><path d="M5 19c3-2 5.5-2 8.5 0M4 14.5h4.5M6 10h3.5"/></svg>`,
  'shade:secondary': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 20 21 8m0 0-5 .3m5-.3-1.2 4.8"/><path d="M4 14h18m0 0-3.5-3m3.5 3-3.5 3"/><path d="M5 8l15 12m0 0-4.6-.5m4.6.5-.8-4.5"/></svg>`,
  'shade:utility': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 22a10 10 0 0 1 14-14" stroke-dasharray="2.5 2"/><path d="M14 6.5c4.5 0 8 2.4 8 6.5 0 4.8-3.4 8.4-8 9.8-4.6-1.4-8-5-8-9.8 0-4.1 3.5-6.5 8-6.5Z" fill="currentColor" fill-opacity=".15"/><path d="M14 10v8m-3-5 3-3 3 3"/></svg>`,

  'bloom:primary': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="14" cy="14" r="10.2" stroke-opacity=".45" stroke-dasharray="3 2.5"/><path d="M14 7.2c1.8 2.1 1.8 4.6 0 6.8-1.8-2.2-1.8-4.7 0-6.8Zm0 6.8c2.6-1.2 5-.3 6.2 1.8-2.4 1.1-4.8.4-6.2-1.8Zm0 0c1.4 2.5.4 5-1.8 6.3-1.1-2.4-.4-4.8 1.8-6.3Zm0 0c-2.2 1.5-4.7 1.2-6.2-.8 2.2-1.5 4.6-1.1 6.2.8Zm0 0c-2.6-1.2-3.4-3.7-2-6 2.1 1.3 2.8 3.6 2 6Z" fill="currentColor" fill-opacity=".22"/><circle cx="14" cy="14" r="1.8" fill="currentColor"/></svg>`,
  'bloom:secondary': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M14 8c3.6 0 6 3 6 6.4A6 6 0 0 1 8 14.4C8 11 10.4 8 14 8Z" fill="currentColor" fill-opacity=".22"/><path d="M14 4v3m7.2.8-2.1 2.1M23.5 14h-3M6.8 7.8l2.1 2.1M4.5 14h3m4.5 1c.7-1.4 2-2.2 3.5-2.4"/></svg>`,
  'bloom:utility': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M14 4.8c4.2 1.4 7.5 2.4 7.5 7.4 0 5.5-3.2 9.2-7.5 11-4.3-1.8-7.5-5.5-7.5-11 0-5 3.3-6 7.5-7.4Z" fill="currentColor" fill-opacity=".18"/><path d="M14 9.5c1.5 1.8 1.5 3.7 0 5.2-1.5-1.5-1.5-3.4 0-5.2Zm0 5.2c2-.8 3.5.3 4 2-1.8.8-3.3.1-4-2Zm0 0c-.7 2.1-2.2 2.8-4 2 .5-1.7 2-2.8 4-2Z"/></svg>`,

  'gale:primary': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 10.5c2.2-3 6.2-4.2 10-3 3.4 1.1 5.4 4.2 4.6 7.3-.7 2.7-3.4 4.4-6.3 3.8-2.2-.4-3.5-2.3-3-4.2.4-1.5 2-2.3 3.4-1.8"/><path d="M22 17.5c-2.2 3-6.2 4.2-10 3-3.4-1.1-5.4-4.2-4.6-7.3"/></svg>`,
  'gale:secondary': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M14 5.5 16 11l5.5 2-5.5 2-2 5.5-2-5.5L6.5 13 12 11l2-5.5Z" fill="currentColor" fill-opacity=".22"/><path d="M6 21.5c2.5-1.8 5.2-2.2 8-1.2 2.8-1 5.5-.6 8 1.2M8 7.5 6 5.5m14 2 2-2"/></svg>`,
  'gale:utility': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><ellipse cx="14" cy="15" rx="9" ry="4.5" stroke-opacity=".55" transform="rotate(-18 14 15)"/><path d="M14 6.5c2.5 2.4 3.5 5 3.5 7.4a3.5 3.5 0 1 1-7 0c0-2.4 1-5 3.5-7.4Z" fill="currentColor" fill-opacity=".24"/><circle cx="12.7" cy="13.8" r=".9" fill="currentColor"/><circle cx="15.3" cy="13.8" r=".9" fill="currentColor"/><path d="M14 20.5v3"/></svg>`,

  'blade:primary': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7.5 6.5a9.5 9.5 0 1 1-1.8 12.6"/><path d="M14.5 13.5 22 6l-1.8 5.5-5.7 2Z" fill="currentColor" fill-opacity=".24"/><path d="m11 17 3.5-3.5m-5 2 3 3"/></svg>`,
  'blade:secondary': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 21 22.5 5.5m0 0-6.5 1.3m6.5-1.3-1.4 6.4"/><path d="M4.5 15.5 11 9.5M8.5 22l6-5.5"/><path d="M18 19.5c1.8-.4 3.4-1.6 4.2-3.4-1.9.3-3.5 1.5-4.2 3.4Z" fill="currentColor" fill-opacity=".25"/></svg>`,
  'blade:utility': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M14 5.2 21 8v5.5c0 4.8-3 8.2-7 9.8-4-1.6-7-5-7-9.8V8l7-2.8Z" fill="currentColor" fill-opacity=".18"/><path d="M9.5 18.5 18.5 9.5m0 0-3.2.4m3.2-.4-.4 3.2"/></svg>`,

  'dash': `<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m13 7.5 6.5 6.5L13 20.5"/><path d="m7 9.5 4.5 4.5L7 18.5" stroke-opacity=".72"/><path d="M4 14h7.5" stroke-opacity=".55"/></svg>`,
};

export function abilityIconSvg(character, slot) {
  if (slot === 'dash') return ABILITY_SVGS.dash;
  return ABILITY_SVGS[`${character}:${slot}`] || '';
}

// Format the label only. Bars and health thresholds use the snapshot values.
export function healthLabel({hp, maxHp}, separator = ' / ') {
  const cap = Math.round(maxHp);
  return `${clamp(Math.round(hp), 0, cap)}${separator}${cap}`;
}

export function hpState(player) {
  if (!player || player.dead) return 'downed';
  const ratio = clamp(player.hp / Math.max(1, player.maxHp));
  return ratio < HP_CRITICAL ? 'critical' : ratio < HP_HURT ? 'hurt' : 'healthy';
}

// One card per player: name, optional AI badge, level, health bar with a lagging "ghost" bar behind it.
export function createPlayerHud(root) {
  const doc = root.ownerDocument, cards = new Map();
  return function update(players, selfId) {
    const live = new Set();
    for (const player of players) {
      live.add(player.id);
      let card = cards.get(player.id);
      if (!card) {
        const node = make(doc, 'div', 'player-card');
        const title = make(doc, 'div', 'player-title');
        const nameWrap = make(doc, 'div', 'player-name-wrap');
        const botBadge = make(doc, 'em', 'player-bot-badge hidden');
        botBadge.textContent = 'AI';
        const track = make(doc, 'div', 'hp-track');
        card = {
          node,
          name: make(doc, 'strong'),
          botBadge,
          level: make(doc, 'span'),
          ghost: make(doc, 'b', 'hp-ghost'),
          fill: make(doc, 'i'),
          label: make(doc, 'div', 'hp-label'),
          state: '',
        };
        nameWrap.append(card.name, card.botBadge);
        title.append(nameWrap, card.level);
        track.append(card.ghost, card.fill);
        node.append(title, track, card.label);
        cards.set(player.id, card);
        root.append(node);
      }
      const state = hpState(player);
      const className = `player-card${player.id === selfId ? ' self' : ''}${player.isBot ? ' is-bot' : ''}${state === 'healthy' ? '' : ` ${state}`}`;
      if (card.node.className !== className) card.node.className = className;
      card.botBadge.classList.toggle('hidden', !player.isBot);
      const width = `${clamp(player.dead ? (player.reviveProgress||0)/Math.max(1,player.reviveRequired||200) : player.hp / Math.max(1, player.maxHp)) * 100}%`;
      if (card.fill.style.width !== width) { card.fill.style.width = width; card.ghost.style.width = width; }
      const displayName = player.isBot ? player.name.replace(/^同行伙伴·/, '') : `${player.name}${player.id === selfId ? ' · 你' : ''}`;
      setText(card.name, displayName);
      setText(card.level, player.dead ? '等待救援' : `Lv.${player.level}`);
      setText(card.label, player.dead ? '救援 '+Math.floor(player.reviveProgress||0)+' / '+(player.reviveRequired||200) : `${healthLabel(player)}${player.shield > 0 ? ` · 护盾 ${Math.ceil(player.shield)}` : ''}`);
    }
    for (const [id, card] of cards) if (!live.has(id)) { card.node.remove(); cards.delete(id); }
  };
}

// Ability tiles with a clockwise cooldown sweep. The sweep fraction uses the longest
// cooldown seen for that slot, so cast-speed gear never needs to be known here.
export function createAbilityBar(root) {
  const doc = root.ownerDocument, tiles = new Map();
  return function update(items) {
    const live = new Set();
    for (const item of items) {
      live.add(item.key);
      let tile = tiles.get(item.key);
      if (!tile) {
        const node = make(doc, 'button', `active-ability${item.dash ? ' dash-action' : ''}`);
        tile = { node, icon: make(doc, 'span'), name: make(doc, 'b'), badge: make(doc, 'small'), max: 0, cooling: false, sweep: '', iconKey: '' };
        if (item.dash) node.dataset.dash = ''; else node.dataset.ability = item.key;
        node.append(tile.icon, tile.name, tile.badge);
        node.addEventListener('animationend', () => node.classList.remove('just-ready'));
        tiles.set(item.key, tile);
        root.append(node);
      }
      const cooling = item.cd > .05;
      if (cooling) tile.max = Math.max(tile.max, item.cd); else tile.max = 0;
      if (cooling !== tile.cooling) {
        tile.node.classList.toggle('cooling', cooling);
        // Flash only on the cooling -> ready edge, never on first paint.
        if (!cooling) tile.node.classList.add('just-ready');
        tile.cooling = cooling;
      }
      const sweep = cooling ? clamp(item.cd / tile.max).toFixed(3) : '0';
      if (sweep !== tile.sweep) { tile.node.style.setProperty('--cd', sweep); tile.sweep = sweep; }
      const disabled = !!item.blocked || !!item.prerequisite || cooling;
      tile.node.classList.toggle('needs-pet', !!item.prerequisite);
      if (tile.node.disabled !== disabled) tile.node.disabled = disabled;
      const svg = item.svg || abilityIconSvg(item.character, item.dash ? 'dash' : item.key);
      const nextIconKey = svg ? `svg:${item.character || ''}:${item.key}` : `txt:${item.icon || ''}`;
      if (tile.iconKey !== nextIconKey) {
        tile.iconKey = nextIconKey;
        if (svg) tile.icon.innerHTML = svg;
        else setText(tile.icon, item.icon);
      }
      setText(tile.name, item.name);
      setText(tile.badge, item.prerequisite ? '先召唤' : cooling ? (item.cd < 10 ? item.cd.toFixed(1) : String(Math.ceil(item.cd))) : item.label);
      const aria = `${item.name}${item.prerequisite ? `，${item.prerequisite}` : cooling ? `，冷却 ${Math.ceil(item.cd)} 秒` : ''}`;
      if (tile.node.getAttribute('aria-label') !== aria) tile.node.setAttribute('aria-label', aria);
      if (item.title && tile.node.title !== item.title) tile.node.title = item.title;
    }
    for (const [key, tile] of tiles) if (!live.has(key)) { tile.node.remove(); tiles.delete(key); }
  };
}

// Seconds until the next scheduled boss, or null once all bosses have appeared.
export function secondsToNextBoss(time, spawned, interval = 75, total = 8, first = interval) {
  if (!(spawned < total)) return null;
  return Math.max(0, first + spawned * interval - time);
}

// Only IDs in bossLog count towards victory. All living bosses share the spawn cap.
export function bossProgress(state, player, regions) {
  const { rules, bossSpawnCount: spawned, bossKills: kills, bossLog: log } = state;
  const total = rules.bossCount, first = rules.miniAt ?? rules.bossInterval;
  const wait = secondsToNextBoss(state.time, spawned, rules.bossInterval, total, first);
  const cap = state.difficulty === 'nightmare' ? rules.nightmareBossCap ?? rules.bossCap : rules.bossCap;
  const alive = state.enemies.filter(e => e.hp > 0 && (e.kind === 'mini' || e.kind === 'boss'));
  const distance = e => (e.x - player.x) ** 2 + (e.y - player.y) ** 2;
  if (player) alive.sort((a, b) => distance(a) - distance(b));
  const scheduled = alive.find(e => log.some(entry => entry.id === e.id && !entry.defeated));
  // Standard runs can temporarily set aside a field boss or monument guardian.
  const canYield = state.preset === 'standard' && alive.length === cap &&
    alive.some(e => !e.isShowcaseBoss && !log.some(entry => entry.id === e.id));
  const blocked = wait === 0 && alive.length >= cap && !canYield;
  const target = scheduled || (blocked ? alive[0] : null);
  const next = wait === null ? null : regions[spawned % regions.length];
  const region = target ? regions.find(r => r.id === target.season) : next;
  return { total, first, spawned, kills, wait, cap, alive, scheduled, next, region,
    blocked, remaining: Math.max(0, Math.ceil(rules.duration - state.time)) };
}

// Affinity comes from the snapshot. Keep the third decimal on upgraded gear.
export const multiplier = value => Number.isFinite(value) ? value.toFixed(3).replace(/0$/, '') : '—';
export const mitigation = value => Number.isFinite(value) ? `${Number((100 * value).toFixed(1))}%` : '—';

// Only the interval following a visible sample spends the five-second budget.
// Identity changes replace the previous message, even under a modal.
export function createVisibleTimer() {
  let key = '', last = 0, remaining = 0, visible = false;
  return (id, now, allowed) => {
    if (key !== id) {
      key = id;
      remaining = id ? 5 : 0;
    } else if (visible) {
      remaining = Math.max(0, remaining - Math.max(0, now - last));
    }
    last = now;
    visible = Boolean(allowed && remaining > 1e-7);
    return visible;
  };
}

export function createSeasonHint() {
  const timer = createVisibleTimer();
  let season = '', entered = 0, ready = false;
  return function update(state, player, region, quiet) {
    const affinity = player?.affinities?.[region.id];
    const mismatch = state.preset === 'standard' && state.persistProgress === true && !player?.inCamp &&
      !player?.dead && Number.isFinite(affinity?.bossAttack) && affinity.bossAttack < 1 &&
      Object.values(player.runGear || {}).some(item => item?.season && item.season !== region.id);
    if (season !== region.id) {
      season = region.id;
      entered = state.time;
      ready = false;
    }
    if (!mismatch && !ready) entered = state.time;
    const allowed = mismatch && quiet && !state.paused && !player.choices?.length && state.status === 'playing';
    if (allowed && state.time - entered >= 1.5) ready = true;
    return timer(season, state.time, ready && allowed);
  };
}
