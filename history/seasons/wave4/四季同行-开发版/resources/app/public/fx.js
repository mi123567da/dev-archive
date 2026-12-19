// Presentation-only combat FX: ink motes, tapered brush slashes, charge glow.
// Pure canvas drawing + particle emitters; nothing here reads or writes simulation state.
// Layering doctrine: every impact gets three depths — a hot additive core that reads
// instantly, a mid tone that carries the shape, and a slow dark layer that lingers.
// Fast layers fade fast; slow layers keep moving after the flash is gone.
const TAU = Math.PI * 2;
const finite = (value, fallback = 0) => Number.isFinite(value) ? value : fallback;

// Quality flags live in app.js's module scope; reaching for them from here would
// throw a ReferenceError every frame. The host pushes them in once per frame.
const fxOptions = { performanceMode: false, reducedMotion: false };
export function setFxOptions(options = {}) {
  if (options.performanceMode !== undefined) fxOptions.performanceMode = !!options.performanceMode;
  if (options.reducedMotion !== undefined) fxOptions.reducedMotion = !!options.reducedMotion;
}

// Ink motes: two depths. A few large slow wisps that hang in the air, plus small
// dark specks that scatter first. The slow layer is what stops death feeling like
// a sprite swapping out.
export function spawnInkMotes(particles, x, y, count, cap = 350) {
  for (let i = 0; i < count && particles.length < cap; i++) {
    const angle = Math.random() * TAU, dist = Math.random() * 9;
    const wisp = Math.random() < .28; // large, slow, long-lived layer
    particles.push({
      x: x + Math.cos(angle) * dist,
      y: y + Math.sin(angle) * dist,
      vx: (Math.random() - .5) * (wisp ? 16 : 34),
      vy: wisp ? -14 - Math.random() * 18 : -26 - Math.random() * 44,
      life: wisp ? .9 + Math.random() * .5 : .5 + Math.random() * .45,
      max: wisp ? 1.4 : .95,
      color: wisp ? (Math.random() < .5 ? '#2c2619' : '#443b2b') : (Math.random() < .55 ? '#3a3226' : '#514738'),
      r: wisp ? 3.4 + Math.random() * 2.6 : 1.6 + Math.random() * 2.4,
      ink: true,
      wisp,
    });
  }
}

// Dust: a ground-hugging sheet plus a few kicked clods. The sheet expands and fades
// in place; the clods arc. Two behaviors from one emitter.
export function spawnDust(particles, x, y, count, cap = 350) {
  for (let i = 0; i < count && particles.length < cap; i++) {
    const clod = Math.random() < .3;
    particles.push({
      x: x + (Math.random() - .5) * 16, y: y + 6 + Math.random() * 3,
      vx: (Math.random() - .5) * (clod ? 130 : 90),
      vy: clod ? -30 - Math.random() * 30 : -8 - Math.random() * 22,
      life: clod ? .38 + Math.random() * .18 : .28 + Math.random() * .2,
      max: clod ? .56 : .48,
      color: Math.random() < .5 ? '#d9cdb0' : '#c9b896',
      r: clod ? 1.4 + Math.random() : 2 + Math.random() * 2,
      clod,
    });
  }
}

// Impact flash ring: an additive shockwave that expands and thins. Sits under the
// sparks, over the world — the "air displacement" of a real hit.
export function drawImpactRing(ctx, x, y, radius, life) {
  const fade = Math.max(0, Math.min(1, life));
  ctx.save();
  ctx.globalCompositeOperation = 'lighter';
  ctx.globalAlpha = fade * .5;
  ctx.beginPath();
  ctx.arc(x, y, radius * (1.6 - fade * .6), 0, TAU);
  ctx.strokeStyle = '#ffe9b8';
  ctx.lineWidth = 2.5 * fade + .5;
  ctx.stroke();
  ctx.restore();
}

// Three-stroke tapered slash with a hot core: reads as a brush cut, not an arc outline.
// life is 0→1 progress of the effect (1 = fresh, 0 = gone).
// Layers: soft outer wash (paint) → body strokes (shape) → additive core (edge)
// → trailing sparks thrown off the tip.
export function drawTaperedSlash(ctx, x, y, radius, angle, life) {
  const fade = Math.max(0, Math.min(1, life));
  const sweep = 1.3 + .35 * fade, spread = radius * (1.14 - fade * .1);
  ctx.save();
  ctx.translate(x, y);
  ctx.rotate(angle);
  ctx.lineCap = 'round';
  // Layer 0: a wide, faint wash behind everything — the "wet ink" the stroke sits in.
  ctx.globalAlpha = .22 * fade;
  ctx.strokeStyle = '#e8c98f';
  ctx.lineWidth = (11 * fade + 4);
  ctx.beginPath();
  ctx.arc(0, 0, spread * .96, -sweep, sweep);
  ctx.stroke();
  ctx.globalAlpha = 1;
  // Layer 1: outer body — three strokes from wide base to fine tip along the swing.
  const strokes = [[1, 8.5 * fade + 2], [.62, 5.5 * fade + 1.4], [.3, 3 * fade + .8]];
  for (const [reach, width] of strokes) {
    ctx.strokeStyle = 'rgba(244,210,154,' + (.85 * fade * (1.05 - reach * .35)).toFixed(3) + ')';
    ctx.lineWidth = width;
    ctx.beginPath();
    ctx.arc(0, 0, spread * (1.04 - reach * .16), -sweep * reach, sweep * reach);
    ctx.stroke();
  }
  // Layer 2: hot core with additive blending — the edge that actually cut.
  ctx.globalCompositeOperation = 'lighter';
  ctx.strokeStyle = 'rgba(255,246,218,' + (.9 * fade).toFixed(3) + ')';
  ctx.lineWidth = 2.2 * fade + .6;
  ctx.beginPath();
  ctx.arc(0, 0, spread - 6, -sweep * .82, sweep * .82);
  ctx.stroke();
  // Layer 3: tip glint + a short counter-flick near the base, like a wrist snap.
  ctx.fillStyle = 'rgba(255,240,205,' + (.8 * fade).toFixed(3) + ')';
  ctx.beginPath();
  ctx.arc(spread, 0, 3.4 * fade + 1, 0, TAU);
  ctx.fill();
  ctx.strokeStyle = 'rgba(255,231,178,' + (.5 * fade).toFixed(3) + ')';
  ctx.lineWidth = 1.4 * fade + .4;
  ctx.beginPath();
  ctx.arc(0, 0, spread * .58, -sweep * .3, sweep * .3);
  ctx.stroke();
  ctx.restore();
}

// Wind-up aura, three beats of the charge rhythm:
//   起势 (gather)  — outer motes drift inward, halo contracts
//   峰值 (peak)    — pulse tops out, rim flashes
//   锐化 (sharpen) — the longer it charges, the crisper and hotter the rim
// Drawn in enemy-local space (origin at the body center). `phase` 0→1 is how far
// through the wind-up the enemy is (callers pass elapsed/expected); defaults to a
// steady pulse so existing call sites keep working.
export function drawChargeGlow(ctx, radius, time, phase = null) {
  const p = phase === null ? .5 + .5 * Math.sin(time * 16) : Math.max(0, Math.min(1, phase));
  const pulse = phase === null ? p : .5 + .5 * Math.sin(time * 14);
  const sharpen = phase === null ? 0 : p; // 0 = early gather, 1 = about to burst
  ctx.save();
  ctx.globalCompositeOperation = 'lighter';
  // Beat 1 — gather: a broad soft halo that slightly contracts as p grows.
  const gather = 1.34 - sharpen * .1;
  ctx.globalAlpha = .1 + pulse * .12 + sharpen * .08;
  ctx.beginPath();
  ctx.arc(0, 0, radius * gather + pulse * 4, 0, TAU);
  ctx.fillStyle = '#c96f2e';
  ctx.fill();
  // Beat 2 — body aura, breathing with the pulse.
  ctx.globalAlpha = .14 + pulse * .2 + sharpen * .1;
  ctx.beginPath();
  ctx.arc(0, 0, radius * 1.16 + pulse * 3, 0, TAU);
  ctx.fillStyle = '#ff9d4d';
  ctx.fill();
  // Beat 3 — rim: brightens and tightens as the cast approaches.
  ctx.globalAlpha = .3 + pulse * .4 + sharpen * .45;
  ctx.beginPath();
  ctx.arc(0, 0, radius * (1.18 - sharpen * .06) + pulse * 3, 0, TAU);
  ctx.strokeStyle = sharpen > .6 ? '#ffe2ae' : '#ffd9a8';
  ctx.lineWidth = 1.2 + pulse * 2 + sharpen * 1.6;
  ctx.stroke();
  // Rising sparks only in the last third — the "about to let go" tell.
  if (sharpen > .66 && Math.sin(time * 31) > .2) {
    ctx.globalAlpha = (sharpen - .66) * 1.4;
    for (let i = 0; i < 3; i++) {
      const a = time * 2.2 + i * TAU / 3;
      ctx.beginPath();
      ctx.arc(Math.cos(a) * radius * 1.1, Math.sin(a) * radius * 1.1 - 4, 1.6, 0, TAU);
      ctx.fillStyle = '#ffdf9e';
      ctx.fill();
    }
  }
  ctx.restore();
}

// Season counter (×2.00) resonance: one short, thin gold ring that snaps outward
// and dies. Deliberately unlike the crit flare (no rays, no star): the two read
// differently even from the back of the room — "this element beats this boss".
export function drawCounterResonance(ctx, x, y, radius, life) {
  const fade = Math.max(0, Math.min(1, life));
  if (fade <= 0) return;
  const grow = 1 - fade;                 // 0 = fresh, 1 = gone
  const ring = radius * (.85 + grow * 1.15);
  ctx.save();
  ctx.globalCompositeOperation = 'lighter';
  ctx.lineCap = 'round';
  ctx.globalAlpha = fade * .9;
  ctx.strokeStyle = '#ffcf4a';
  ctx.lineWidth = 3.2 * fade + .8;
  ctx.beginPath();
  ctx.arc(x, y, ring, 0, TAU);
  ctx.stroke();
  ctx.globalAlpha = fade * .45;
  ctx.strokeStyle = '#fff3c4';
  ctx.lineWidth = 1.2 * fade + .3;
  ctx.beginPath();
  ctx.arc(x, y, ring * .82, 0, TAU);
  ctx.stroke();
  // Four short gold ticks on the diagonals — the "resonance" signature.
  ctx.globalAlpha = fade * .75;
  ctx.strokeStyle = '#ffe08a';
  ctx.lineWidth = 2 * fade + .4;
  for (let i = 0; i < 4; i++) {
    const a = i * TAU / 4 + Math.PI / 4;
    const inner = ring * .92, outer = ring * 1.16;
    ctx.beginPath();
    ctx.moveTo(x + Math.cos(a) * inner, y + Math.sin(a) * inner);
    ctx.lineTo(x + Math.cos(a) * outer, y + Math.sin(a) * outer);
    ctx.stroke();
  }
  ctx.restore();
}

// Critical hit focal point: rotating star pair plus eight radiating rays that shoot
// out and shrink — the "lens flare" moment that makes a crit worth reading.
export function drawCritFlare(ctx, x, y, radius, life) {
  const fade = Math.max(0, Math.min(1, life));
  if (fade <= 0) return;
  ctx.save();
  ctx.translate(x, y);
  ctx.globalCompositeOperation = 'lighter';
  const rays = 8;
  for (let i = 0; i < rays; i++) {
    const a = i * TAU / rays + life * .6;
    const reach = radius * (1 + (1 - fade) * 1.4);
    ctx.globalAlpha = fade * .6;
    ctx.strokeStyle = '#ffdf9e';
    ctx.lineWidth = 1.6 * fade + .4;
    ctx.beginPath();
    ctx.moveTo(Math.cos(a) * radius * .5, Math.sin(a) * radius * .5);
    ctx.lineTo(Math.cos(a) * reach, Math.sin(a) * reach);
    ctx.stroke();
  }
  ctx.restore();
}

// ---- Brush-trail layer: projectiles leave a fading ink stroke. ----
// Not particles: a short list of strokes (x1,y1→x2,y2) drawn under entities,
// each fading over ~0.3s. The tail narrows toward the head — a line drawn
// by a brush lifting off the paper.
const TRAIL_TTL = .3;
const trailStrokes = []; // {x1,y1,x2,y2,color,w,at}
const TRAIL_KINDS = new Set(['shadowArrow', 'shadowOrb', 'shadowDart', 'seed', 'wind', 'frost', 'bat']);
const TRAIL_COLOR = { shadowArrow: '#a786c9', shadowOrb: '#a786c9', shadowDart: '#a786c9', seed: '#c6dd9a', wind: '#d5e6b3', frost: '#bfe6dc', bat: '#a9efe3' };

export function addProjectileTrail(projectiles, dt, now, colorResolver = null) {
  if (fxOptions.performanceMode || fxOptions.reducedMotion || document.hidden) return;
  for (const p of projectiles) {
    if (!TRAIL_KINDS.has(p.kind)) continue;
    if (Math.hypot(p.vx || 0, p.vy || 0) < 40) continue;
    const resolvedColor = colorResolver ? colorResolver(p) : null;
    trailStrokes.push({
      x1: p.x - (p.vx || 0) * .07, y1: p.y - (p.vy || 0) * .07,
      x2: p.x, y2: p.y,
      color: resolvedColor || TRAIL_COLOR[p.kind] || '#e8c98f',
      w: 1.6 + (p.radius || 4) * .3,
      at: now,
    });
  }
  for (let i = trailStrokes.length - 1; i >= 0; i--) {
    if (now - trailStrokes[i].at > TRAIL_TTL * 1000) trailStrokes.splice(i, 1);
  }
  if (trailStrokes.length > 64) trailStrokes.splice(0, trailStrokes.length - 64);
}

export function drawProjectileTrails(ctx, now) {
  if (!trailStrokes.length) return;
  ctx.save();
  ctx.lineCap = 'round';
  for (const s of trailStrokes) {
    const age = (now - s.at) / (TRAIL_TTL * 1000);
    ctx.globalAlpha = (1 - age) * .5;
    ctx.strokeStyle = s.color;
    ctx.lineWidth = s.w * (1 - age * .6);
    ctx.beginPath();
    ctx.moveTo(s.x1, s.y1);
    ctx.lineTo(s.x2, s.y2);
    ctx.stroke();
  }
  ctx.restore();
}

// ---- Ink stains: the paper remembers the battle. ----
// Faint elliptical marks where things died. Slow layer (0.6-1s), drawn on the
// ground before entities. Cap 24 (12 in performance mode).
const stains = []; // {x,y,rx,ry,color,at,ttl}
const STAIN_SEASON = { spring: '#5e7d8a', summer: '#8a6b46', autumn: '#8a5a35', winter: '#5b6b68' };

export function addInkStain(x, y, radius, season, now, big = false) {
  if (fxOptions.performanceMode && stains.length >= 12) stains.shift();
  stains.push({
    x, y,
    rx: radius * (big ? .95 : .7) * (.9 + Math.random() * .3),
    ry: radius * (big ? .5 : .34) * (.9 + Math.random() * .3),
    color: STAIN_SEASON[season] || '#443b2b',
    at: now,
    ttl: big ? 1 : .65,
  });
  if (stains.length > (fxOptions.performanceMode ? 12 : 24)) stains.shift();
}

export function drawInkStains(ctx, now) {
  if (!stains.length) return;
  ctx.save();
  for (let i = stains.length - 1; i >= 0; i--) {
    const s = stains[i];
    const age = (now - s.at) / (s.ttl * 1000);
    if (age >= 1) { stains.splice(i, 1); continue; }
    // Ease: darkens slightly in, then fades long.
    const alpha = age < .2 ? age / .2 * .13 : .13 * (1 - (age - .2) / .8);
    ctx.globalAlpha = alpha;
    ctx.beginPath();
    ctx.ellipse(s.x, s.y + 4, s.rx * (1 + age * .25), s.ry * (1 + age * .25), 0, 0, TAU);
    ctx.fillStyle = s.color;
    ctx.fill();
  }
  ctx.restore();
}

export function clearInkStains() { stains.length = 0; trailStrokes.length = 0; }

// ---- Boss charge ink-pull: motes are sucked IN toward the caster. ----
// Adds attractor particles to the shared list; the frame loop's gravity branch
// is bypassed via the `attract` flag handled in app.js.
export function spawnChargeInk(particles, x, y, count, cap = 350) {
  if (fxOptions.performanceMode || fxOptions.reducedMotion) return;
  for (let i = 0; i < count && particles.length < cap; i++) {
    const angle = Math.random() * TAU, dist = 60 + Math.random() * 50;
    particles.push({
      x: x + Math.cos(angle) * dist,
      y: y + Math.sin(angle) * dist * .7,
      vx: 0, vy: 0,
      life: .5 + Math.random() * .2, max: .7,
      color: Math.random() < .5 ? '#2c2619' : '#514738',
      r: 1.8 + Math.random() * 1.6,
      ink: true,
      attract: { x, y },
    });
  }
}

// ---- Death shatter: a monster breaks into a few brush-stroke shards. ----
// Shards are short-lived particles with angular velocity; a couple of them stay
// on the ground briefly as debris marks (the paper remembers the kill, like stains).
const shards = []; // {x,y,vx,vy,rot,vr,life,max,w,len,color,at}
const DEBRIS_TTL = .8;

export function spawnShards(x, y, radius, color, count, now, big = false) {
  if (fxOptions.performanceMode || fxOptions.reducedMotion) return;
  const n = Math.min(count, big ? 14 : 9);
  for (let i = 0; i < n; i++) {
    const angle = Math.random() * TAU, speed = (big ? 130 : 90) + Math.random() * (big ? 150 : 90);
    shards.push({
      x, y: y - (big ? 10 : 4),
      vx: Math.cos(angle) * speed, vy: Math.sin(angle) * speed * .55 - (big ? 60 : 40),
      rot: Math.random() * TAU, vr: (Math.random() - .5) * 9,
      life: 0, max: .32 + Math.random() * .3,
      w: 1.6 + Math.random() * 1.8, len: (big ? 8 : 5) + Math.random() * (big ? 8 : 5),
      color,
    });
  }
  if (shards.length > 90) shards.splice(0, shards.length - 90);
  // Debris marks: 2-3 thin dark slivers that sit on the ground and fade slowly.
  const debris = big ? 3 : 2;
  for (let i = 0; i < debris; i++) {
    const angle = Math.random() * TAU, dist = radius * (.5 + Math.random() * .9);
    shards.push({
      x: x + Math.cos(angle) * dist, y: y + Math.sin(angle) * dist * .5 + 4,
      vx: 0, vy: 0, rot: angle, vr: 0,
      life: 0, max: DEBRIS_TTL + Math.random() * .3,
      w: 1.2 + Math.random(), len: 3 + Math.random() * 4,
      color: '#3a3226', debris: true,
    });
  }
}

export function drawShards(ctx, dt) {
  if (!shards.length) return;
  ctx.save();
  ctx.lineCap = 'round';
  for (let i = shards.length - 1; i >= 0; i--) {
    const s = shards[i];
    s.life += dt;
    if (s.life >= s.max) { shards.splice(i, 1); continue; }
    const k = s.life / s.max;
    if (s.debris) {
      // Debris: no motion, just a fading sliver on the ground.
      ctx.globalAlpha = .5 * (1 - k);
      ctx.strokeStyle = s.color;
      ctx.lineWidth = s.w;
      ctx.beginPath();
      ctx.moveTo(s.x - Math.cos(s.rot) * s.len, s.y - Math.sin(s.rot) * s.len * .4);
      ctx.lineTo(s.x + Math.cos(s.rot) * s.len, s.y + Math.sin(s.rot) * s.len * .4);
      ctx.stroke();
      continue;
    }
    // Flight: gravity, spin, drag.
    s.vy += 260 * dt;
    s.vx *= (1 - 1.6 * dt);
    s.x += s.vx * dt; s.y += s.vy * dt;
    s.rot += s.vr * dt;
    // A shard lands once it sinks past its spawn height; it then settles flat and fades.
    if (s.y > s.len + 6) { s.vy = 0; s.vx *= .6; s.vr *= .5; }
    ctx.globalAlpha = (1 - k) * .85;
    ctx.translate(s.x, s.y);
    ctx.rotate(s.rot);
    // Two-tone: dark body + one bright edge catching the flash.
    ctx.strokeStyle = s.color;
    ctx.lineWidth = s.w;
    ctx.beginPath();
    ctx.moveTo(-s.len, 0);
    ctx.lineTo(s.len, 0);
    ctx.stroke();
    ctx.globalAlpha = (1 - k) * .5;
    ctx.strokeStyle = '#fff2cf';
    ctx.lineWidth = Math.max(.6, s.w * .4);
    ctx.beginPath();
    ctx.moveTo(s.len * .3, 0);
    ctx.lineTo(s.len, 0);
    ctx.stroke();
    ctx.rotate(-s.rot);
    ctx.translate(-s.x, -s.y);
  }
  ctx.restore();
  ctx.globalAlpha = 1;
}

export function clearShards() { shards.length = 0; }

// ---- Afterglow: a slow ground ring that lingers after a big death. ----
// Peak happens instantly (the kill itself), then only the long decay remains —
// the "尾韵" of the three-beat rhythm. Cap 5; each fades over ~1.1s.
const afterglows = []; // {x,y,r,color,at,ttl}

export function addAfterglow(x, y, radius, color, now) {
  if (fxOptions.performanceMode) return;
  afterglows.push({ x, y, r: radius, color: color || '#ffd9a0', at: now, ttl: 1.1 });
  if (afterglows.length > 5) afterglows.shift();
}

export function drawAfterglows(ctx, now) {
  if (!afterglows.length) return;
  ctx.save();
  for (let i = afterglows.length - 1; i >= 0; i--) {
    const a = afterglows[i], k = (now - a.at) / (a.ttl * 1000);
    if (k >= 1) { afterglows.splice(i, 1); continue; }
    // Two soft rings drifting apart, plus a faint ground glow — no additive core,
    // the hot moment already happened; this is only the memory of it.
    const ease = 1 - (1 - k) ** 2;
    ctx.globalAlpha = .16 * (1 - k);
    ctx.beginPath();
    ctx.ellipse(a.x, a.y + 4, a.r * (1 + ease * 1.1), a.r * .5 * (1 + ease * 1.1), 0, 0, TAU);
    ctx.fillStyle = a.color;
    ctx.fill();
    ctx.globalAlpha = .22 * (1 - k);
    ctx.strokeStyle = a.color;
    ctx.lineWidth = 1.5 * (1 - k) + .4;
    ctx.beginPath();
    ctx.ellipse(a.x, a.y + 4, a.r * (1 + ease * 1.6), a.r * .5 * (1 + ease * 1.6), 0, 0, TAU);
    ctx.stroke();
  }
  ctx.restore();
}
