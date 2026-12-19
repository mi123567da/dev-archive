// Presentation-only body language for enemies. Many enemy kinds share one sprite, so
// how a monster moves is what tells the player which kind it is and what it is about to do.
const finite = (value, fallback = 0) => Number.isFinite(value) ? value : fallback;

// Stable per-enemy phase offset so a pack never animates in lockstep.
export function motionSeed(id) {
  const text = String(id ?? '');
  let hash = 0;
  for (let i = 0; i < text.length; i++) hash = (hash * 31 + text.charCodeAt(i)) % 6283;
  return hash / 1000;
}

const REST = Object.freeze({ time: 0, x: 0, y: 0, tilt: 0, lean: 0, scaleX: 1, scaleY: 1, still: false });

// time   — clock to use for the walk-cycle frame (slowed or frozen with the enemy)
// x / y  — pixel offset of the body, the ground shadow stays put
// tilt   — side-to-side sway in screen space
// lean   — forward lean, to be multiplied by the facing direction
export function enemyMotion(enemy, time, { reducedMotion = false } = {}) {
  const t = finite(time);
  if (reducedMotion) return { ...REST, time: t };
  // Frozen and dormant enemies hold perfectly still: the stillness itself is the cue.
  if (enemy.frozen || enemy.dormant) return { ...REST, time: 0, still: true };
  const seed = motionSeed(enemy.id), clock = t * (enemy.slow ? .5 : 1);
  const pose = { ...REST, time: clock };

  switch (enemy.kind) {
    case 'fast': {                               // skittering hops with a crouch-then-spring rhythm
      const cycle = clock * 11 + seed;
      const hop = Math.abs(Math.sin(cycle));
      // ease the hop so it snaps up and settles down, not a flat sine
      const eased = hop * hop;
      pose.y = -eased * 6; pose.scaleY = 1 + eased * .07; pose.scaleX = 1 - eased * .05; pose.lean = .06 + eased * .05;
      break;
    }
    case 'tank': case 'warden':                  // heavy, slow, rocks side to side with weight settle
      pose.time = clock * .6;
      pose.tilt = Math.sin(clock * 2.2 + seed) * .04;
      // subtle vertical settle on each rock, like shifting weight
      pose.y = Math.abs(Math.sin(clock * 2.2 + seed)) * -1.4;
      break;
    case 'boss': case 'mini': {                  // slow deep breathing, chest leads
      const breath = Math.sin(clock * 1.6 + seed);
      pose.time = clock * .7; pose.scaleX = 1 + breath * .026; pose.scaleY = 1 - breath * .022;
      // head-high on the inhale reads as menace
      pose.y = breath * -1.6;
      break;
    }
    case 'hexer': case 'summoner': case 'laser': // casters drift above the ground with a lazy figure-eight
      pose.y = -3 + Math.sin(clock * 2.4 + seed) * 3;
      pose.x = Math.sin(clock * 1.5 + seed * 2) * 1.6;
      pose.tilt = Math.sin(clock * 1.5 + seed) * .02;
      break;
    case 'bomber':                               // nervous tremble, accelerating with the fuse
      pose.x = Math.sin(clock * (enemy.fuse ? 44 : 31) + seed) * (enemy.fuse ? 1.4 : .8);
      break;
    case 'ranged':                               // weight shifts while keeping distance
      pose.tilt = Math.sin(clock * 3 + seed) * .028;
      pose.x = Math.sin(clock * 3 + seed) * .9;
      break;
    case 'charger': {                            // head down, pawing; hooves scrape when charging
      pose.lean = .05 + Math.sin(clock * 5 + seed) * .02;
      if (enemy.charging) pose.y = Math.abs(Math.sin(clock * 18)) * -2.2;
      break;
    }
    case 'venom': {                              // bulbous sway, like something filled with fluid
      pose.tilt = Math.sin(clock * 2.8 + seed) * .045;
      pose.scaleX = 1 + Math.sin(clock * 2.8 + seed) * .03;
      break;
    }
    default:
  }

  // Wind-ups read strongest: they are the player's cue to move.
  if (enemy.charging) {
    // anticipation: squash down hard before the strike
    pose.scaleX *= 1.12; pose.scaleY *= .85; pose.lean += .12; pose.x += Math.sin(t * 60) * 1.4;
  }
  if (enemy.fuse) {
    const pulse = .5 + .5 * Math.sin(t * 18);
    pose.scaleX *= 1 + pulse * .1; pose.scaleY *= 1 + pulse * .1;
  }
  if (enemy.casting) { pose.y -= 4; pose.scaleY *= 1.05; pose.scaleX *= .97; }
  if (enemy.attacking) {
    // strike: stretched forward and up, then the follow-through settles
    pose.lean += .16; pose.scaleX *= 1.12; pose.scaleY *= .92; pose.y -= 2;
  }
  if (enemy.airborne) { pose.scaleX *= .93; pose.scaleY *= 1.1; }
  return pose;
}

// Short scale-in when an enemy first appears, 0 → 1 over `duration` ms with a small overshoot.
export function spawnScale(ageMs, duration = 220) {
  const k = Math.max(0, Math.min(1, finite(ageMs) / duration));
  if (k >= 1) return 1;
  const eased = 1 - (1 - k) ** 3;
  return .55 + eased * .45 + Math.sin(k * Math.PI) * .08;
}
