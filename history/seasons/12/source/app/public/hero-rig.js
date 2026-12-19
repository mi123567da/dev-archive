// Fully procedural skeletal animation for the four heroes.
// Replaces the texture-frame pipeline (heroArt / heroActionArt) with a
// code-driven rig: pelvis -> torso -> head, two-bone IK legs and arms, walk
// cycle driven by the movement phase, attack swings driven by attackPose,
// skill casts driven by actionTime. Zero textures, zero frame reads.

const TAU = Math.PI * 2;
const clamp = (v, a = 0, b = 1) => v < a ? a : v > b ? b : v;
const lerp = (a, b, t) => a + (b - a) * t;
const easeOut = t => 1 - (1 - t) * (1 - t);

// Per-character rig palette and silhouette flags.
const RIG = {
  shade: { cloak:'#4a4152', cloakDark:'#352f3e', accent:'#d9c8ec', skin:'#f2e6d8', hood:true,  weapon:'bow' },
  bloom: { robe:'#efe6cf', robeDark:'#d9cba6', accent:'#e8ddb0', skin:'#f6e9d9', skirt:true, weapon:'staff', flower:'#d8a7b8' },
  gale:  { robe:'#cfe4d2', robeDark:'#a9c6b2', accent:'#c3e9db', skin:'#f2e6d8', skirt:true, scarf:true, weapon:'palm' },
  blade: { gi:'#3f3a34',   giDark:'#2b2722',   accent:'#f0b3a2', skin:'#f2e6d8', weapon:'katana', sash:'#a8453c' },
};

// Skill cast curve - mirrors presentation.js castPhase (gather then release).
function castPhaseOf(actionTime){
  const u = 1 - clamp(actionTime / .65);
  const gather = u < .22 ? Math.sin(u / .22 * Math.PI * .5) : Math.cos((u - .22) / .78 * Math.PI * .5);
  const release = Math.sin(clamp((u - .22) / .55) * Math.PI);
  return { gather, release };
}

// Two-bone IK: returns joint position for a chain hip -> knee -> foot.
function solve2(ax, ay, bx, by, l1, l2, bend){
  const dx = bx - ax, dy = by - ay;
  let d = Math.hypot(dx, dy);
  d = clamp(d, Math.abs(l1 - l2) + .01, l1 + l2 - .01);
  const a = Math.acos(clamp((l1 * l1 + d * d - l2 * l2) / (2 * l1 * d), -1, 1));
  const base = Math.atan2(dy, dx);
  const ang = base + a * bend;
  return { x: ax + Math.cos(ang) * l1, y: ay + Math.sin(ang) * l1 };
}

function limb(ctx, x1, y1, x2, y2, w, color){
  ctx.strokeStyle = color; ctx.lineWidth = w; ctx.lineCap = 'round';
  ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke();
}

// Local ellipse helper - the global circle/ellipse/line primitives live in
// app.js's module scope and are not importable from here.
function ellipse(ctx, x, y, rx, ry, fill){
  ctx.fillStyle = fill;
  ctx.beginPath(); ctx.ellipse(x, y, rx, ry, 0, 0, TAU); ctx.fill();
}

// Simple afterimage silhouette used for dash / cast trail ghosts.
function silhouette(ctx, c, dx, dy){
  ctx.save(); ctx.translate(dx, dy);
  ctx.fillStyle = c.accent;
  ctx.beginPath();
  ctx.moveTo(-6, -36); ctx.quadraticCurveTo(-9, -24, -6, -12); ctx.lineTo(6, -12);
  ctx.quadraticCurveTo(9, -24, 6, -36); ctx.closePath(); ctx.fill();
  ctx.beginPath(); ctx.arc(1, -46, 8, 0, TAU); ctx.fill();
  ctx.restore();
}

function drawHeroRig(ctx, player, motion, time, opts = {}){
  const c = RIG[player.character] || RIG.gale;
  const pose = opts.pose || { bob:0, rotation:0, scaleX:1, scaleY:1, recoil:0, lean:0, trail:false };
  const reduced = opts.reducedMotion, perf = opts.performanceMode;
  const facing = Number.isFinite(player.facingX) && player.facingX < 0 ? -1 : 1;
  const blend = clamp(motion?.blend), phase = motion?.phase || 0;
  const moving = blend > .05;

  // Combat state
  const attackQ = clamp((player.attackPose || 0) / .18);          // 1 = strike start
  const progress = 1 - attackQ;                                   // 0 = strike start … 1 = recover
  const combo = (player.attackSerial || 0) % 3;
  const casting = player.action && player.actionTime > 0 && player.actionTime < .65;
  const cast = casting ? castPhaseOf(player.actionTime) : null;
  const attacking = attackQ > .02;

  ctx.save();
  ctx.translate(0, pose.bob + 11);
  ctx.rotate((pose.rotation + pose.lean) * facing);
  ctx.scale(pose.scaleX, pose.scaleY);
  ctx.translate(-pose.recoil * facing, 0);

  // Dash / cast afterimages behind the body.
  if (pose.trail && !reduced && !perf){
    for (let i = 0; i < 2; i++){
      ctx.globalAlpha = .18 - i * .06;
      silhouette(ctx, c, -facing * (7 + i * 7), i * 1.5);
    }
    ctx.globalAlpha = 1;
  }

  // ---- walk cycle targets ----
  const swing = Math.sin(phase) * blend;
  const liftA = Math.max(0, Math.sin(phase)) * 4 * blend;
  const liftB = Math.max(0, Math.sin(phase + Math.PI)) * 4 * blend;
  const idleSway = Math.sin(time * 2) * 1.2;

  const hipY = -13;
  const footA = { x: swing * 9,              y: 11 - liftA };
  const footB = { x: -swing * 9,             y: 11 - liftB };
  const hipA = { x: -3, y: hipY }, hipB = { x: 3, y: hipY };

  // ---- arm targets ----
  let handA = { x: -7 - idleSway, y: -21 };   // back arm
  let handB = { x: 7 + idleSway,  y: -21 };   // front arm
  if (moving && !attacking && !casting){
    handA = { x: -swing * 7 - 1, y: -22 + liftA * .4 };
    handB = { x: swing * 7 + 1,  y: -22 + liftB * .4 };
  }
  if (casting){
    const raise = cast.gather * .9 + cast.release * .55;
    handA = { x: -4, y: -21 - 14 * raise };
    handB = { x: 5,  y: -21 - 16 * raise };
  }
  if (attacking){
    const p = easeOut(progress);
    if (c.weapon === 'katana'){
      // front arm sweeps a big overhead arc, combo 3 swings widest
      const from = -2.1 + combo * .12, to = .95;
      const ang = lerp(from, to, p);
      const sx = 6, sy = -34;
      handB = { x: sx + Math.cos(ang) * 15, y: sy + Math.sin(ang) * 15 };
      handA = { x: 1 + Math.cos(ang) * 9, y: sy + 4 + Math.sin(ang) * 9 };
    } else if (c.weapon === 'bow'){
      // draw the string: front arm holds the bow, back arm pulls
      const pull = Math.sin(progress * Math.PI);
      handB = { x: 13, y: -30 };
      handA = { x: 10 - pull * 9, y: -30 };
    } else if (c.weapon === 'palm'){
      const push = Math.sin(progress * Math.PI);
      handB = { x: 10 + push * 8, y: -28 - push * 2 };
      handA = { x: -8, y: -24 };
    }
  }

  const shoulderA = { x: -5, y: -34 }, shoulderB = { x: 5, y: -34 };

  // ---- draw order: back arm, back leg, torso, skirt, front leg, head, front arm + weapon ----
  const elbowA = solve2(shoulderA.x, shoulderA.y, handA.x, handA.y, 8, 8, facing > 0 ? -1 : 1);
  limb(ctx, shoulderA.x, shoulderA.y, elbowA.x, elbowA.y, 4.5, c.cloakDark || c.robeDark);
  limb(ctx, elbowA.x, elbowA.y, handA.x, handA.y, 3.8, c.cloakDark || c.robeDark);

  const kneeB = solve2(hipB.x, hipB.y, footB.x, footB.y, 12, 12, facing > 0 ? -1 : 1);
  limb(ctx, hipB.x, hipB.y, kneeB.x, kneeB.y, 5.5, c.cloakDark || c.robeDark);
  limb(ctx, kneeB.x, kneeB.y, footB.x, footB.y, 4.5, c.cloakDark || c.robeDark);
  ellipse(ctx, footB.x + 1.5, footB.y, 4.5, 2.2, c.cloakDark || c.robeDark);

  // torso
  ctx.fillStyle = c.cloak || c.robe || c.gi;
  ctx.beginPath();
  ctx.moveTo(-6.5, -36); ctx.quadraticCurveTo(-9, -24, -5.5, -12);
  ctx.lineTo(5.5, -12); ctx.quadraticCurveTo(9, -24, 6.5, -36);
  ctx.closePath(); ctx.fill();
  // sash / belt
  ctx.strokeStyle = c.sash || c.accent; ctx.lineWidth = 2.4;
  ctx.beginPath(); ctx.moveTo(-6, -20); ctx.quadraticCurveTo(0, -18.4, 6, -20); ctx.stroke();

  if (c.skirt){
    const sway = moving ? Math.sin(phase) * 2.4 * blend : Math.sin(time * 1.6) * .8;
    ctx.fillStyle = c.robe;
    ctx.beginPath();
    ctx.moveTo(-6, -21); ctx.quadraticCurveTo(-9 - sway, -4, -8.5 - sway, 8);
    ctx.lineTo(8.5 - sway, 8); ctx.quadraticCurveTo(9 - sway, -4, 6, -21);
    ctx.closePath(); ctx.fill();
    ctx.strokeStyle = c.robeDark; ctx.lineWidth = 1.2;
    ctx.beginPath(); ctx.moveTo(-7.5 - sway, 6.5); ctx.quadraticCurveTo(0, 8.4, 7.5 - sway, 6.5); ctx.stroke();
  }

  const kneeA = solve2(hipA.x, hipA.y, footA.x, footA.y, 12, 12, facing > 0 ? -1 : 1);
  limb(ctx, hipA.x, hipA.y, kneeA.x, kneeA.y, 5.5, c.gi || c.cloak || c.robe);
  limb(ctx, kneeA.x, kneeA.y, footA.x, footA.y, 4.5, c.gi || c.cloak || c.robe);
  ellipse(ctx, footA.x + 1.5, footA.y, 4.5, 2.2, c.giDark || c.cloakDark || c.robeDark);

  // head + hair / hood
  ctx.fillStyle = c.skin;
  ctx.beginPath(); ctx.arc(1, -46, 8.2, 0, TAU); ctx.fill();
  // eyes (offset toward facing)
  ctx.fillStyle = '#3a3430';
  ctx.beginPath(); ctx.arc(3.4, -46.5, 1.15, 0, TAU); ctx.arc(6.4, -46.5, 1.15, 0, TAU); ctx.fill();

  if (c.hood){
    ctx.fillStyle = c.cloak;
    ctx.beginPath();
    ctx.arc(0, -47, 10.2, Math.PI * .82, Math.PI * 2.12);
    ctx.quadraticCurveTo(6, -52, 9, -44);
    ctx.quadraticCurveTo(4, -46, -2, -44);
    ctx.closePath(); ctx.fill();
    ctx.strokeStyle = c.accent; ctx.lineWidth = 1.3;
    ctx.beginPath(); ctx.arc(0, -47, 10.2, Math.PI * 1.02, Math.PI * 1.5); ctx.stroke();
  } else if (player.character === 'blade'){
    ctx.fillStyle = '#43392f';
    ctx.beginPath(); ctx.arc(0, -47, 8.6, Math.PI * .9, Math.PI * 2.1); ctx.fill();
    ctx.strokeStyle = c.accent; ctx.lineWidth = 2.2;
    ctx.beginPath(); ctx.moveTo(-7.4, -49.5); ctx.lineTo(8.6, -49.5); ctx.stroke();
    if (!reduced){
      const wob = Math.sin(time * 3.1) * 2;
      ctx.strokeStyle = c.accent; ctx.lineWidth = 1.4;
      ctx.beginPath(); ctx.moveTo(-7, -49.5);
      ctx.quadraticCurveTo(-14, -46 + wob, -19, -40 + wob * 1.6); ctx.stroke();
    }
  } else if (player.character === 'bloom'){
    ctx.fillStyle = '#6b5340';
    ctx.beginPath(); ctx.arc(0, -47, 8.6, Math.PI * .92, Math.PI * 2.08); ctx.fill();
    for (let i = 0; i < 5; i++){
      const a = Math.PI * 1.06 + i * (Math.PI * .88 / 4);
      ctx.fillStyle = i % 2 ? c.accent : c.flower;
      ctx.beginPath(); ctx.arc(Math.cos(a) * 8.6, -47 + Math.sin(a) * 8.6, 2, 0, TAU); ctx.fill();
    }
  } else if (c.scarf){
    ctx.fillStyle = '#8fae9b';
    ctx.beginPath(); ctx.arc(0, -47, 8.6, Math.PI * .88, Math.PI * 2.12); ctx.fill();
    const wob = reduced ? 0 : Math.sin(time * 2.4) * 3;
    ctx.strokeStyle = '#eef4da'; ctx.lineWidth = 3;
    ctx.beginPath(); ctx.moveTo(-4, -41);
    ctx.quadraticCurveTo(-13, -38 + wob, -21, -33 + wob * 1.7); ctx.stroke();
  }

  // front arm + weapon
  const elbowB = solve2(shoulderB.x, shoulderB.y, handB.x, handB.y, 8, 8, facing > 0 ? 1 : -1);
  limb(ctx, shoulderB.x, shoulderB.y, elbowB.x, elbowB.y, 4.5, c.gi || c.cloak || c.robe);
  limb(ctx, elbowB.x, elbowB.y, handB.x, handB.y, 3.8, c.gi || c.cloak || c.robe);
  ctx.fillStyle = c.skin;
  ctx.beginPath(); ctx.arc(handA.x, handA.y, 2.4, 0, TAU); ctx.arc(handB.x, handB.y, 2.4, 0, TAU); ctx.fill();

  if (c.weapon === 'katana'){
    if (attacking){
      // blade follows the swing hand, plus a fading slash arc
      const p = easeOut(progress);
      const ang = lerp(-2.1 + combo * .12, .95, p);
      const tipX = handB.x + Math.cos(ang) * 26, tipY = handB.y + Math.sin(ang) * 26;
      limb(ctx, handB.x, handB.y, tipX, tipY, 3, '#e8e2d2');
      limb(ctx, handB.x, handB.y, handB.x + Math.cos(ang) * 8, handB.y + Math.sin(ang) * 8, 4.6, '#4a423a');
      if (!reduced && !perf){
        ctx.globalAlpha = .38 * Math.sin(progress * Math.PI);
        ctx.strokeStyle = c.accent; ctx.lineWidth = 3.2;
        ctx.beginPath(); ctx.arc(6, -34, 20, ang - 1.5, ang + .25); ctx.stroke();
        ctx.globalAlpha = 1;
      }
    } else {
      // sheathed at the waist
      limb(ctx, -6, -17, -15, -9, 2.6, '#4a423a');
      limb(ctx, -12.4, -11.6, -15, -9, 3.4, c.accent);
    }
  } else if (c.weapon === 'bow'){
    if (attacking){
      const pull = Math.sin(progress * Math.PI);
      ctx.strokeStyle = '#8a7350'; ctx.lineWidth = 2.4;
      ctx.beginPath(); ctx.arc(14, -30, 13, -Math.PI * .42, Math.PI * .42); ctx.stroke();
      ctx.strokeStyle = '#d9cdb2'; ctx.lineWidth = 1;
      const sx = 14 + Math.cos(Math.PI * .42) * 13, sy = -30 + Math.sin(Math.PI * .42) * 13;
      const ex = 14 + Math.cos(-Math.PI * .42) * 13, ey = -30 + Math.sin(-Math.PI * .42) * 13;
      ctx.beginPath(); ctx.moveTo(sx, sy); ctx.lineTo(handA.x, handA.y); ctx.lineTo(ex, ey); ctx.stroke();
      if (pull > .3){
        limb(ctx, handA.x, handA.y, 24, -30, 1.8, '#c8b48c');
      }
    } else {
      // bow carried on the back
      ctx.strokeStyle = '#8a7350'; ctx.lineWidth = 2;
      ctx.beginPath(); ctx.arc(-8, -32, 12, Math.PI * .55, Math.PI * 1.45); ctx.stroke();
    }
  } else if (c.weapon === 'staff'){
    const raised = casting ? cast.gather * .8 + cast.release * .6 : 0;
    const topY = -30 - raised * 18, topX = 9 - raised * 3;
    limb(ctx, handB.x, handB.y, topX, topY, 2.6, '#9a7f56');
    ctx.fillStyle = c.flower;
    ctx.beginPath(); ctx.arc(topX, topY - 3, 3.4, 0, TAU); ctx.fill();
    ctx.fillStyle = '#f3e6b0';
    ctx.beginPath(); ctx.arc(topX, topY - 3, 1.5, 0, TAU); ctx.fill();
    if (casting && !reduced && !perf){
      ctx.globalAlpha = .3 + cast.release * .4;
      ctx.strokeStyle = c.accent; ctx.lineWidth = 2;
      ctx.beginPath(); ctx.arc(0, -40, 18 + cast.release * 10, 0, TAU); ctx.stroke();
      ctx.globalAlpha = 1;
    }
  } else if (c.weapon === 'palm' && attacking && !reduced && !perf){
    const push = Math.sin(progress * Math.PI);
    ctx.globalAlpha = .5 * push;
    ctx.strokeStyle = c.accent; ctx.lineWidth = 2.2;
    ctx.beginPath(); ctx.arc(18, -28, 7 + push * 9, -1.2, 1.2); ctx.stroke();
    ctx.beginPath(); ctx.arc(22, -28, 5 + push * 7, -1, 1); ctx.stroke();
    ctx.globalAlpha = 1;
  }

  ctx.restore();
}

export { drawHeroRig, RIG };
