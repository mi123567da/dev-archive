export const GAMEPAD_DEADZONE = 0.18;
export const GAMEPAD_BUTTONS = Object.freeze({ attack: 0, dodge: 5, abilityPrimary: 2, abilitySecondary: 3, abilityUtility: 1, target: 7, campTrade: 8, pause: 9, confirm: 0, cancel: 1 });
const abilityLabels = Object.freeze({ primary: 'X', secondary: 'Y', utility: 'B' });

export function moveChoiceSelection(index, direction, count = 3) {
  if (!Number.isInteger(count) || count < 1 || !direction) return 0;
  return (index + Math.sign(direction) + count) % count;
}

export function moveMenuSelection(index, direction, count, { wrap = false } = {}) {
  if (!Number.isInteger(count) || count < 1) return 0;
  const current = Math.max(0, Math.min(Number.isInteger(index) ? index : 0, count - 1));
  if (!direction) return current;
  const next = current + Math.sign(direction);
  return wrap ? (next + count) % count : Math.max(0, Math.min(next, count - 1));
}

export function menuNavigationDirection(frame, previous = {}) {
  const buttons = frame?.buttons || new Set();
  const dpad = { up: buttons.has(12), down: buttons.has(13) };
  const stick = { up: frame?.move?.y < -.7, down: frame?.move?.y > .7 };
  const directionFor = (nav, name) => nav.up && !previous?.[name]?.up ? -1 : nav.down && !previous?.[name]?.down ? 1 : 0;
  return { direction: directionFor(dpad, 'dpad') || directionFor(stick, 'stick'), previous: { dpad, stick } };
}

export function modalNavigationDirection(frame, previous = {}) {
  const buttons = frame?.buttons || new Set();
  const dpad = { up: buttons.has(12), down: buttons.has(13), left: buttons.has(14), right: buttons.has(15) };
  const stick = { up: frame?.move?.y < -.7, down: frame?.move?.y > .7, left: frame?.move?.x < -.7, right: frame?.move?.x > .7 };
  const directionFor = (nav, name) => nav.left && !previous?.[name]?.left || nav.up && !previous?.[name]?.up ? -1
    : nav.right && !previous?.[name]?.right || nav.down && !previous?.[name]?.down ? 1 : 0;
  return { direction: directionFor(dpad, 'dpad') || directionFor(stick, 'stick'), previous: { dpad, stick } };
}

export function selectButtonAction(player, { shopReady = false, cooldown = 0 } = {}) {
  if (!player) return 'unavailable';
  if (!player.inCamp) return 'return-to-camp';
  if (cooldown > 0) return 'cooldown';
  return shopReady ? 'open-trade' : 'wait-party';
}

export function choiceNavigationDirection(frame, previous = {}) {
  const buttons = frame?.buttons || new Set();
  const dpad = { up: buttons.has(12), down: buttons.has(13), left: buttons.has(14), right: buttons.has(15) };
  const stick = { up: frame?.move?.y < -.7, down: frame?.move?.y > .7, left: frame?.move?.x < -.7, right: frame?.move?.x > .7 };
  const directionFor = nav => nav.left && !previous?.[nav.name]?.left || nav.up && !previous?.[nav.name]?.up ? -1
    : nav.right && !previous?.[nav.name]?.right || nav.down && !previous?.[nav.name]?.down ? 1 : 0;
  const direction = directionFor({ ...dpad, name: 'dpad' }) || directionFor({ ...stick, name: 'stick' });
  return { direction, previous: { dpad, stick } };
}

export function choiceFrameInput(frame, previousNavigation, selectedIndex, count, locked) {
  const navigation = choiceNavigationDirection(frame, previousNavigation);
  const selection = navigation.direction ? moveChoiceSelection(selectedIndex, navigation.direction, count) : Math.max(0, Math.min(selectedIndex, count - 1));
  return {
    selection,
    previousNavigation: navigation.previous,
    confirm: !locked && !!frame?.pressed?.has(GAMEPAD_BUTTONS.confirm),
  };
}

export function abilityInputLabel(slot, gamepadConnected, keyboardLabel) {
  return gamepadConnected ? abilityLabels[slot] || keyboardLabel : keyboardLabel;
}

export function applyRadialDeadzone(x, y, deadzone = GAMEPAD_DEADZONE) {
  const magnitude = Math.hypot(x, y);
  if (!Number.isFinite(magnitude) || magnitude <= deadzone) return { x: 0, y: 0 };
  const scaled = Math.min(1, (magnitude - deadzone) / (1 - deadzone));
  return { x: x / magnitude * scaled, y: y / magnitude * scaled };
}

// app.js passes the returned Set back on each poll. Keep each input stream
// independent, including the last sample of every *connected* controller.
const streams = new WeakMap();

function sampleStick(pad, offset, previous) {
  const x = pad.axes?.[offset] ?? 0, y = pad.axes?.[offset + 1] ?? 0;
  const radius = Math.hypot(x, y);
  // Enter above idle noise, then let a deliberate slow movement ease off.
  const active = Number.isFinite(radius) && radius > (previous?.active ? .21 : .24);
  const vector = active ? applyRadialDeadzone(x, y) : { x: 0, y: 0 };
  const strong = active && radius >= (previous?.strong ? .34 : .5);
  const reversed = previous?.strong && vector.x * previous.vector.x + vector.y * previous.vector.y < 0;
  const intent = strong && (!previous?.strong || reversed) ? 2 : active && !previous?.active ? 1 : 0;
  return { active, strong, vector, intent };
}

function sampleButtons(pad, prior) {
  const buttons = new Set();
  for (let i = 0; i < (pad.buttons?.length || 0); i++) {
    const button = pad.buttons[i];
    const value = Number(button?.value) || 0;
    if (button?.pressed || value >= (prior.has(i) ? .4 : .5)) buttons.add(i);
  }
  return buttons;
}

export function readGamepadFrame(gamepads, previousButtons = new Set()) {
  const last = streams.get(previousButtons);
  const samples = new Map();
  let selected = null;
  for (const [slot, pad] of Array.from(gamepads || []).entries()) {
    if (!pad?.connected) continue;
    const key = (pad.index ?? slot) + ':' + (pad.id || '');
    const previous = last?.samples.get(key);
    // Retain compatibility with callers that supply a plain Set on first use.
    const prior = previous?.buttons ?? (!last && !samples.size ? previousButtons : new Set());
    const buttons = sampleButtons(pad, prior);
    const pressed = new Set([...buttons].filter(index => !prior.has(index)));
    const released = new Set([...prior].filter(index => !buttons.has(index)));
    const move = sampleStick(pad, 0, previous?.move);
    const aim = sampleStick(pad, 2, previous?.aim);
    samples.set(key, { buttons: new Set(buttons), move, aim });

    // New button edges beat stick gestures. Held controls cannot steal focus
    // back, and equal simultaneous gestures preserve the current owner.
    const priority = pressed.size ? 3 : Math.max(move.intent, aim.intent);
    if (!selected || priority > selected.priority ||
        (priority === selected.priority && key === last?.owner)) {
      selected = { key, priority, frame: { pad, move: move.vector, aim: aim.vector, buttons, pressed, released } };
    }
  }
  if (!selected) return { pad: null, move: { x: 0, y: 0 }, aim: { x: 0, y: 0 }, buttons: new Set(), pressed: new Set(), released: new Set() };
  streams.set(selected.frame.buttons, { owner: selected.key, samples });
  return selected.frame;
}
