// Presentation-only helpers. They never change simulation state or hitboxes.
import { horizontalFacingScale } from './sprite-art.js';
const TAU = Math.PI * 2;
const finite = (value, fallback = 0) => Number.isFinite(value) ? value : fallback;
const clamp = (value, min = 0, max = 1) => Math.max(min, Math.min(max, finite(value)));
const CHARACTER_COLORS = { shade: '#d9c8ec', bloom: '#e8ddb0', gale: '#c3e9db' };
const HERO_ANIMATION_MS = { shadow_auto_attack: 440, shadow_fold_step: 650, blade_auto_attack: 440, blade_q: 650 };

function heroAttackAnimation(player) {
  if (player.character === 'shade' && player.attackSound === 'shadowOrb') return 'shadow_auto_attack';
  if (player.character === 'shade' && player.attackSound === 'ability-shade' && player.action === 'shade') return 'shadow_fold_step';
  if (player.character === 'blade' && player.attackSound === 'blade') return 'blade_auto_attack';
  if (player.character === 'blade' && player.attackSound === 'ability-blade' && player.action === 'blade') return 'blade_q';
  return null;
}

// Detects authoritative server attackSerial edges once per player. It is visual-only:
// missing clips and unrecognized attacks simply return null and keep the base sprite.
export function createHeroAnimationState() {
  const players = new Map();
  const update = (player, time) => {
    if (!player?.id) return null;
    const serial = Number.isFinite(player.attackSerial) ? player.attackSerial : 0;
    const now = Number.isFinite(time) ? time : 0;
    let previous = players.get(player.id);
    if (!previous) {
      players.set(player.id, { serial, key: null, startedAt: now });
      return null;
    }
    if (serial < previous.serial) {
      previous = { serial, key: null, startedAt: now };
      players.set(player.id, previous);
      return null;
    }
    if (serial > previous.serial) {
      const nextKey = heroAttackAnimation(player);
      const activeDuration = HERO_ANIMATION_MS[previous.key] || 0;
      const stillPlayingSameClip = nextKey && nextKey === previous.key && (now - previous.startedAt) * 1000 < activeDuration;
      previous.serial = serial;
      if (!stillPlayingSameClip) {
        previous.key = nextKey;
        previous.startedAt = now;
      }
    }
    return previous.key ? { key: previous.key, elapsedMs: Math.max(0, Math.round((now - previous.startedAt) * 1000)) } : null;
  };
  update.retain = ids => {
    const keep = new Set(ids);
    for (const id of players.keys()) if (!keep.has(id)) players.delete(id);
  };
  return update;
}

// Only the normal, authoritative blade attack has a standalone slash layer.
// Ability effects keep their existing presentation and are not inferred here.
export function heroAttackFxKey(animation) {
  return animation?.key === 'blade_auto_attack' ? 'blade_auto_attack_fx' : null;
}

// Dash time is authoritative in snapshots; the positive edge reliably starts
// one local visual clip per server dash, including for remote players.
export function createHeroDashAnimationState() {
  const players = new Map();
  const update = (player, time) => {
    if (!player?.id) return null;
    const dashTime = finite(player.dashTime);
    const now = finite(time);
    const previous = players.get(player.id);
    if (!previous) {
      const key = dashTime > 0 && player.character === 'shade' ? 'shadow_blink_afterimage' : null;
      players.set(player.id, { active: dashTime > 0, key, startedAt: now });
      return key ? { key, elapsedMs: 0 } : null;
    }
    const active = dashTime > 0;
    if (!previous.active && active && player.character === 'shade') {
      previous.key = 'shadow_blink_afterimage';
      previous.startedAt = now;
    }
    previous.active = active;
    if (!previous.key) return null;
    const elapsedMs = Math.max(0, Math.round((now - previous.startedAt) * 1000));
    if (elapsedMs >= 300) { previous.key = null; return null; }
    return { key: previous.key, elapsedMs };
  };
  update.retain = ids => {
    const keep = new Set(ids);
    for (const id of players.keys()) if (!keep.has(id)) players.delete(id);
  };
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
export function heroPose(player, motion, time, { reducedMotion = false } = {}) {
  const blend = clamp(motion?.blend), phase = finite(motion?.phase), t = finite(time);
  const attack = clamp(player.attackPose / .18);
  const action = player.action ? Math.sin(clamp(player.actionTime / .65) * Math.PI) : 0;
  const strike = Math.sin((1 - attack) * Math.PI) * (attack > 0 ? 1 : 0);
  const dash = player.dashTime > 0;
  if (reducedMotion) return { bob: 0, rotation: 0, scaleX: 1, scaleY: 1, recoil: 0, trail: false };
  const frame = Math.floor((t * (blend > .1 ? 8 : 2.5) + finite(player.x) * .01) % 4);
  const frameBob = [0, -1.8, 0, -.8][frame], frameTilt = [-.012, .014, .012, -.01][frame];
  return {
    bob: frameBob * blend + Math.sin(t * 2) * .65 * (1 - blend),
    rotation: frameTilt * blend - strike * .075 - action * .035,
    scaleX: 1 + strike * .045 + (dash ? .055 : 0),
    scaleY: 1 - strike * .026 + Math.sin(phase * 2) * .009 * blend - (dash ? .025 : 0),
    recoil: strike ? -strike * 2.1 : 0,
    trail: dash || player.action === 'shade',
  };
}

// Call with the context translated to the player's ground position, before flipping.
// The image/crop can also refer to a small pre-rasterized sprite supplied by the caller.
export function drawHeroSprite(ctx, image, crop, player, motion, time, options = {}) {
  if (!image || !crop || crop[2] <= 0 || crop[3] <= 0) return;
  const pose = heroPose(player, motion, time, options);
  const height = 82, width = crop[2] / crop[3] * height;
  const facingX = finite(player.facingX, 1);
  const baseFacing = options.artFacing || 'left';
  const baseFlip = horizontalFacingScale(facingX, baseFacing);
  const fx = finite(player.facingX, 1), fy = finite(player.facingY);
  const length = Math.hypot(fx, fy) || 1;
  const color = CHARACTER_COLORS[player.character] || CHARACTER_COLORS.shade;
  ctx.save();
  ctx.translate(0, pose.bob + 11);
  if (pose.trail) {
    const count = options.performanceMode ? 1 : 3;
    for (let i = count; i > 0; i--) {
      ctx.save();
      ctx.globalAlpha *= .16 - i * .025;
      ctx.translate(-fx / length * i * 12, -fy / length * i * 12);
      ctx.scale(baseFlip, 1);
      ctx.drawImage(image, ...crop, -width / 2, -height, width, height);
      ctx.restore();
    }
  }
  ctx.save();
  const sourceFacing = options.actionFrame?.facing || baseFacing;
  ctx.scale(horizontalFacingScale(facingX, sourceFacing), 1);
  ctx.translate(pose.recoil, 0);
  ctx.rotate(pose.rotation);
  ctx.scale(pose.scaleX, pose.scaleY);
  const actionFrame = options.actionFrame;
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
