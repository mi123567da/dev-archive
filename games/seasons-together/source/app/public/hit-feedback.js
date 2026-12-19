// Presentation-only combat feedback: damage numbers, hit reactions, screen shake.
// Nothing here reads or writes simulation state; the server stays authoritative.
const TAU = Math.PI * 2;
const finite = (value, fallback = 0) => Number.isFinite(value) ? value : fallback;
const clamp = (value, min = 0, max = 1) => Math.max(min, Math.min(max, finite(value)));

// One table decides how loud every hit is, so light attacks never read like finishers.
// stop / duration / flash are milliseconds, knock / shake are pixels, squash is a scale delta.
export const HIT_TIERS = Object.freeze({
  light: Object.freeze({ duration: 140, stop: 0, knock: 3, flash: 70, squash: .05, shake: 0, sparks: 4 }),
  heavy: Object.freeze({ duration: 220, stop: 40, knock: 7, flash: 110, squash: .1, shake: 2, sparks: 12 }),
  skill: Object.freeze({ duration: 260, stop: 60, knock: 9, flash: 130, squash: .12, shake: 4, sparks: 18 }),
  finisher: Object.freeze({ duration: 320, stop: 120, knock: 0, flash: 160, squash: 0, shake: 8, sparks: 36 }),
});
const TIER_ORDER = ['light', 'heavy', 'skill', 'finisher'];

export function hitTier(effect) {
  if (effect?.kind === 'combo') return 'skill';
  if (effect?.critical) return 'heavy';
  return 'light';
}

// ---------------------------------------------------------------------------
// Damage numbers
// ---------------------------------------------------------------------------
const NUMBER_STYLES = {
  normal: { size: 13, weight: 600, color: '#fff3d0', ttl: .7, rise: 26 },
  crit: { size: 20, weight: 700, color: '#ffd166', ttl: .95, rise: 30 },
  hurt: { size: 15, weight: 700, color: '#ff8f76', ttl: .8, rise: -20 },
  heal: { size: 13, weight: 600, color: '#b6e3a0', ttl: .85, rise: 16 },
};
const MERGE_WINDOW = .28, MERGE_DISTANCE = 30;
const TEXT_LANES = [[0,-22],[0,-48],[0,-78],[0,44],[0,78],[0,-124],[112,-50],[-112,-50],[0,110]];

export function createDamageNumbers() {
  const items = [];
  let lane = 0;
  return {
    items,
    clear() { items.length = 0; },
    // Multi-hit attacks on one target add up into a single readable number.
    add({ x, y, amount, critical = false, kind = 'normal' }, { limit = 28 } = {}) {
      amount = Math.round(finite(amount));
      if (!(amount > 0) || !Number.isFinite(x) || !Number.isFinite(y)) return null;
      const style = critical && kind === 'normal' ? 'crit' : NUMBER_STYLES[kind] ? kind : 'normal';
      const family = style === 'crit' ? 'normal' : style;
      const merged = items.find(item => item.family === family && item.age < MERGE_WINDOW && Math.hypot(item.x0 - x, item.y0 - y) < MERGE_DISTANCE);
      if (merged) {
        merged.amount += amount;
        if (style === 'crit') { merged.style = 'crit'; merged.ttl = NUMBER_STYLES.crit.ttl; }
        merged.pop = 0;
        return merged;
      }
      if (items.length >= limit) {
        // Crowded fights drop plain numbers first; a crit or a hit on the player is never lost.
        if (style === 'normal') return null;
        const victim = items.findIndex(item => item.style === 'normal');
        items.splice(victim < 0 ? 0 : victim, 1);
      }
      // Alternate lanes so simultaneous hits on neighbours do not stack on one pixel.
      lane = (lane + 1) % 3;
      const item = { x, y, x0: x, y0: y, amount, style, family, age: 0, pop: 0, ttl: NUMBER_STYLES[style].ttl, drift: (lane - 1) * 9, tilt: style === 'crit' ? (lane - 1) * .07 : 0 };
      items.push(item);
      return item;
    },
    draw(ctx, dt, { reducedMotion = false, reserve } = {}) {
      dt = clamp(dt, 0, .1);
      ctx.save();
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.lineJoin = 'round';
      let drawn = 0;
      for (let i = items.length - 1; i >= 0; i--) {
        const item = items[i], style = NUMBER_STYLES[item.style];
        item.age += dt; item.pop += dt;
        if (item.age >= item.ttl) { items.splice(i, 1); continue; }
        const life = item.age / item.ttl;
        // Ease-out travel: fast at first so the number clears the sprite, then it hangs.
        const travel = reducedMotion ? 0 : 1 - (1 - life) * (1 - life);
        const x = item.x + item.drift * travel, y = item.y - style.rise * travel;
        const pop = reducedMotion ? 1 : 1 + (item.style === 'crit' ? .2 : .09) * Math.max(0, 1 - item.pop / .16);
        const text = item.style === 'heal' ? `+${item.amount}` : item.style === 'hurt' ? `-${item.amount}` : item.style === 'crit' ? `${item.amount}!` : String(item.amount);
        ctx.font = `${style.weight} ${style.size}px Georgia,"Microsoft YaHei",serif`;
        let laneX = 0, laneY = 0;
        if (reserve) {
          if (drawn >= (reducedMotion ? 4 : 8)) continue;
          const w = Math.ceil(ctx.measureText(text).width * .62) + 3, h = style.size * .72 + 2;
          const fits = ([dx,dy]) => reserve(x+dx, y+dy, w, h);
          if (!item.lane || !fits(item.lane)) item.lane = TEXT_LANES.find(fits);
          if (!item.lane) continue;
          [laneX, laneY] = item.lane;
        }
        drawn++;
        ctx.save();
        ctx.translate(x + laneX, y + laneY);
        if (item.tilt && !reducedMotion) ctx.rotate(item.tilt);
        ctx.scale(pop, pop);
        ctx.globalAlpha = clamp((1 - life) * 3.2);
        ctx.lineWidth = item.style === 'crit' ? 4 : 3;
        ctx.strokeStyle = '#231509d9';
        ctx.strokeText(text, 0, 0);
        ctx.fillStyle = style.color;
        ctx.fillText(text, 0, 0);
        ctx.restore();
      }
      ctx.restore();
    },
  };
}

// ---------------------------------------------------------------------------
// Per-enemy hit reaction: flash, knock-back offset, squash and a short pose hold.
// The hold freezes only the drawn pose ("visual hit-stop"); positions keep interpolating.
// ---------------------------------------------------------------------------
export function createHitReactions() {
  const active = new Map();
  return {
    size: () => active.size,
    clear() { active.clear(); },
    react(id, now, dirX = 0, dirY = 0, tier = 'light') {
      if (id === undefined || id === null || !HIT_TIERS[tier] || !Number.isFinite(now)) return;
      const current = active.get(id);
      // A weaker hit never cuts a stronger reaction short.
      if (current && TIER_ORDER.indexOf(current.tier) > TIER_ORDER.indexOf(tier) && now - current.at < HIT_TIERS[current.tier].duration) return;
      const length = Math.hypot(finite(dirX), finite(dirY));
      active.set(id, { at: now, tier, dx: length ? dirX / length : 0, dy: length ? dirY / length : 0, heldTime: null });
    },
    sample(id, now, time, { reducedMotion = false } = {}) {
      const reaction = active.get(id);
      if (!reaction) return null;
      const tier = HIT_TIERS[reaction.tier], age = now - reaction.at;
      if (!(age >= 0) || age >= tier.duration) { active.delete(id); return null; }
      const flash = clamp(1 - age / tier.flash);
      if (reducedMotion) return { dx: 0, dy: 0, squash: 0, flash: flash * .5, time };
      const held = age < tier.stop;
      if (held && reaction.heldTime === null) reaction.heldTime = time;
      const release = held ? 1 : (1 - (age - tier.stop) / (tier.duration - tier.stop)) ** 2;
      return {
        dx: reaction.dx * tier.knock * release,
        dy: reaction.dy * tier.knock * release,
        squash: tier.squash * release,
        flash: held ? 1 : flash,
        time: held && reaction.heldTime !== null ? reaction.heldTime : time,
      };
    },
    retain(ids) {
      const keep = ids instanceof Set ? ids : new Set(ids);
      for (const id of active.keys()) if (!keep.has(id)) active.delete(id);
    },
  };
}

// ---------------------------------------------------------------------------
// Screen shake: one damped, directional oscillation. Simultaneous kicks take the
// strongest instead of adding up, so two players' ultimates cannot stack into nausea.
// ---------------------------------------------------------------------------
const SHAKE_DECAY = 13, SHAKE_FREQUENCY = 62, SHAKE_MAX = 9;

export function createShake(random = Math.random) {
  let magnitude = 0, age = 0, dx = 1, dy = 0;
  const envelope = () => magnitude * Math.exp(-age * SHAKE_DECAY);
  return {
    level: envelope,
    clear() { magnitude = 0; age = 0; },
    kick(amount, dirX = 0, dirY = 0) {
      amount = Math.min(SHAKE_MAX, finite(amount));
      if (!(amount > 0) || amount < envelope()) return false;
      const length = Math.hypot(finite(dirX), finite(dirY));
      if (length > 0) { dx = dirX / length; dy = dirY / length; }
      else { const angle = random() * TAU; dx = Math.cos(angle); dy = Math.sin(angle); }
      magnitude = amount; age = 0;
      return true;
    },
    offset(dt) {
      age += clamp(dt, 0, .1);
      const strength = envelope();
      if (strength < .05) { magnitude = 0; return { x: 0, y: 0 }; }
      // Starts at full displacement along the hit direction, then rings back through zero.
      const wave = Math.cos(age * SHAKE_FREQUENCY);
      return { x: dx * strength * wave, y: dy * strength * wave };
    },
  };
}

// ---------------------------------------------------------------------------
// Short-lived bursts drawn in world space: crit star, kill ring.
// ---------------------------------------------------------------------------
export function createBursts() {
  const items = [];
  return {
    items,
    clear() { items.length = 0; },
    add(kind, x, y, radius = 18, { limit = 24 } = {}) {
      if (items.length >= limit || !Number.isFinite(x) || !Number.isFinite(y)) return;
      items.push({ kind, x, y, radius: Math.max(4, finite(radius, 18)), age: 0, ttl: kind === 'ring' ? .34 : .2 });
    },
    draw(ctx, dt, {critFlare = null} = {}) {
      dt = clamp(dt, 0, .1);
      ctx.save();
      ctx.lineCap = 'round';
      for (let i = items.length - 1; i >= 0; i--) {
        const item = items[i];
        item.age += dt;
        if (item.age >= item.ttl) { items.splice(i, 1); continue; }
        const life = item.age / item.ttl, out = 1 - (1 - life) ** 3;
        ctx.globalAlpha = clamp(1 - life);
        if (item.kind === 'ring') {
          ctx.beginPath();
          ctx.arc(item.x, item.y, item.radius * (.5 + out * 1.6), 0, TAU);
          ctx.strokeStyle = '#ffe9b8';
          ctx.lineWidth = 3 * (1 - life) + .6;
          ctx.stroke();
        } else {
          // Two counter-rotating four-point stars: long axis first, so a crit
          // reads as a glint with a brighter inner core, not a blob.
          const long = item.radius * (.7 + out * 1.1), short = long * .42;
          const spin = life * 1.1;
          ctx.save();
          ctx.translate(item.x, item.y);
          ctx.rotate(spin);
          ctx.strokeStyle = '#ffe08a';
          ctx.lineWidth = 2.6 * (1 - life) + .5;
          ctx.beginPath();
          ctx.moveTo(-long, 0); ctx.lineTo(long, 0);
          ctx.moveTo(0, -long); ctx.lineTo(0, long);
          ctx.moveTo(-short, -short); ctx.lineTo(short, short);
          ctx.moveTo(-short, short); ctx.lineTo(short, -short);
          ctx.stroke();
          ctx.rotate(-spin * 2.1);
          const inner = long * .52;
          ctx.strokeStyle = '#fff4d0';
          ctx.lineWidth = 2 * (1 - life) + .5;
          ctx.beginPath();
          ctx.moveTo(-inner, 0); ctx.lineTo(inner, 0);
          ctx.moveTo(0, -inner); ctx.lineTo(0, inner);
          ctx.stroke();
          ctx.restore();
          if (critFlare) critFlare(ctx, item.x, item.y, long, 1 - life);
        }
      }
      ctx.restore();
    },
  };
}

// Sparks leave along the hit direction in a cone; an even 360° puff has no weight.
export function sparkVelocity(dirX, dirY, random = Math.random, spread = .55) {
  const length = Math.hypot(finite(dirX), finite(dirY));
  const base = length ? Math.atan2(dirY, dirX) : random() * TAU;
  const angle = base + (random() - .5) * 2 * (length ? spread : Math.PI);
  const speed = 90 + random() * 150;
  return { vx: Math.cos(angle) * speed, vy: Math.sin(angle) * speed };
}
