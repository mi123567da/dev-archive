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

export function readGamepadFrame(gamepads, previousButtons = new Set()) {
  const pad = Array.from(gamepads || []).find(candidate => candidate?.connected);
  if (!pad) return { pad: null, move: { x: 0, y: 0 }, aim: { x: 0, y: 0 }, buttons: new Set(), pressed: new Set(), released: new Set() };
  const axis = (index) => Number.isFinite(pad.axes?.[index]) ? pad.axes[index] : 0;
  const move = applyRadialDeadzone(axis(0), axis(1));
  const aim = applyRadialDeadzone(axis(2), axis(3));
  const buttons = new Set();
  for (let i = 0; i < (pad.buttons?.length || 0); i++) {
    const button = pad.buttons[i];
    if (button?.pressed || (Number(button?.value) || 0) >= 0.5) buttons.add(i);
  }
  const pressed = new Set([...buttons].filter(index => !previousButtons.has(index)));
  const released = new Set([...previousButtons].filter(index => !buttons.has(index)));
  return { pad, move, aim, buttons, pressed, released };
}
