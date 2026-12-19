import assert from 'node:assert/strict';
import test from 'node:test';
import {activateAbility, createGame, snapshot, tick} from '../source/app/game.js';
import {StateDecoder, StateEncoder} from '../source/app/public/state-codec.js';

for (const [character, slot, duration] of [['gale', 'primary', 1.25], ['bloom', 'secondary', 1.5]]) {
  test(character + ' ' + slot + ' stays disabled until a recast succeeds', () => {
    const g = createGame({players: [{id: 'hero', character}], preset: 'stage', seed: 77});
    const p = g.players[0];
    const peers = [1, 2].map(version => ({encoder: new StateEncoder({version}), decoder: new StateDecoder()}));
    if (character === 'gale') assert.ok(activateAbility(g, p.id, 'utility'));
    assert.ok(activateAbility(g, p.id, slot));
    assert.equal(p.abilityCooldowns[slot], duration);
    let sawTail = false;
    for (let n = 0; n < 60; n++) {
      const actual = p.abilityCooldowns[slot];
      const state = snapshot(g);
      const accepted = activateAbility(g, p.id, slot);
      assert.equal(accepted, actual === 0);
      for (const {encoder, decoder} of peers) {
        const {frame, commit} = encoder.prepare(state, n * 1000 / 30);
        const shown = decoder.decode(JSON.parse(JSON.stringify(frame))).players[0];
        commit();
        assert.equal(shown.abilityCd, shown.abilityCooldowns.primary);
        const remaining = shown.abilityCooldowns[slot];
        // The HUD and keyboard both treat values at or below .05 s as ready.
        assert.equal(remaining <= .05, accepted, 'shown ' + remaining + 's, actual ' + actual + 's');
      }
      if (accepted) {
        assert.ok(sawTail);
        assert.equal(p.abilityCooldowns[slot], duration);
        return;
      }
      assert.equal(p.abilityCooldowns[slot], actual);
      if (actual < .5) sawTail = true;
      tick(g, 1 / 30);
    }
    assert.fail('ability did not become usable');
  });
}

test('all slots and legacy Q preserve positive cooldowns up to the next tenth', () => {
  const g = createGame({players: [{id: 'hero', character: 'gale'}], seed: 77});
  for (const [seconds, expected] of [[0, 0], [.0001, .1], [.05, .1], [.1, .1], [.49, .5], [.5, .5], [1.25, 1.3], [8, 8]]) {
    for (const slot of ['primary', 'secondary', 'utility']) g.players[0].abilityCooldowns[slot] = seconds;
    const view = snapshot(g).players[0];
    assert.equal(view.abilityCd, expected);
    assert.deepEqual(view.abilityCooldowns, {primary: expected, secondary: expected, utility: expected});
  }
});
