import assert from 'node:assert/strict';
import test from 'node:test';
import {createGame, setInput, snapshot, tick} from '../source/app/game.js';
import {StateDecoder, StateEncoder} from '../source/app/public/state-codec.js';

const dt = 1 / 30;
const stage = () => createGame({players: [{id: 'hero', character: 'shade'}], preset: 'stage', seed: 77});

function pressDash(g) {
  // Space can be pressed and released between two server ticks.
  assert.ok(setInput(g, 'hero', {dash: true}));
  assert.ok(setInput(g, 'hero', {dash: false}));
  assert.ok(g.players[0].dashQueued);
  tick(g, dt);
  assert.equal(g.players[0].dashQueued, false);
}

test('the first ready dash snapshot allows a second dash in both protocols', () => {
  const g = stage(), p = g.players[0];
  const peers = [1, 2].map(version => ({encoder: new StateEncoder({version}), decoder: new StateDecoder()}));
  pressDash(g);
  assert.equal(p.dashCd, 1.9);
  assert.equal(p.dashTime, .19 - dt);
  assert.equal(p.invulnerable, .8);
  let sawTail = false;
  for (let n = 0; n < 65; n++) {
    const state = snapshot(g);
    for (const {encoder, decoder} of peers) {
      const {frame, commit} = encoder.prepare(state, n * 1000 * dt);
      const shown = decoder.decode(JSON.parse(JSON.stringify(frame))).players[0].dashCd;
      commit();
      // The HUD, touch button and keyboard buffer all use this threshold.
      assert.equal(shown <= .05, p.dashCd === 0, 'shown ' + shown + 's, actual ' + p.dashCd + 's');
      if (shown === .1) sawTail = true;
    }
    if (state.players[0].dashCd <= .05) {
      assert.ok(sawTail);
      pressDash(g);
      assert.equal(p.dashCd, 1.9);
      assert.equal(p.dashTime, .19 - dt);
      assert.equal(p.invulnerable, .8);
      return;
    }
    tick(g, dt);
  }
  assert.fail('dash never became available');
});

test('a raw dash input during cooldown cannot restart or extend the dash', () => {
  const g = stage(), p = g.players[0];
  pressDash(g);
  for (let i = 0; i < 43; i++) tick(g, dt);
  const left = p.dashCd;
  assert.ok(left > .4 && left < .5);
  pressDash(g);
  assert.equal(p.dashCd, left - dt);
  assert.ok(p.dashTime <= 0);
  assert.equal(p.invulnerable, 0);
});

test('a sub-frame dash remainder never disappears from the snapshot', () => {
  const g = stage(), p = g.players[0];
  for (const [seconds, expected] of [[0, 0], [.001, .1], [.05, .1], [.1, .1], [.18, .2], [.49, .5], [1.9, 1.9]]) {
    p.dashCd = seconds;
    assert.equal(snapshot(g).players[0].dashCd, expected);
    assert.equal(p.dashCd, seconds);
  }
});
