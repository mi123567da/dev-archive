// Presentation-only helpers. They never change simulation state or hitboxes.
import { horizontalFacingScale } from './sprite-art.js';
const TAU = Math.PI * 2;
const finite = (value, fallback = 0) => Number.isFinite(value) ? value : fallback;
const clamp = (value, min = 0, max = 1) => Math.max(min, Math.min(max, finite(value)));
const CHARACTER_COLORS = { shade: '#d9c8ec', bloom: '#e8ddb0', gale: '#c3e9db', blade: '#f0b3a2' };
const HERO_ANIMATION_MS = { shadow_auto_attack: 440, shadow_fold_step: 650, blade_auto_attack: 440, blade_q: 650, gale_cast: 640 };

function heroAttackAnimation(player) {
  if (player.character === 'shade' && player.attackSound === 'shadowOrb') return 'shadow_auto_attack';
  if (player.character === 'shade' && player.attackSound === 'ability-shade' && player.action === 'shade') return 'shadow_fold_step';
  if (player.character === 'blade' && player.attackSound === 'blade') return 'blade_auto_attack';
  if (player.character === 'blade' && player.attackSound === 'ability-blade' && player.action === 'blade') return 'blade_q';
  if (player.character === 'gale' && player.attackSound === 'bat') return 'gale_cast';
  return null;
}

const aimAngleOf = player => Math.atan2(finite(player.facingY), finite(player.facingX, 1));

// Detects the authoritative attackSerial / castSerial edges once per player. It is visual-only:
// missing clips and unrecognized attacks simply return null and keep the base sprite.
// Cast edges win over attack edges: an ability raises both counters in one authoritative tick,
// so a Q/E must not be replaced by the auto-attack frame that rides on the same snapshot.
export function createHeroAnimationState() {
  const players = new Map();
  const lifetime = state => (HERO_ANIMATION_MS[state?.key] || 0) / 1000;
  const sample = (player, time) => {
    if (!player?.id) return null;
    const state = players.get(player.id);
    if (!state?.key) return null;
    const now = finite(time);
    if (now - state.startedAt >= lifetime(state)) {
      state.key = null;
      state.source = null;
      return null;
    }
    return { key: state.key, elapsedMs: Math.max(0, Math.round((now - state.startedAt) * 1000)), angle: state.angle, source: state.source };
  };
  // Advances the edge detectors from a snapshot, then reports the clip running now.
  const ingest = (player, time) => {
    if (!player?.id) return null;
    const now = finite(time);
    const castSerial = Number.isFinite(player.castSerial) ? player.castSerial : 0;
    const attackSerial = Number.isFinite(player.attackSerial) ? player.attackSerial : 0;
    let previous = players.get(player.id);
    if (!previous) {
      players.set(player.id, { attackSerial, castSerial, key: null, startedAt: now, angle: null, source: null });
      return sample(player, now);
    }
    if (attackSerial < previous.attackSerial || castSerial < previous.castSerial) {
      // Server counters reset (respawn / resync): drop the clip instead of guessing.
      players.set(player.id, { attackSerial, castSerial, key: null, startedAt: now, angle: null, source: null });
      return null;
    }
    if (castSerial > previous.castSerial) {
      previous.castSerial = castSerial;
      previous.attackSerial = attackSerial;
      if (HERO_ANIMATION_MS[player.castKey]) {
        previous.key = player.castKey;
        previous.startedAt = now;
        previous.angle = finite(player.castAngle, aimAngleOf(player));
        previous.source = 'cast';
      }
      return sample(player, now);
    }
    if (attackSerial > previous.attackSerial) {
      previous.attackSerial = attackSerial;
      const nextKey = heroAttackAnimation(player);
      const casting = previous.source === 'cast' && now - previous.startedAt < lifetime(previous);
      // Never clip a running ability animation with the auto-attack that shares its tick.
      if (!casting && nextKey && !(nextKey === previous.key && now - previous.startedAt < lifetime(previous))) {
        previous.key = nextKey;
        previous.startedAt = now;
        previous.angle = finite(player.attackAngle, aimAngleOf(player));
        previous.source = 'auto';
      }
    }
    return sample(player, now);
  };
  const update = (player, time) => {
    ingest(player, time);
    return sample(player, time);
  };
  update.ingest = ingest;
  update.sample = sample;
  update.update = update;
  update.retain = ids => {
    const keep = new Set(ids);
    for (const id of players.keys()) if (!keep.has(id)) players.delete(id);
  };
  update.reset = () => players.clear();
  return update;
}

// Only the normal, authoritative blade attack has a standalone slash layer.
// Ability effects keep their existing presentation and are not inferred here.
export function heroAttackFxKey(animation) {
  return animation?.key === 'blade_auto_attack' ? 'blade_auto_attack_fx' : null;
}

// Dash time is authoritative in snapshots; the positive edge reliably starts
// one local visual clip per server dash, including for remote players.
// The clip keeps the dash vector captured at the edge, so a mid-dash direction
// change can never drag the afterimage in front of the archer.
const DASH_CLIP_MS = 300;
export function createHeroDashAnimationState() {
  const players = new Map();
  const sample = (player, time) => {
    if (!player?.id) return null;
    const state = players.get(player.id);
    if (!state?.key) return null;
    const elapsedMs = Math.max(0, Math.round((finite(time) - state.startedAt) * 1000));
    if (elapsedMs >= DASH_CLIP_MS) {
      state.key = null;
      return null;
    }
    return { key: state.key, elapsedMs, dx: state.dx, dy: state.dy };
  };
  const lockDirection = player => {
    const dx = finite(player.dashX), dy = finite(player.dashY), length = Math.hypot(dx, dy);
    if (length > .01) return { dx: dx / length, dy: dy / length };
    const fx = finite(player.facingX, 1), fy = finite(player.facingY), fallback = Math.hypot(fx, fy) || 1;
    return { dx: fx / fallback, dy: fy / fallback };
  };
  const ingest = (player, time) => {
    if (!player?.id) return null;
    const now = finite(time), active = finite(player.dashTime) > 0;
    let previous = players.get(player.id);
    if (!previous) {
      previous = { active, key: null, startedAt: now, dx: 0, dy: 0 };
      players.set(player.id, previous);
      if (!active || player.character !== 'shade') return null;
      const direction = lockDirection(player);
      previous.key = 'shadow_blink_afterimage';
      previous.dx = direction.dx;
      previous.dy = direction.dy;
      return sample(player, now);
    }
    if (!previous.active && active && player.character === 'shade') {
      const direction = lockDirection(player);
      previous.key = 'shadow_blink_afterimage';
      previous.startedAt = now;
      previous.dx = direction.dx;
      previous.dy = direction.dy;
    }
    previous.active = active;
    return sample(player, now);
  };
  const update = (player, time) => {
    ingest(player, time);
    return sample(player, time);
  };
  update.ingest = ingest;
  update.sample = sample;
  update.update = update;
  update.retain = ids => {
    const keep = new Set(ids);
    for (const id of players.keys()) if (!keep.has(id)) players.delete(id);
  };
  update.reset = () => players.clear();
  return update;
}

function ring(ctx, x, y, radius, color, width = 1, start = 0, end = TAU) {
  ctx.beginPath();
  ctx.arc(x, y, Math.max(0, radius), start, end);
  ctx.strokeStyle = color;
  ctx.lineWidth = width;
  ctx.stroke();
}

function oval(ctx, x, y, rx, ry, color) {
  ctx.beginPath();
  ctx.ellipse(x, y, rx, ry, 0, 0, TAU);
  ctx.fillStyle = color;
  ctx.fill();
}

export function warningProgress(effect) {
  return clamp(1 - finite(effect.ttl) / Math.max(.001, finite(effect.maxTtl, 1)));
}

// The server's normal attack pose lasts .18 seconds; abilities last .65.
// Recoil and follow-through add movement to the existing portrait, not a new identity.
// The server resolves one attack; the client cycles three swings from attackSerial so
// basic attacks read as a one-two-THREE rhythm. Hit timing and damage are untouched.
const COMBO_SWINGS = [
  { tilt: -.06, stretch: .035, squash: .022, recoil: 1.8 },
  { tilt: .05, stretch: .035, squash: .022, recoil: 1.8 },
  { tilt: -.08, stretch: .05, squash: .03, recoil: 3.4 },
];
// Seconds per idle breath; different per hero so a party never bobs in unison.
const BREATH_PERIOD = { shade: 2.2, bloom: 2.7, gale: 2, blade: 3 };
// 四位角色都有 hero_walk_* 的 4 帧步行图：步态起伏统一由 pos.blend / pos.phase 驱动的
// 连续正弦给出，再用 GAIT_DAMP 压住幅度，避免和手绘脚步节奏打架（抽帧感）。
const GAIT_DAMP = .5;

export function comboStep(player) {
  const serial = Number.isFinite(player?.attackSerial) ? player.attackSerial : 0;
  return ((serial % 3) + 3) % 3;
}

// Ability cast in three beats: gather (crouch), release (stretch), settle.
// Returns gather / release in 0..1 and overall progress u.
export function castPhase(player) {
  if (!player?.action || !(finite(player.actionTime) > 0)) return { u: 1, gather: 0, release: 0 };
  const u = 1 - clamp(player.actionTime / .65);
  const gather = u < .22 ? Math.sin(u / .22 * Math.PI / 2) : Math.max(0, 1 - (u - .22) / .16);
  const release = u < .22 ? 0 : Math.sin(clamp((u - .22) / .55) * Math.PI);
  return { u, gather, release };
}

export function heroPose(player, motion, time, { reducedMotion = false, hasActionFrame = false } = {}) {
  const blend = clamp(motion?.blend), phase = finite(motion?.phase), t = finite(time);
  const attack = clamp(player.attackPose / .18);
  const action = player.action ? Math.sin(clamp(player.actionTime / .65) * Math.PI) : 0;
  const strike = Math.sin((1 - attack) * Math.PI) * (attack > 0 ? 1 : 0);
  const dash = player.dashTime > 0;
  if (reducedMotion) return { bob: 0, rotation: 0, scaleX: 1, scaleY: 1, recoil: 0, lean: 0, lift: 0, trail: false };
  const swing = COMBO_SWINGS[comboStep(player)], cast = castPhase(player);
  const breathWave = Math.sin(t * Math.PI * 2 / (BREATH_PERIOD[player.character] || 2.4));
  const breath = breathWave * .014 * (1 - blend) * (dash ? 0 : 1);
  // 步态相位由实际位移累计（pos.phase），因此起停连续、不会跳帧；静止时只留呼吸。
  // hasActionFrame 为真表示此刻贴的是手绘逐帧图，起伏与左右倾再压一档，让手绘脚步主导。
  const gait = Math.sin(phase * 2), sway = Math.sin(phase);
  const damp = hasActionFrame ? GAIT_DAMP : 1;
  const poseDamp = hasActionFrame ? .5 : 1;
  const gaitBob = (gait * 1.05 - 1.05) * blend, idleBob = breathWave * .5 * (1 - blend);
  const gaitTilt = sway * .017 * blend * (dash ? .4 : 1);
  const lift = player.character === 'bloom' && player.action && finite(player.actionTime) > 0
    ? -Math.sin(clamp(player.actionTime / .65) * Math.PI) * 5.5
    : 0;
  return {
    bob: gaitBob * damp + idleBob,
    rotation: gaitTilt * damp + breathWave * .004 + (strike * swing.tilt - action * .035) * poseDamp,
    scaleX: 1 + (strike * swing.stretch + cast.gather * .05 - cast.release * .02) * poseDamp + (dash ? .14 : 0) - breath * .5 - gait * .004 * blend * damp,
    scaleY: 1 - (strike * swing.squash + cast.gather * .07 - cast.release * .05) * poseDamp + gait * .009 * blend * damp - (dash ? .09 : 0) + breath,
    recoil: strike ? -strike * swing.recoil * poseDamp : 0,
    // Forward lean while running and dashing; drawHeroSprite orients it to the art's facing.
    lean: blend * .04 + (dash ? .1 : 0),
    lift,
    trail: dash || player.action === 'shade',
  };
}

// Call with the context translated to the player's ground position, before flipping.
// The image/crop can also refer to a small pre-rasterized sprite supplied by the caller.
export function drawHeroSprite(ctx, image, crop, player, motion, time, options = {}) {
  if (!image || !crop || crop[2] <= 0 || crop[3] <= 0) return;
  const actionFrame = options.actionFrame;
  // Same continuous gait source as the caller's heroPose(): only damp it when a hand-drawn
  // walk/attack frame is actually on screen, otherwise the name tag and the sprite would drift.
  const pose = options.pose || heroPose(player, motion, time, { ...options, hasActionFrame: options.hasActionFrame ?? !!(actionFrame?.image) });
  const height = 82, width = crop[2] / crop[3] * height;
  const facingX = finite(player.facingX, 1);
  const baseFacing = options.artFacing || 'right';
  // An attack locks the body to the shot direction, but a near-vertical shot has no readable
  // horizontal side: fall back to the movement facing so the sprite never flips back and forth.
  const attackFacingX = finite(options.overrideFacingX, NaN);
  const bodyFacingX = Number.isFinite(attackFacingX) && Math.abs(attackFacingX) > .05 ? attackFacingX : facingX;
  const baseFlip = horizontalFacingScale(bodyFacingX, baseFacing);
  const fx = finite(player.facingX, 1), fy = finite(player.facingY);
  const length = Math.hypot(fx, fy) || 1;
  let dirX = fx / length, dirY = fy / length;
  // A dash keeps the authoritative dash vector, so reversing mid-dash cannot drag the
  // trail in front of the hero.
  if (finite(player.dashTime) > 0) {
    const dx = finite(player.dashX), dy = finite(player.dashY), dashLength = Math.hypot(dx, dy);
    if (dashLength > .01) { dirX = dx / dashLength; dirY = dy / dashLength; }
  }
  const color = CHARACTER_COLORS[player.character] || CHARACTER_COLORS.shade;
  ctx.save();
  // Cast telegraph on the ground: light gathers under the feet, then bursts outward.
  const cast = castPhase(player);
  if (cast.u < 1 && !options.performanceMode && !options.reducedMotion) {
    ctx.save();
    ctx.scale(1, .42);
    if (cast.gather > 0 && cast.u < .22) {
      ctx.globalAlpha *= .2 + cast.gather * .5;
      ring(ctx, 0, 24, 46 - cast.gather * 30, color, 2);
    } else {
      const out = clamp((cast.u - .22) / .5);
      ctx.globalAlpha *= (1 - out) * .7;
      ring(ctx, 0, 24, 16 + out * 44, color, 3 * (1 - out) + .6);
    }
    ctx.restore();
  }
  ctx.translate(0, pose.bob + (pose.lift || 0) + 11);
  if (pose.trail) {
    const count = options.performanceMode ? 1 : 4;
    for (let i = count; i > 0; i--) {
      ctx.save();
      ctx.globalAlpha *= .34 - i * .07;
      ctx.translate(-dirX * i * 15, -dirY * i * 15);
      ctx.scale(baseFlip, 1);
      ctx.drawImage(image, ...crop, -width / 2, -height, width, height);
      ctx.restore();
    }
    // Speed lines in the hero's colour sell the direction of a dash.
    if (finite(player.dashTime) > 0 && !options.performanceMode) {
      ctx.save();
      ctx.strokeStyle = color;
      ctx.lineCap = 'round';
      for (let i = 0; i < 3; i++) {
        const offset = -18 - i * 22, start = 26 + i * 9, span = 30 - i * 6;
        ctx.globalAlpha = .5 - i * .12;
        ctx.lineWidth = 2.2 - i * .5;
        ctx.beginPath();
        ctx.moveTo(-dirX * start, offset - dirY * start);
        ctx.lineTo(-dirX * (start + span), offset - dirY * (start + span));
        ctx.stroke();
      }
      ctx.restore();
    }
  }
  ctx.save();
  const sourceFacing = actionFrame?.facing || baseFacing;
  ctx.scale(horizontalFacingScale(bodyFacingX, sourceFacing), 1);
  ctx.translate(pose.recoil, 0);
  ctx.rotate(pose.rotation + finite(pose.lean) * (sourceFacing === 'left' ? -1 : 1));
  ctx.scale(pose.scaleX, pose.scaleY);
  if (actionFrame?.image && actionFrame.crop && actionFrame.anchor) {
    const scale = height / Math.max(1, finite(actionFrame.height, 82));
    const ax = finite(actionFrame.anchor.x, 64), ay = finite(actionFrame.anchor.y, 112);
    ctx.drawImage(actionFrame.image, ...actionFrame.crop, -ax * scale, -ay * scale, actionFrame.crop[2] * scale, actionFrame.crop[3] * scale);
  } else ctx.drawImage(image, ...crop, -width / 2, -height, width, height);
  ctx.restore();
  if (player.action && finite(player.actionTime) > 0 && !options.performanceMode) {
    const t = options.reducedMotion ? 0 : finite(time);
    const alpha = clamp(player.actionTime / .65);
    ctx.globalAlpha *= .25 + alpha * .35;
    ring(ctx, 0, -30, 24 + (1 - alpha) * 10, color, 1.2, -.7 + t, 1.4 + t);
    ring(ctx, 0, -30, 24 + (1 - alpha) * 10, color, 1.2, 2.45 + t, 4.55 + t);
  }
  ctx.restore();
}

// Ground symbols stay grounded while a boss jumps, distinguishing its landing position.
export function drawEnemyGround(ctx, enemy, time, options = {}) {
  const boss = enemy.kind === 'boss' || enemy.kind === 'mini';
  if (!boss && !enemy.fieldBoss) return false;
  const radius = Math.max(10, finite(enemy.radius, 24)) + 8;
  const color = enemy.fieldBoss ? '#f0ce79' : enemy.kind === 'boss' ? '#e9b9a0' : '#dacaa7';
  const alpha = enemy.dormant ? .38 : .8;
  ctx.save();
  ctx.globalAlpha *= alpha;
  ctx.beginPath();
  ctx.ellipse(0, 5, radius, radius * .48, 0, 0, TAU);
  ctx.lineWidth = 4;
  ctx.strokeStyle = '#293a328c';
  ctx.stroke();
  ctx.lineWidth = 1.6;
  ctx.strokeStyle = color;
  ctx.stroke();
  const count = enemy.fieldBoss ? 4 : enemy.kind === 'boss' ? 8 : 3;
  const rotation = options.reducedMotion || options.performanceMode ? 0 : finite(time) * .12;
  for (let i = 0; i < count; i++) {
    const angle = i * TAU / count + rotation;
    const x = Math.cos(angle) * (radius + 5), y = 5 + Math.sin(angle) * (radius + 5) * .48;
    ctx.beginPath();
    ctx.moveTo(x, y - 3);
    ctx.lineTo(x + 2.4, y);
    ctx.lineTo(x, y + 3);
    ctx.lineTo(x - 2.4, y);
    ctx.closePath();
    ctx.fillStyle = color;
    ctx.fill();
  }
  ctx.restore();
  return true;
}

function warningLabel(ctx, text, x, y) {
  ctx.font = '600 13px "Microsoft YaHei",sans-serif';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  const width = ctx.measureText(text).width + 22;
  ctx.fillStyle = '#2f302be8';
  ctx.fillRect(x - width / 2, y - 13, width, 26);
  ctx.fillStyle = '#ffedcf';
  ctx.fillText(text, x, y);
}

// Returns true only for handled warnings. Call before the legacy drawEffect branches.
// Radius remains the authoritative radius; the progress arc never replaces the boundary.
export function drawDangerTelegraph(ctx, effect, time, options = {}) {
  if (!['telegraph', 'slamWarning', 'waveWarning', 'shockwave'].includes(effect.kind)) return false;
  const x = finite(effect.x), y = finite(effect.y), r = Math.max(1, finite(effect.radius, 16));
  const progress = warningProgress(effect);
  const color = effect.poison ? '#dce8a2' : '#ffdfb3';
  ctx.save();
  ctx.lineCap = 'butt';
  if (effect.kind === 'shockwave') {
    // updateAreas tests radius +/- 46 (and sweeps the travelled interval).
    // Match that nominal band instead of the legacy 48-pixel-wide visual.
    ring(ctx, x, y, r, '#f1b47750', 92);
    ring(ctx, x, y, Math.max(0, r - 46), '#713f3199', 2);
    ring(ctx, x, y, r + 46, '#ffedca', 2.5);
    ring(ctx, x, y, r, '#ffdeb2', 3);
  } else if (Number.isFinite(effect.x2) && Number.isFinite(effect.y2)) {
    const x2 = effect.x2, y2 = effect.y2;
    const angle = Math.atan2(y2 - y, x2 - x), nx = Math.sin(angle) * r, ny = -Math.cos(angle) * r;
    ctx.beginPath();
    ctx.moveTo(x + nx, y + ny);
    ctx.lineTo(x2 + nx, y2 + ny);
    ctx.lineTo(x2 - nx, y2 - ny);
    ctx.lineTo(x - nx, y - ny);
    ctx.closePath();
    ctx.fillStyle = '#b14e3638';
    ctx.fill();
    ctx.strokeStyle = '#603b31';
    ctx.lineWidth = 3.5;
    ctx.stroke();
    ctx.strokeStyle = color;
    ctx.lineWidth = 1.4;
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.lineTo(x + (x2 - x) * progress, y + (y2 - y) * progress);
    ctx.strokeStyle = color;
    ctx.lineWidth = 3;
    ctx.stroke();
    ctx.save();
    ctx.translate(x2, y2);
    ctx.rotate(angle);
    ctx.beginPath();
    ctx.moveTo(-10, -5);
    ctx.lineTo(0, 0);
    ctx.lineTo(-10, 5);
    ctx.stroke();
    ctx.restore();
  } else {
    ctx.beginPath();
    ctx.arc(x, y, r, 0, TAU);
    ctx.fillStyle = effect.poison ? '#6f812b38' : '#b34d3533';
    ctx.fill();
    ring(ctx, x, y, r, '#603b31b8', 5);
    ring(ctx, x, y, r, color, 1.8);
    ring(ctx, x, y, Math.max(1, r - 5), color, 3, -Math.PI / 2, -Math.PI / 2 + TAU * progress);
    if (!options.performanceMode && r > 30) {
      ctx.setLineDash([5, 9]);
      ring(ctx, x, y, r * .72, '#ffdfb370', 1);
      ctx.setLineDash([]);
    }
    ctx.beginPath();
    ctx.moveTo(x - 5, y); ctx.lineTo(x + 5, y);
    ctx.moveTo(x, y - 5); ctx.lineTo(x, y + 5);
    ctx.strokeStyle = color;
    ctx.lineWidth = 2;
    ctx.stroke();
    if (effect.kind === 'slamWarning' || effect.kind === 'waveWarning') {
      const title = effect.kind === 'slamWarning' ? '下砸 · 离开圈内' : '冲击波 · 波纹到达时闪避';
      warningLabel(ctx, `${title}  ${Math.max(0, finite(effect.ttl)).toFixed(1)}s`, x, y - 28);
    }
  }
  ctx.restore();
  return true;
}

// Draw in world coordinates after static terrain; caller culls the camp off-screen.
export function drawCampAtmosphere(ctx, camp, time, options = {}) {
  const t = options.reducedMotion ? 0 : finite(time);
  const flame = 1 + Math.sin(t * 7) * .09 + Math.sin(t * 11.3) * .04;
  ctx.save();
  ctx.translate(camp.x, camp.y);
  if (!options.performanceMode) {
    const glow = ctx.createRadialGradient(0, 39, 8, 0, 39, 65);
    glow.addColorStop(0, '#ffdb9245');
    glow.addColorStop(.45, '#ebbb6c16');
    glow.addColorStop(1, '#ebbb6c00');
    oval(ctx, 0, 39, 65, 35, glow);
  }
  ctx.save();
  ctx.translate(0, 40);
  ctx.scale(1 / flame, flame);
  ctx.beginPath();
  ctx.moveTo(-9, 0);
  ctx.bezierCurveTo(-14, -13, -2, -19, -3, -34);
  ctx.bezierCurveTo(12, -22, 1, -18, 9, -11);
  ctx.bezierCurveTo(13, -6, 7, 1, 0, 1);
  ctx.closePath();
  ctx.fillStyle = '#efbb73';
  ctx.fill();
  oval(ctx, 0, -8, 4, 9, '#ffe5aa');
  ctx.restore();
  if (!options.reducedMotion && !options.performanceMode) {
    for (let i = 0; i < 4; i++) {
      const life = (t * .38 + i * .251) % 1;
      ctx.globalAlpha = (1 - life) * .65;
      oval(ctx, Math.sin(t * 1.3 + i * 2) * (3 + life * 8), 17 - life * 38, 1.1, 1.6, '#ffe3a7');
    }
  }
  ctx.restore();
}
