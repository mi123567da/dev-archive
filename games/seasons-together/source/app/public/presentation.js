// Presentation-only helpers. They never change simulation state or hitboxes.
import { obstaclesNear } from './collision.js';
import { heroActionArt, horizontalFacingScale } from './sprite-art.js';
const TAU = Math.PI * 2;
const finite = (value, fallback = 0) => Number.isFinite(value) ? value : fallback;
const clamp = (value, min = 0, max = 1) => Math.max(min, Math.min(max, finite(value)));
const CHARACTER_COLORS = { shade: '#d9c8ec', bloom: '#e8ddb0', gale: '#c3e9db', blade: '#f0b3a2' };
const HERO_ANIMATION_MS = { shadow_auto_attack: 440, shadow_fold_step: 650, blade_auto_attack: 440, blade_q: 650, gale_cast: 640, bloom_cast: 500 };

function heroAttackAnimation(player) {
  if (player.character === 'bloom' && player.attackSound === 'flower') return 'bloom_cast';
  if (player.character === 'shade' && player.attackSound === 'shadowOrb') return 'shadow_auto_attack';
  if (player.character === 'shade' && player.attackSound === 'ability-shade' && player.action === 'shade') return 'shadow_fold_step';
  if (player.character === 'blade' && player.attackSound === 'blade') return 'blade_auto_attack';
  if (player.character === 'blade' && player.attackSound === 'ability-blade' && player.action === 'blade') return 'blade_q';
  if (player.character === 'gale' && player.attackSound === 'bat') return 'gale_cast';
  return null;
}

const aimAngleOf = player => Math.atan2(finite(player.facingY), finite(player.facingX, 1));

// The renderer gets fresh snapshot objects, not a persistent player. Track the
// last horizontal side at snapshot ingestion only. Drawing twice, skipping a
// render frame or having two players with the same id in separate games is safe.
const facingHints = new WeakMap();
function rememberFacing(player, state, now) {
  let x = finite(player.facingX, 1), y = finite(player.facingY);
  // A blade hit briefly overwrites facing with the target direction. Feet
  // still follow the displacement recorded by that same server tick.
  if (player.moving && player.character === 'blade' && player.attackSound === 'blade'
      && player.attackSerial > state.attackSerial) {
    const dx = player.x - state.x, dy = player.y - state.y, distance = Math.hypot(dx, dy);
    if (distance > 0 && distance < 48) { x = dx / distance; y = dy / distance; }
  }
  state.x = player.x;
  state.y = player.y;
  const side = Math.abs(x) > .08 * Math.hypot(x, y) ? Math.sign(x) : state.side || 1;
  const running = player.moving && !(player.dashTime > 0);
  if (!running) state.turnedAt = undefined;
  else if (state.running && state.side !== side) state.turnedAt = now;
  state.side = side;
  state.running = running;
  facingHints.set(player, { side, x, y, turnedAt: state.turnedAt });
}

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
    let elapsed = now - state.startedAt;
    if (state.source === 'auto' && state.key === 'blade_auto_attack' && state.swingEnd < .3) {
      // The forward cut occupies 181–300 ms of the art. Keep up to 119 ms
      // for contact, at least 40% for the wind-up and the full 140 ms recovery.
      const end = state.swingEnd, contact = Math.max(end * .4, end - .119);
      if (elapsed < contact) elapsed *= .181 / contact;
      else if (elapsed < end) elapsed = .181 + (elapsed - contact) * .119 / (end - contact);
      else elapsed += .3 - end;
    }
    if (elapsed >= lifetime(state)) {
      state.key = null;
      state.source = null;
      return null;
    }
    return { key: state.key, elapsedMs: Math.max(0, Math.round(elapsed * 1000)), angle: state.angle, source: state.source };
  };
  // Advances the edge detectors from a snapshot, then reports the clip running now.
  const ingest = (player, time) => {
    if (!player?.id) return null;
    const now = finite(time);
    const castSerial = Number.isFinite(player.castSerial) ? player.castSerial : 0;
    const attackSerial = Number.isFinite(player.attackSerial) ? player.attackSerial : 0;
    let previous = players.get(player.id);
    if (!previous || attackSerial < previous.attackSerial || castSerial < previous.castSerial) {
      // First snapshot or a reset (respawn / resync): never replay a stale clip or turn.
      previous = { attackSerial, castSerial, key: null, startedAt: now, angle: null, source: null };
      players.set(player.id, previous);
      rememberFacing(player, previous, now);
      return null;
    }
    rememberFacing(player, previous, now);
    // Flower abilities only raise attackSerial. attackAngle is still the last
    // auto shot, so capture the facing on this edge and protect it like any Q.
    const flowerCast = player.character === 'bloom' && player.attackSound === 'ability-bloom'
      && attackSerial > previous.attackSerial && castSerial === previous.castSerial;
    if (castSerial > previous.castSerial || flowerCast) {
      previous.castSerial = castSerial;
      previous.attackSerial = attackSerial;
      const key = player.character==='bloom' ? 'bloom_cast' : player.castKey;
      if (HERO_ANIMATION_MS[key]) {
        previous.key = key;
        previous.startedAt = now;
        previous.angle = flowerCast ? aimAngleOf(player) : finite(player.castAngle, aimAngleOf(player));
        previous.source = 'cast';
      }
      return sample(player, now);
    }
    if (attackSerial > previous.attackSerial) {
      previous.attackSerial = attackSerial;
      const nextKey = heroAttackAnimation(player);
      const casting = previous.source === 'cast' && now - previous.startedAt < lifetime(previous);
      // Never clip a running ability animation with the auto-attack that shares its tick.
      // A new serial can swing to the other side before the previous clip ends.
      if (!casting && nextKey) {
        if (nextKey === 'blade_auto_attack') {
          // Finish the cut by 80% of the observed beat. Tempo can open at 200 ms.
          const gap = previous.lastSwing == null ? .375 : now - previous.lastSwing;
          const tempo = player.skills?.some(s => s.id === 'blade' && s.branch === 'tempo');
          previous.swingEnd = clamp(gap * .8, .08, tempo ? .16 : .3);
          previous.lastSwing = now;
        }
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
// 四位角色都有 hero_walk_* 的步行图：步态起伏统一由 pos.blend / pos.phase 驱动的
// 连续正弦给出，再用 GAIT_DAMP 压住幅度，避免和手绘脚步节奏打架（抽帧感）。
const GAIT_DAMP = .5;

export function comboStep(player) {
  const serial = Number.isFinite(player?.attackSerial) ? player.attackSerial : 0;
  return ((serial % 3) + 3) % 3;
}

// Ability cast in three beats: gather (crouch), release (stretch), settle.
// Returns gather / release in 0..1 and overall progress u.
export function castPhase(player) {
  // Blade also uses actionTime for a .35 s basic swing and a .18 s chase.
  if (!player?.action || !(finite(player.actionTime) > 0) || player.action === 'blade-chase'
      || (player.action === 'blade' && player.attackSound === 'blade')) return { u: 1, gather: 0, release: 0 };
  const u = 1 - clamp(player.actionTime / .65);
  const gather = u < .22 ? Math.sin(u / .22 * Math.PI / 2) : Math.max(0, 1 - (u - .22) / .16);
  const release = u < .22 ? 0 : Math.sin(clamp((u - .22) / .55) * Math.PI);
  return { u, gather, release };
}

export function heroPose(player, motion, time, { reducedMotion = false, hasActionFrame = false } = {}) {
  const blend = clamp(motion?.blend), phase = finite(motion?.phase), t = finite(time);
  const attack = clamp(player.attackPose / .18);
  const cast = castPhase(player), action = cast.u < 1 ? Math.sin(cast.u * Math.PI) : 0;
  const strike = Math.sin((1 - attack) * Math.PI) * (attack > 0 ? 1 : 0);
  const dash = player.dashTime > 0;
  if (reducedMotion) return { bob: 0, rotation: 0, scaleX: 1, scaleY: 1, recoil: 0, lean: 0, lift: 0, trail: false };
  const swing = COMBO_SWINGS[comboStep(player)];
  const breathWave = Math.sin(t * Math.PI * 2 / (BREATH_PERIOD[player.character] || 2.4));
  const breath = breathWave * .014 * (1 - blend) * (dash ? 0 : 1);
  // 步态相位由实际位移累计（pos.phase），因此起停连续、不会跳帧；静止时只留呼吸。
  // hasActionFrame 为真表示此刻贴的是手绘逐帧图，起伏与左右倾再压一档，让手绘脚步主导。
  const gait = Math.sin(phase * 2), sway = Math.sin(phase);
  const damp = hasActionFrame ? GAIT_DAMP : 1;
  const poseDamp = hasActionFrame ? .5 : 1;
  const gaitBob = (gait * 1.05 - 1.05) * blend, idleBob = breathWave * .5 * (1 - blend);
  const gaitTilt = sway * .017 * blend * (dash ? .4 : 1);
  const lift = player.character === 'bloom' ? -action * (5.5 - 4 * blend) : 0;
  return {
    bob: gaitBob * damp + idleBob,
    rotation: gaitTilt * damp + breathWave * .004 + (strike * swing.tilt - action * .035) * poseDamp,
    scaleX: 1 + (strike * swing.stretch + cast.gather * .05 - cast.release * .02) * poseDamp + (dash ? .14 : 0) - breath * .5 - gait * .004 * blend * damp,
    scaleY: 1 - (strike * swing.squash + cast.gather * .07 - cast.release * .05) * poseDamp + gait * .009 * blend * damp - (dash ? .09 : 0) + breath,
    recoil: strike ? -strike * swing.recoil * poseDamp : 0,
    // Forward lean while running and dashing; drawHeroSprite orients it to the art's facing.
    lean: blend * .04 * Math.abs(finite(player.facingX, 1)) + (dash ? .1 : 0),
    lift,
    trail: dash || player.action === 'shade',
  };
}

// flow12 sole centres (source px at y=237..242), and coat overlap for moving casts.
const strideArt = {
  blade: [[174,116,67,180,116,71], 'L256 162 L158 168 L142 164 L136 186 L119 184 L120 159 L91 176 L74 201 L0 201 Z'],
  bloom: [[168,116,71,170,120,72], 'L256 184 L151 181 L145 170 L129 176 L115 169 L105 172 L0 193 Z'],
  gale:  [[168,114,60,168,107,67], 'L256 204 L174 204 L142 212 L122 222 L101 205 L92 202 L83 222 L0 222 Z'],
  shade: [[175,123,64,182,118,66], 'L256 211 L161 204 L158 181 L141 192 L130 166 L121 181 L103 169 L92 186 L0 213 Z'],
};

// Frames 1 and 4 are the compact passing poses in the two half-cycles.
const passingMs = cycle => cycle < .5 ? 80 : 320;

function drawStride(ctx, frame, player, motion, pose, scale, facing, angle, reach, options) {
  const spec = strideArt[player.character];
  if (!spec || options.reducedMotion || player.dashTime > 0 || !Number.isFinite(motion?.phase)
      || !frame.image.src?.includes('/flow12/') || !(motion.blend > .05)) return false;
  const cycle = motion.phase / TAU % 1, step = cycle * 2 % 1;
  const casting = frame.image.src.includes('/attack');
  if (casting && !player.moving) return false;
  const legs = casting ? heroActionArt('hero_walk_' + player.character, reach < .4 ? passingMs(cycle) : cycle * 480) : frame;
  if (!legs?.image || legs.crop[2] !== 256 || legs.anchor.y !== 242) return false;
  // Read the actual donor frame in case the requested walk frame was missing.
  const index = /[/]walk([0-5])[.]png/.exec(legs.image.src)?.[1];
  if (index == null) return false;
  // Split below loose sleeves and hair, with a little overlap beneath the hem.
  let hip = 157;
  if (player.character === 'bloom') hip = casting ? 174 : 169;
  if (player.character === 'gale') hip = casting ? 181 : 164;
  const span = (242 - hip) * scale;
  const hint = facingHints.get(player);
  const side = (hint?.side ?? (player.facingX < 0 ? -1 : 1)) * (facing < 0 ? -1 : 1);
  const x = hint?.x ?? finite(player.facingX, 1), y = hint?.y ?? finite(player.facingY);
  const length = Math.hypot(x, y) || 1, depth = y / length;
  // MotionWorld advances 85 px per cycle. Project the planted foot along
  // travel, foreshortening depth for the side-on art. Stagger the two feet
  // across the centre line rather than swinging 45 px across a vertical run.
  const travel = (18 - step * 42.5) * reach;
  const lateral = (cycle < .5 ? -3 : 3) * Math.abs(depth);
  const targetX = side * (travel * Math.abs(x) / length + lateral) - pose.recoil;
  const targetY = travel * depth * .2 - pose.bob - (pose.lift || 0);
  // Undo the torso transform, including recoil when firing backwards.
  const sin = Math.sin(angle), cos = Math.cos(angle);
  const width = 1 - .25 * depth * depth;
  const offset = (spec[0][index] - 128) * scale * width;
  const dx = side * (targetX * cos + targetY * sin) / pose.scaleX - offset;
  const dy = (targetY * cos - targetX * sin) / pose.scaleY;
  ctx.save();
  ctx.scale(side, 1);
  ctx.translate(0, -span);
  ctx.transform(width, 0, dx / span, 1 + dy / span, 0, 0);
  if (casting && player.character === 'gale') {
    // The white tail of the running coat is on the opposite side when
    // backpedalling. Keep the boot underneath, including the raised heel.
    const edge = index === '3' ? 'M0 186' : index === '0' ? 'M0 202 L55 200 L82 185' : 'M0 219 L64 204 L84 184';
    ctx.translate(-128 * scale, -hip * scale);
    ctx.scale(scale, scale);
    ctx.clip(new Path2D(edge + ' H256 V256 H0 Z'));
    ctx.drawImage(legs.image, 0, hip, 256, 256 - hip, 0, hip, 256, 256 - hip);
  } else {
    ctx.drawImage(legs.image, 0, hip, 256, 256 - hip, -128 * scale, 0, 256 * scale, (256 - hip) * scale);
  }
  ctx.restore();
  // Follow the garment hem so bows, blades and coats survive the split.
  if (casting) {
    ctx.save();
    ctx.translate(-128 * scale, -242 * scale);
    ctx.scale(scale, scale);
    ctx.clip(new Path2D('M0 0 H256 ' + spec[1]));
    ctx.drawImage(frame.image, 0, 0, 256, 256, 0, 0, 256, 256);
    ctx.restore();
    return true;
  }
  const cut = hip + 2, clipShadow = ctx.shadowBlur > 0;
  // The canvas shadow of a cropped torso otherwise draws a dark line across
  // the waist. Clip the shadow and the image together on the full-quality path.
  if (clipShadow) {
    ctx.save();
    ctx.beginPath();
    ctx.rect(-128 * scale, -242 * scale, 256 * scale, cut * scale);
    ctx.clip();
  }
  ctx.drawImage(frame.image, 0, 0, 256, cut, -128 * scale, -242 * scale, 256 * scale, cut * scale);
  if (clipShadow) ctx.restore();
  return true;
}

// Call with the context translated to the player's ground position, before flipping.
// The image/crop can also refer to a small pre-rasterized sprite supplied by the caller.
export function drawHeroSprite(ctx, image, crop, player, motion, time, options = {}) {
  if (!image || !crop || crop[2] <= 0 || crop[3] <= 0) return;
  const hint = facingHints.get(player);
  const turn = hint?.turnedAt == null || options.reducedMotion ? 1 : clamp((finite(time) - hint.turnedAt) / .1);
  const stopping = player.moving === false && !(player.dashTime > 0);
  const reach = stopping ? clamp((motion?.blend - .35) / .65) : turn;
  let actionFrame = options.actionFrame;
  if (actionFrame?.image?.src?.includes('/flow12/') && actionFrame.image.src.includes('/walk')) {
    // Ease through a compact mid-step instead of freezing a fully extended
    // stride until MotionWorld's exponential blend falls all the way to .05.
    if (stopping && (motion?.blend <= .35 || options.reducedMotion)) actionFrame = null;
    else if (!options.reducedMotion && (stopping || turn < .4)) {
      const cycle = finite(motion?.phase) / TAU % 1;
      actionFrame = heroActionArt('hero_walk_' + player.character, passingMs(cycle)) || actionFrame;
    }
  }
  // Same continuous gait source as the caller's heroPose(): only damp it when a hand-drawn
  // walk/attack frame is actually on screen, otherwise the name tag and the sprite would drift.
  const pose = options.pose || heroPose(player, motion, time, { ...options, hasActionFrame: options.hasActionFrame ?? !!options.actionFrame?.image });
  const height = 82, width = crop[2] / crop[3] * height;
  const facingX = hint?.side ?? finite(player.facingX, 1);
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
  const trailFade = player.dashTime > 0 ? 1 : clamp(1 - cast.u / .55);
  if (pose.trail && trailFade > 0) {
    const count = options.performanceMode ? 1 : 4;
    for (let i = count; i > 0; i--) {
      ctx.save();
      ctx.globalAlpha *= (.34 - i * .07) * trailFade;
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
  const backpedal = !(player.dashTime > 0) && (bodyFacingX < 0) !== (facingX < 0);
  const lean = finite(pose.lean) * (backpedal ? -.5 : 1) * reach;
  const angle = pose.rotation + lean * (sourceFacing === 'left' ? -1 : 1);
  ctx.rotate(angle);
  ctx.scale(pose.scaleX, pose.scaleY);
  if (actionFrame?.image && actionFrame.crop && actionFrame.anchor) {
    const scale = height / Math.max(1, finite(actionFrame.height, 82));
    const ax = finite(actionFrame.anchor.x, 64), ay = finite(actionFrame.anchor.y, 112);
    if (!drawStride(ctx, actionFrame, player, motion, pose, scale, bodyFacingX, angle, reach, options)) {
      ctx.drawImage(actionFrame.image, ...actionFrame.crop, -ax * scale, -ay * scale, actionFrame.crop[2] * scale, actionFrame.crop[3] * scale);
    }
  } else ctx.drawImage(image, ...crop, -width / 2, -height, width, height);
  ctx.restore();
  if (cast.u < 1 && !options.performanceMode) {
    const t = options.reducedMotion ? 0 : finite(time);
    const alpha = clamp(player.actionTime / .65);
    ctx.globalAlpha *= (.25 + alpha * .35) * clamp(alpha * 5);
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

const dangerKinds = new Set(['chargeRoute', 'telegraph', 'slamWarning', 'waveWarning', 'shockwave', 'laserBeam', 'poisonPool']);
export const isDanger = e => dangerKinds.has(e.kind);

// The contour is for the player's foot point. updateAreas expands different
// attacks by 16 or 22 units; the wave sweeps the entire last simulation step.
export function dangerShape(e) {
  const r = Math.max(0, finite(e.radius));
  if (e.kind === 'shockwave') return { inner: Math.max(0, finite(e.sweepFrom, r) - 46), outer: r + 46 };
  if (e.kind === 'waveWarning') return { outer: 46 }; // origin, never a safe range
  if (Number.isFinite(e.x2) && Number.isFinite(e.y2)) {
    const laser = e.attack === 'laser' || e.kind === 'laserBeam';
    return { line: true, laser, outer: r + (laser ? 22 : e.attack === 'charge' ? 16 : 0) };
  }
  const fullBody = e.kind === 'slamWarning' || e.kind === 'poisonPool' || e.attack === 'poison';
  return { outer: r + (fullBody ? 22 : 16) };
}

// The beam's hit test also requires clear sight from the cast origin. Cut each
// trunk/rock and its shadow out of the capsule, using the collision grid.
function clipBeam(ctx, e, length) {
  const reach = length + e.radius + 64;
  for (const o of obstaclesNear((e.x + e.x2) / 2, (e.y + e.y2) / 2, length / 2 + 100)) {
    const dx = o.x - e.x, dy = o.y - e.y, d = Math.hypot(dx, dy), r = o.projectileRadius + e.radius;
    if (d > reach + r) continue;
    if (d < r) return false;
    const a = Math.atan2(dy, dx), half = Math.asin(r / d);
    const shadow = new Path2D();
    shadow.rect(e.x - reach, e.y - reach, 2 * reach, 2 * reach);
    shadow.moveTo(e.x + reach * Math.cos(a - half), e.y + reach * Math.sin(a - half));
    shadow.arc(e.x, e.y, reach, a - half, a + half);
    shadow.arc(o.x, o.y, r, a + Math.PI/2 + half, a + 3*Math.PI/2 - half);
    shadow.closePath();
    ctx.clip(shadow, 'evenodd');
  }
  return true;
}

const edgeInk = '#481729', hotEdge = '#ff6049', lightEdge = '#fff0bd';
function outline(ctx, progress, fill) {
  ctx.fillStyle = fill;
  ctx.fill('evenodd');
  ctx.strokeStyle = edgeInk;
  ctx.lineWidth = 6;
  ctx.stroke();
  ctx.strokeStyle = progress > .78 ? '#ff9160' : hotEdge;
  ctx.lineWidth = 3.4;
  ctx.stroke();
}
function teeth(ctx, x, y, radius, count) {
  ctx.save();
  ctx.translate(x, y);
  ctx.beginPath();
  for (let i = 0; i < count; i++) {
    ctx.rotate(TAU / count);
    ctx.moveTo(-5, -radius + 1);
    ctx.lineTo(0, -radius + 10);
    ctx.lineTo(5, -radius + 1);
    ctx.closePath();
  }
  ctx.fillStyle = lightEdge;
  ctx.fill();
  ctx.strokeStyle = edgeInk;
  ctx.lineWidth = 1.6;
  ctx.stroke();
  ctx.restore();
}

// A curved charge follows the terrain projection sent by the server.
// Composite the outline on a separate surface to avoid dark overlapping
// circles at bends. Never erase the underlying map or other warnings.
let routeCanvas;
function drawChargePath(ctx, e, radius, progress, fill) {
  const path = e.chargePath;
  const xs = path.map(p=>p[0]), ys = path.map(p=>p[1]), pad = Math.ceil(radius + 5);
  const x = Math.floor(Math.min(...xs))-pad, y = Math.floor(Math.min(...ys))-pad;
  const w = Math.ceil(Math.max(...xs))-x+pad, h = Math.ceil(Math.max(...ys))-y+pad;
  if (!(w>0 && h>0 && w<=1024 && h<=1024)) return false;
  routeCanvas ??= document.createElement('canvas');
  if (routeCanvas.width < w) routeCanvas.width = w;
  if (routeCanvas.height < h) routeCanvas.height = h;
  const layer = routeCanvas.getContext('2d');
  layer.clearRect(0,0,w,h);
  layer.save();
  layer.translate(-x,-y);layer.lineJoin=layer.lineCap='round';
  layer.beginPath();
  for (const [px,py] of path) layer.lineTo(px,py);
  function stroke(width,color) {
    layer.lineWidth=width;layer.strokeStyle=color;layer.stroke();
  }
  stroke(2*radius+6,edgeInk);
  stroke(2*radius+3,progress>.78?'#ff9160':hotEdge);
  stroke(2*radius-3,edgeInk);
  layer.globalCompositeOperation='destination-out';
  stroke(2*radius-6,'black');
  layer.globalCompositeOperation='source-over';
  stroke(2*radius-6,fill);
  stroke(5,edgeInk);stroke(2.5,hotEdge);
  const a=path.at(-2),b=path.at(-1);
  layer.translate(b[0],b[1]);
  layer.rotate(Math.atan2(b[1]-a[1],b[0]-a[0]));
  layer.beginPath();layer.moveTo(-14,-8);layer.lineTo(0,0);layer.lineTo(-14,8);
  stroke(6,edgeInk);stroke(3,lightEdge);
  layer.restore();
  ctx.drawImage(routeCanvas,0,0,w,h,x,y,w,h);
  return true;
}

// A second cast at the same spot must not paint over the first one's hot
// rim. Keep every layer and leave all other warning positions unchanged.
export function queueDanger(layers, e) {
  if (e.attack === 'blast') {
    for (let i = 0; i < layers.length; i++) {
      const a = layers[i];
      if (a.attack === 'blast' && a.x === e.x && a.y === e.y && a.radius === e.radius && a.ttl < e.ttl) {
        layers[i] = e;
        e = a;
      }
    }
  }
  layers.push(e);
}

export function drawDangerTelegraph(ctx, e, time, options = {}) {
  if (!isDanger(e)) return false;
  const { x, y } = e, { inner, outer: r, line, laser } = dangerShape(e);
  const active = e.kind === 'chargeRoute' || e.kind === 'laserBeam' || e.kind === 'poisonPool' || e.kind === 'shockwave';
  const progress = active ? 1 : warningProgress(e);
  const fill = e.kind === 'poisonPool' ? '#abc84060' : active ? '#f0433b55' : '#d52c3c30';
  if (e.attack === 'charge' && e.chargePath?.length > 2 && drawChargePath(ctx,e,r,progress,fill)) return true;
  ctx.save();
  ctx.lineJoin = 'round';
  if (line) {
    const length = Math.hypot(e.x2 - x, e.y2 - y);
    if (laser && !clipBeam(ctx, e, length)) { ctx.restore(); return true; }
    ctx.translate(x, y);
    ctx.rotate(Math.atan2(e.y2 - y, e.x2 - x));
    if (laser || e.attack === 'charge') {
      ctx.beginPath();
      ctx.roundRect(-r, -r, length + r * 2, r * 2, r);
      outline(ctx, progress, fill);
    }
    if (length < 1) { ctx.restore(); return true; }
    // Salvos are directions of fire; an arrow does not imply a solid hitbox.
    const angles = e.attack === 'volley' ? [-.2, 0, .2] : e.double ? [0, .09] : [0];
    for (const a of angles) {
      ctx.save();
      ctx.rotate(a);
      ctx.beginPath();
      ctx.moveTo(0, 0); ctx.lineTo(length, 0);
      ctx.moveTo(length - 12, -7); ctx.lineTo(length, 0); ctx.lineTo(length - 12, 7);
      ctx.strokeStyle = edgeInk; ctx.lineWidth = active ? 8 : 5; ctx.stroke();
      ctx.strokeStyle = hotEdge; ctx.lineWidth = active ? 6 : 3; ctx.stroke();
      ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(length * progress, 0);
      ctx.strokeStyle = lightEdge; ctx.lineWidth = 2; ctx.stroke();
      ctx.restore();
    }
  } else {
    ctx.beginPath();
    ctx.arc(x, y, r, 0, TAU);
    if (inner > 0) { ctx.moveTo(x + inner, y); ctx.arc(x, y, inner, 0, TAU, true); }
    outline(ctx, progress, fill);
    if (!active) ring(ctx, x, y, r - 3, lightEdge, 2, -Math.PI / 2, TAU * progress - Math.PI / 2);
    teeth(ctx, x, y, r, r > 120 ? 8 : 6);
    if (e.kind === 'waveWarning') {
      // The boss covers the launch point. Open chevrons indicate outward
      // travel beyond its silhouette without implying a stationary safe edge.
      ctx.save();
      ctx.translate(x, y);
      const reach = 106 + (options.reducedMotion ? 0 : 14 * progress);
      ctx.beginPath();
      for (let i = 0; i < 6; i++) {
        ctx.rotate(TAU / 6);
        for (const d of [reach, reach + 10]) {
          ctx.moveTo(d - 7, -9); ctx.lineTo(d, 0); ctx.lineTo(d - 7, 9);
        }
      }
      ctx.strokeStyle = edgeInk; ctx.lineWidth = 6; ctx.stroke();
      ctx.strokeStyle = '#ff835d'; ctx.lineWidth = 3; ctx.stroke();
      ctx.restore();
    }
    if (e.kind === 'poisonPool') {
      for (let i = 0; i < 5; i++) {
        const a = i * TAU/5 + (options.reducedMotion ? 0 : time * .4);
        ring(ctx, x + Math.cos(a)*r*.6, y + Math.sin(a)*r*.6, 4, '#d9ed76', 2);
      }
    }
  }
  ctx.restore();
  return true;
}

const warningNames = { bossSlam: '下砸', bossWave: '冲击波 · 闪避', charge: '冲锋', poison: '毒池',
  venomDeath: '毒爆', fuse: '自爆', snare: '缠绕', laser: '激光', volley: '齐射', snipe: '狙击', leap: '扑击' };

// One countdown for the imminent cast. Try alternate points on its edge
// instead of printing a label across a nameplate, a face or a HUD control.
export function drawDangerTimer(ctx, e, free, shots = [], previous = null) {
  const { outer: r, line } = dangerShape(e);
  const title = (warningNames[e.attack] || '爆裂') + '  ' + (Math.max(1, Math.ceil(e.ttl * 10 - 1e-8)) / 10).toFixed(1) + 's';
  ctx.save();
  ctx.font = '700 14px "Microsoft YaHei",sans-serif';
  ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
  const w = Math.ceil(ctx.measureText(title).width / 2) + 18;
  const offset = e.kind === 'waveWarning' ? 70 : 0;
  const prior = previous?.id === e.id ? previous?.slot ?? -1 : -1;
  const ahead = Math.min(.3, e.ttl);
  let best = null;
  for (let i = -1; i < 48; i++) {
    const n = i === -1 ? prior : i;
    if (n < 0 || (i >= 0 && i === prior)) continue;
    // Search the rim first, then offset in two steps around the HUD and actors.
    const step = n % 16, margin = Math.floor(n / 16) * 38;
    const a = (step % 2 ? 1 : -1) * Math.ceil(step / 2) * TAU / 16;
    const f = .5 + (step % 2 ? 1 : -1) * Math.ceil(step / 2) * .06;
    const x = line ? e.x + (e.x2 - e.x) * f : e.x + Math.sin(a) * (r + w + offset + margin);
    const y = line ? e.y + (e.y2 - e.y) * f + (n < 16 ? -1 : 1) * (r + 18 + margin)
      : e.y + Math.cos(a) * (r + 19 + offset + margin);
    if (!free(x, y, w, 14)) continue;
    // Keep a readable slot until a live shot actually crosses it. For a new
    // slot prefer a clear approach, but never drop a countdown in a barrage.
    let score = 2;
    for (const p of shots) {
      const dx = x - p.x, dy = y - p.y, pad = (p.radius || 4) + 1;
      if (Math.abs(dx) < w + pad && Math.abs(dy) < 14 + pad) { score = 0; break; }
      const vx = (p.vx || 0) * ahead / 2, vy = (p.vy || 0) * ahead / 2;
      if (Math.abs(dx - vx) < w + pad + Math.abs(vx) &&
          Math.abs(dy - vy) < 14 + pad + Math.abs(vy)) score = 1;
    }
    if (!best || score > best.score) best = { id: e.id, slot: n, x, y, w, h: 14, score };
    if (score === 2 || (n === prior && score > 0)) break;
  }
  if (best) {
    const { x, y } = best;
    ctx.beginPath(); ctx.roundRect(x - w, y - 13, 2*w, 26, 6);
    ctx.fillStyle = '#411626f5'; ctx.fill();
    ctx.strokeStyle = '#ff946d'; ctx.lineWidth = 1.5; ctx.stroke();
    ctx.fillStyle = '#ff8466'; ctx.fillText('!', x - w + 12, y + .5);
    ctx.fillStyle = '#fff2ce'; ctx.fillText(title, x + 6, y + .5);
  }
  ctx.restore();
  return best;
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
