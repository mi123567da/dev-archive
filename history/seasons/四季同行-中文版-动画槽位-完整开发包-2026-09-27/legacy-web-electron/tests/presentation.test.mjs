import test from 'node:test';
import assert from 'node:assert/strict';
import { heroPose, warningProgress, drawHeroSprite, drawEnemyGround, drawDangerTelegraph, drawCampAtmosphere, createHeroAnimationState, createHeroDashAnimationState, heroAttackFxKey } from '../public/presentation.js';
import { horizontalFacingScale } from '../public/sprite-art.js';

function recordingContext() {
  const calls = [], stack = [];
  const target = {
    globalAlpha: .7, lineWidth: 1, strokeStyle: '', fillStyle: '',
    save() { stack.push({ globalAlpha: this.globalAlpha, lineWidth: this.lineWidth, strokeStyle: this.strokeStyle, fillStyle: this.fillStyle }); },
    restore() { assert.ok(stack.length, 'balanced save / restore'); Object.assign(this, stack.pop()); },
    measureText(text) { return { width: text.length * 8 }; },
    createRadialGradient() { return { addColorStop() {} }; },
    stroke() { calls.push(['stroke', this.lineWidth]); },
  };
  const ctx = new Proxy(target, { get(object, name) {
    if (name in object) return object[name];
    return (...args) => { for (const arg of args) if (typeof arg === 'number') assert.ok(Number.isFinite(arg), `${String(name)} received non-finite coordinate`); calls.push([name, ...args]); };
  } });
  return { ctx, calls, stack };
}

test('attack pose settles to identity and keeps bounds throughout the server countdown', () => {
  for (let i = 0; i <= 18; i++) {
    const pose = heroPose({ attackPose: i / 100 }, { phase: 0, blend: 0 }, 0);
    assert.ok(pose.scaleX >= 1 && pose.scaleX <= 1.05);
    assert.ok(pose.scaleY >= .97 && pose.scaleY <= 1.01);
    assert.ok(Math.abs(pose.rotation) <= .08);
  }
  assert.equal(heroPose({ attackPose: 0 }, {}, 0).recoil, 0);
});

test('hero action clips start once from authoritative attackSerial and distinguish automatic attacks from abilities', () => {
  const animation = createHeroAnimationState();
  const player = { id: 'shade', character: 'shade', attackSerial: 4, attackSound: 'shadowOrb', action: null };
  assert.equal(animation(player, 1), null, 'initial snapshot establishes a baseline');
  player.attackSerial++;
  assert.deepEqual(animation(player, 1.05), { key: 'shadow_auto_attack', elapsedMs: 0 });
  assert.deepEqual(animation(player, 1.12), { key: 'shadow_auto_attack', elapsedMs: 70 }, 'unchanged serial advances the same clip');
  player.attackSerial++;
  assert.deepEqual(animation(player, 1.15), { key: 'shadow_auto_attack', elapsedMs: 100 }, 'rapid successive arrows do not pin the body to frame one');
  player.attackSerial++;
  assert.deepEqual(animation(player, 1.5), { key: 'shadow_auto_attack', elapsedMs: 0 }, 'the next arrow restarts after the clip has played through');
  player.attackSound = 'ability-shade'; player.action = 'shade'; player.attackSerial++;
  assert.deepEqual(animation(player, 1.6), { key: 'shadow_fold_step', elapsedMs: 0 });
  player.character = 'blade'; player.attackSound = 'blade'; player.action = 'blade'; player.attackSerial++;
  assert.deepEqual(animation(player, 1.3), { key: 'blade_auto_attack', elapsedMs: 0 });
  player.attackSound = 'ability-blade'; player.attackSerial++;
  assert.deepEqual(animation(player, 1.4), { key: 'blade_q', elapsedMs: 0 });
  player.attackSound = 'ability-other'; player.attackSerial++;
  assert.equal(animation(player, 1.5), null, 'unmapped abilities keep the existing sprite');
});

test('blade slash body and FX advance together for real attacks, including rapid follow-up swings', () => {
  const animation = createHeroAnimationState();
  const blade = { id: 'blade-slash', character: 'blade', attackSerial: 2, attackSound: 'blade', action: 'blade' };
  assert.equal(animation(blade, 1), null, 'initial snapshot is only a baseline');
  blade.attackSerial++;
  const first = animation(blade, 1.01);
  assert.deepEqual(first, { key: 'blade_auto_attack', elapsedMs: 0 });
  assert.equal(heroAttackFxKey(first), 'blade_auto_attack_fx');
  assert.equal(heroAttackFxKey({ key: 'blade_q', elapsedMs: 0 }), null, 'ability presentation is not mistaken for the normal slash');
  assert.equal(heroAttackFxKey(null), null);
  assert.equal(heroAttackFxKey(animation(blade, 1.12)), 'blade_auto_attack_fx');
  blade.attackSerial++;
  assert.deepEqual(animation(blade, 1.2), { key: 'blade_auto_attack', elapsedMs: 190 }, 'a quick follow-up advances the existing four-frame swing instead of pinning frame one');
  blade.attackSerial++;
  assert.deepEqual(animation(blade, 1.46), { key: 'blade_auto_attack', elapsedMs: 0 }, 'a later swing restarts after the prior clip finishes');
});

test('hero action state resets on a server snapshot reset and forgets departed players', () => {
  const animation = createHeroAnimationState();
  const player = { id: 'blade', character: 'blade', attackSerial: 10, attackSound: 'blade' };
  assert.equal(animation(player, 3), null);
  player.attackSerial = 11;
  assert.equal(animation(player, 3.1).key, 'blade_auto_attack');
  player.attackSerial = 0;
  assert.equal(animation(player, 3.2), null);
  player.attackSerial = 1;
  assert.equal(animation(player, 3.3).key, 'blade_auto_attack');
  animation.retain([]);
  assert.equal(animation(player, 3.4), null, 'a returning player is treated as a fresh baseline');
});

test('shade blink afterimage starts once on the authoritative dashTime edge', () => {
  const animation = createHeroDashAnimationState();
  const shade = { id: 'shade', character: 'shade', dashTime: 0 };
  assert.equal(animation(shade, 1), null);
  shade.dashTime = .19;
  assert.deepEqual(animation(shade, 1.01), { key: 'shadow_blink_afterimage', elapsedMs: 0 });
  shade.dashTime = .14;
  assert.deepEqual(animation(shade, 1.08), { key: 'shadow_blink_afterimage', elapsedMs: 70 });
  shade.dashTime = 0;
  assert.deepEqual(animation(shade, 1.2), { key: 'shadow_blink_afterimage', elapsedMs: 190 }, 'the afterimage persists briefly after the dash ends');
  assert.equal(animation(shade, 1.31), null);
  shade.dashTime = .19;
  assert.deepEqual(animation(shade, 1.4), { key: 'shadow_blink_afterimage', elapsedMs: 0 }, 'a later dash starts a fresh clip');
  const blade = { id: 'blade', character: 'blade', dashTime: 0 };
  assert.equal(animation(blade, 1), null);
  blade.dashTime = .19;
  assert.equal(animation(blade, 1.1), null, 'other characters do not inherit Shade art');
});

test('animated full-canvas body frames keep their bottom-center anchor', () => {
  const { ctx, calls } = recordingContext();
  const image = {};
  drawHeroSprite(ctx, {}, [0, 0, 80, 160], { character: 'shade', facingX: 1, facingY: 0 }, {}, 0, {
    reducedMotion: true,
    artFacing: 'right',
    actionFrame: { image, crop: [0, 0, 128, 128], height: 82, anchor: { point: 'bottom-center', x: 64, y: 112 } },
  });
  const draws = calls.filter(call => call[0] === 'drawImage');
  assert.equal(draws.length, 1);
  assert.deepEqual(draws[0].slice(-4), [-64, -112, 128, 128]);
});

test('right-facing action artwork mirrors horizontally toward a left-facing target', () => {
  const { ctx, calls } = recordingContext();
  drawHeroSprite(ctx, {}, [0, 0, 80, 160], { character: 'blade', facingX: -1, facingY: .7 }, {}, 0, {
    reducedMotion: true,
    actionFrame: { image: {}, crop: [0, 0, 128, 128], facing: 'right', height: 82, anchor: { point: 'bottom-center', x: 64, y: 108 } },
  });
  assert.ok(calls.some(call => call[0] === 'scale' && call[1] === -1 && call[2] === 1));
  assert.equal(calls.some(call => call[0] === 'rotate' && Math.abs(call[1] - Math.atan2(.7, -1)) < 1e-9), false);
});

test('expired server action time removes the lingering archer action arcs', () => {
  const { ctx, calls } = recordingContext();
  drawHeroSprite(ctx, {}, [0, 0, 64, 88], { character: 'shade', facingX: 1, facingY: 0, action: 'shade', actionTime: 0 }, {}, 0, {
    reducedMotion: true,
    artFacing: 'right',
  });
  assert.equal(calls.filter(call => call[0] === 'arc').length, 0);
});

test('reduced motion freezes body deformation and removes dash trails without changing player state', () => {
  const player = Object.freeze({ attackPose: .12, dashTime: .1, action: 'shade', actionTime: .4 });
  const first = heroPose(player, { phase: 2, blend: 1 }, 1, { reducedMotion: true });
  assert.deepEqual(first, heroPose(player, { phase: 8, blend: .3 }, 30, { reducedMotion: true }));
  assert.deepEqual(first, { bob: 0, rotation: 0, scaleX: 1, scaleY: 1, recoil: 0, trail: false });
});

test('warning progress is monotonic and clamps expired / malformed times', () => {
  assert.equal(warningProgress({ ttl: 2, maxTtl: 2 }), 0);
  assert.equal(warningProgress({ ttl: 1, maxTtl: 2 }), .5);
  assert.equal(warningProgress({ ttl: 0, maxTtl: 2 }), 1);
  assert.equal(warningProgress({ ttl: -20, maxTtl: 2 }), 1);
  assert.ok(Number.isFinite(warningProgress({ ttl: Infinity, maxTtl: NaN })));
});

test('danger boundaries persist until impact in performance and reduced-motion modes', () => {
  for (const ttl of [1, .5, .01]) {
    const { ctx, calls, stack } = recordingContext();
    assert.equal(drawDangerTelegraph(ctx, { kind: 'telegraph', x: 20, y: 30, radius: 80, ttl, maxTtl: 1 }, 0, { performanceMode: true, reducedMotion: true }), true);
    assert.ok(calls.some(call => call[0] === 'arc' && call[3] === 80));
    assert.equal(ctx.globalAlpha, .7);
    assert.equal(stack.length, 0);
  }
});

test('shockwave depicts the nominal server collision band of radius +/- 46', () => {
  const { ctx, calls } = recordingContext();
  drawDangerTelegraph(ctx, { kind: 'shockwave', x: 0, y: 0, radius: 180, ttl: 3, maxTtl: 7 }, 0);
  assert.ok(calls.some(call => call[0] === 'stroke' && call[1] === 92));
  assert.ok(calls.some(call => call[0] === 'arc' && call[3] === 226));
  assert.ok(calls.some(call => call[0] === 'arc' && call[3] === 134));
});

test('unhandled effects and normal enemies remain available to original renderers', () => {
  const { ctx, calls } = recordingContext();
  assert.equal(drawDangerTelegraph(ctx, { kind: 'heal' }, 0), false);
  assert.equal(drawEnemyGround(ctx, { kind: 'grunt' }, 0), false);
  assert.equal(calls.length, 0);
});

test('all drawing helpers balance context state, use finite geometry and leave inputs unchanged', () => {
  const { ctx, stack } = recordingContext();
  const player = Object.freeze({ character: 'bloom', facingX: -1, facingY: 1, attackPose: .1, dashTime: .1, action: 'bloom', actionTime: .4 });
  drawHeroSprite(ctx, {}, [0, 0, 80, 160], player, { phase: 2, blend: 1 }, 2);
  for (const kind of ['boss', 'mini']) drawEnemyGround(ctx, Object.freeze({ kind, radius: 30 }), 2);
  for (const kind of ['telegraph', 'slamWarning', 'waveWarning', 'shockwave']) drawDangerTelegraph(ctx, Object.freeze({ kind, x: 1, y: 2, radius: 0, ttl: .4, maxTtl: 1 }), 2);
  drawDangerTelegraph(ctx, { kind: 'telegraph', x: 0, y: 0, x2: 300, y2: 200, radius: 15, ttl: .5, maxTtl: 1 }, 2);
  drawCampAtmosphere(ctx, Object.freeze({ x: 100, y: 100 }), 2);
  assert.equal(stack.length, 0);
  assert.equal(ctx.globalAlpha, .7);
});

test('sprite draw count is capped by quality and comfort settings', () => {
  const player = { character: 'shade', dashTime: .1, facingX: 1 };
  for (const [options, expected] of [[{}, 4], [{ performanceMode: true }, 2], [{ reducedMotion: true }, 1]]) {
    const { ctx, calls } = recordingContext();
    drawHeroSprite(ctx, {}, [0, 0, 80, 160], player, {}, 0, options);
    assert.equal(calls.filter(call => call[0] === 'drawImage').length, expected);
  }
});

test('hero art authored facing left mirrors only when moving right', () => {
  for(const [facingX,expected] of [[-1,1],[1,-1]]){
    const {ctx,calls}=recordingContext();
    drawHeroSprite(ctx,{},[0,0,80,160],{character:'shade',facingX,attackPose:0,dashTime:0},{},0,{reducedMotion:true});
    assert.ok(calls.some(call=>call[0]==='scale'&&call[1]===expected&&call[2]===1));
  }
});

test('right-facing archer sprite only mirrors horizontally for leftward facing', () => {
  for(const [facingX,expected] of [[1,1],[0,1],[-1,-1]]){
    const {ctx,calls}=recordingContext();
    drawHeroSprite(ctx,{},[0,0,64,88],{character:'shade',facingX,facingY:0.8,attackPose:0,dashTime:0},{},0,{reducedMotion:true,artFacing:'right'});
    assert.ok(calls.some(call=>call[0]==='scale'&&call[1]===expected&&call[2]===1));
    assert.equal(calls.some(call=>call[0]==='rotate'&&Math.abs(call[1]-Math.atan2(.8,facingX))<1e-9),false);
  }
});

test('monster atlas facing uses a horizontal flip and ignores vertical aim angle', () => {
  assert.equal(horizontalFacingScale(Math.cos(Math.PI), 'right'), -1);
  assert.equal(horizontalFacingScale(Math.cos(0), 'right'), 1);
  assert.equal(horizontalFacingScale(Math.cos(Math.PI / 2), 'right'), 1);
  assert.equal(horizontalFacingScale(Math.cos(-Math.PI / 2), 'right'), 1);
});
