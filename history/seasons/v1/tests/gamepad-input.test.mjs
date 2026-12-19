import test from 'node:test';
import assert from 'node:assert/strict';
import { applyRadialDeadzone, readGamepadFrame, GAMEPAD_BUTTONS, abilityInputLabel, moveChoiceSelection, choiceNavigationDirection, choiceFrameInput, moveMenuSelection, menuNavigationDirection, modalNavigationDirection, selectButtonAction } from '../public/gamepad-input.js';
import { choiceSessionSignature } from '../public/choice-state.js';

test('rapid consecutive level choices open a fresh session when IDs and gold repeat', () => {
  const choices = [{ id: 'perk:vitality' }, { id: 'perk:haste' }, { id: 'perk:power:420' }];
  const first = choiceSessionSignature({ choices, gold: 420, level: 1 }, 1000);
  const nextLevel = choiceSessionSignature({ choices, gold: 420, level: 2 }, 1000);
  const nextDeadline = choiceSessionSignature({ choices, gold: 420, level: 1 }, 1100);
  assert.notEqual(nextLevel, first, 'a new level identifies a new offer session');
  assert.notEqual(nextDeadline, first, 'a new server deadline identifies a rerolled offer session');

  const moved = choiceFrameInput({ buttons: new Set([15]), move: { x: 0, y: 0 }, pressed: new Set() }, {}, 0, choices.length, false);
  assert.equal(moved.selection, 1, 'D-pad navigation remains available in the rebuilt offer');
  const confirmed = choiceFrameInput({ buttons: new Set(), move: { x: 0, y: 0 }, pressed: new Set([GAMEPAD_BUTTONS.confirm]) }, moved.previousNavigation, moved.selection, choices.length, false);
  assert.equal(confirmed.confirm, true, 'A confirms an unlocked card in the new offer');
});

test('Xbox face actions match the HUD labels and keyboard fallback', () => {
  assert.deepEqual(GAMEPAD_BUTTONS, { attack: 0, dodge: 5, abilityPrimary: 2, abilitySecondary: 3, abilityUtility: 1, target: 7, campTrade: 8, pause: 9, confirm: 0, cancel: 1 });
  assert.deepEqual(['primary', 'secondary', 'utility'].map(slot => abilityInputLabel(slot, false, ({ primary: 'Q', secondary: 'E', utility: 'R' })[slot])), ['Q', 'E', 'R']);
  assert.deepEqual(['primary', 'secondary', 'utility'].map(slot => abilityInputLabel(slot, true, ({ primary: 'Q', secondary: 'E', utility: 'R' })[slot])), ['X', 'Y', 'B']);
  assert.equal(abilityInputLabel('unknown', true, 'K'), 'K');
});

test('radial deadzone filters stick drift and rescales the usable range', () => {
  assert.deepEqual(applyRadialDeadzone(.1, .1), { x: 0, y: 0 });
  const halfway = applyRadialDeadzone(.59, 0);
  assert.ok(Math.abs(halfway.x - .5) < 1e-9);
  assert.equal(halfway.y, 0);
  assert.deepEqual(applyRadialDeadzone(2, 0), { x: 1, y: 0 });
});

test('reads standard left/right sticks and reports button edges only once', () => {
  const gamepad = { connected: true, mapping: 'standard', axes: [-.5, .1, .8, 0], buttons: Array.from({ length: 10 }, (_, i) => ({ pressed: [0, 1, 2, 3, 5, 7, 8, 9].includes(i) })) };
  const first = readGamepadFrame([gamepad]);
  assert.ok(first.move.x < 0);
  assert.ok(Math.abs(first.move.y) < .1);
  assert.ok(first.aim.x > 0);
  assert.deepEqual([...first.pressed], [0, 1, 2, 3, 5, 7, 8, 9]);
  assert.ok(first.pressed.has(GAMEPAD_BUTTONS.attack));
  assert.ok(first.pressed.has(GAMEPAD_BUTTONS.dodge));
  const held = readGamepadFrame([gamepad], first.buttons);
  assert.deepEqual([...held.pressed], []);
  assert.ok(!held.pressed.has(GAMEPAD_BUTTONS.attack));
  for (const index of first.buttons) gamepad.buttons[index].pressed = false;
  assert.deepEqual([...readGamepadFrame([gamepad], first.buttons).released], [0, 1, 2, 3, 5, 7, 8, 9]);
});

test('moves the three-card selection by one edge and wraps without repeating while held', () => {
  assert.equal(moveChoiceSelection(0, -1, 3), 2);
  assert.equal(moveChoiceSelection(2, 1, 3), 0);
  assert.equal(moveChoiceSelection(1, 0, 3), 0);

  const first = choiceNavigationDirection({ buttons: new Set([14]), move: { x: 0, y: 0 } });
  assert.equal(first.direction, -1);
  const held = choiceNavigationDirection({ buttons: new Set([14]), move: { x: 0, y: 0 } }, first.previous);
  assert.equal(held.direction, 0);
  const releasedAndPressed = choiceNavigationDirection({ buttons: new Set([15]), move: { x: 0, y: 0 } }, held.previous);
  assert.equal(releasedAndPressed.direction, 1);
});

test('left stick navigates once on threshold crossing in either axis', () => {
  const first = choiceNavigationDirection({ buttons: new Set(), move: { x: -.8, y: 0 } });
  assert.equal(first.direction, -1);
  assert.equal(choiceNavigationDirection({ buttons: new Set(), move: { x: -.9, y: 0 } }, first.previous).direction, 0);
  assert.equal(choiceNavigationDirection({ buttons: new Set(), move: { x: 0, y: .8 } }, first.previous).direction, 1);
});

test('A confirms a choice only after the two-second lock and only on a fresh press', () => {
  const pad = { connected: true, mapping: 'standard', axes: [0, 0, 0, 0], buttons: Array.from({ length: 10 }, () => ({ pressed: false })) };
  pad.buttons[GAMEPAD_BUTTONS.confirm].pressed = true;
  const lockedFrame = readGamepadFrame([pad]);
  assert.equal(choiceFrameInput(lockedFrame, {}, 1, 3, true).confirm, false);

  const stillHeldAfterUnlock = readGamepadFrame([pad], lockedFrame.buttons);
  assert.equal(choiceFrameInput(stillHeldAfterUnlock, {}, 1, 3, false).confirm, false);

  pad.buttons[GAMEPAD_BUTTONS.confirm].pressed = false;
  const released = readGamepadFrame([pad], stillHeldAfterUnlock.buttons);
  pad.buttons[GAMEPAD_BUTTONS.confirm].pressed = true;
  const pressedAgain = readGamepadFrame([pad], released.buttons);
  assert.equal(choiceFrameInput(pressedAgain, {}, 1, 3, false).confirm, true);
});

test('returns a neutral frame when the controller disconnects', () => {
  const frame = readGamepadFrame([{ connected: false, axes: [1, 1], buttons: [{ pressed: true }] }], new Set([0]));
  assert.equal(frame.pad, null);
  assert.deepEqual(frame.move, { x: 0, y: 0 });
  assert.deepEqual([...frame.released], []);
});

test('home menu navigation clamps at both ends and advances once per directional edge', () => {
  assert.equal(moveMenuSelection(0, -1, 4), 0);
  assert.equal(moveMenuSelection(3, 1, 4), 3);
  assert.equal(moveMenuSelection(1, 1, 4), 2);
  const first = menuNavigationDirection({ buttons: new Set([13]), move: { x: 0, y: 0 } });
  assert.equal(first.direction, 1);
  assert.equal(menuNavigationDirection({ buttons: new Set([13]), move: { x: 0, y: 0 } }, first.previous).direction, 0);
  assert.equal(menuNavigationDirection({ buttons: new Set(), move: { x: 0, y: .8 } }, first.previous).direction, 1);
});

test('View opens trade anywhere inside the server-confirmed camp and never turns into a signal', () => {
  assert.equal(selectButtonAction({ inCamp: true }, { shopReady: true, cooldown: 0 }), 'open-trade');
  assert.equal(selectButtonAction({ inCamp: true }, { shopReady: false, cooldown: 0 }), 'wait-party');
  assert.equal(selectButtonAction({ inCamp: true }, { shopReady: true, cooldown: 4 }), 'cooldown');
  assert.equal(selectButtonAction({ inCamp: false }, { shopReady: true, cooldown: 0 }), 'return-to-camp');
  assert.equal(selectButtonAction(null, { shopReady: true, cooldown: 0 }), 'unavailable');
});

test('modal navigation covers all D-pad directions and left-stick axes by edge', () => {
  const down = modalNavigationDirection({ buttons: new Set([13]), move: { x: 0, y: 0 } });
  assert.equal(down.direction, 1);
  assert.equal(modalNavigationDirection({ buttons: new Set([13]), move: { x: 0, y: 0 } }, down.previous).direction, 0);
  assert.equal(modalNavigationDirection({ buttons: new Set([14]), move: { x: 0, y: 0 } }).direction, -1);
  assert.equal(modalNavigationDirection({ buttons: new Set(), move: { x: .9, y: 0 } }).direction, 1);
  assert.equal(modalNavigationDirection({ buttons: new Set(), move: { x: -.9, y: 0 } }).direction, -1);
});
