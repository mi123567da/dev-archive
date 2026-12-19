import assert from 'node:assert/strict';
import test from 'node:test';
import {createGame, snapshot, spawnEnemy, tick} from '../source/app/game.js';
import {REGIONS} from '../source/app/public/world.js';
import {StateDecoder, StateEncoder} from '../source/app/public/state-codec.js';

const groups = ['players', 'enemies', 'pets', 'projectiles', 'pickups', 'effects'];
const state = (enemies = []) => ({players: [], enemies, pets: [], projectiles: [], pickups: [], effects: []});
const wire = value => JSON.parse(JSON.stringify(value));

function send(encoder, value, now) {
  const {frame, commit} = encoder.prepare(value, now);
  const packet = wire(frame);
  commit();
  return packet;
}

// Stagger summer volleys so the game itself fills both caps. Sample 30 Hz ticks at 20 Hz.
function* battleSnapshots() {
  const game = createGame({preset: 'stage', difficulty: 'nightmare', seed: 42,
    players: [{id: 'a'}, {id: 'b', character: 'gale'}]});
  const region = REGIONS.find(r => r.id === 'summer');
  game.enemies.length = 0;
  for (let i = 0; i < 240; i++) {
    const angle = 3 * Math.PI / 2 + (i % 24 - 11.5) * .05;
    const radius = 450 + Math.floor(i / 24) * 35;
    const enemy = spawnEnemy(game, 'ranged', {region,
      x: 2400 + radius * Math.cos(angle), y: 1390 + radius * Math.sin(angle)});
    enemy.attackCd = Math.max(0, (i - 149) / 60);
  }
  for (let t = 1; t <= 48; t++) {
    tick(game, 1 / 30);
    if (t % 3 !== 2) yield snapshot(game);
  }
}

test('both protocols reconstruct a moving, full-capacity game from the wire', () => {
  const peers = [1, 2].map(version => ({encoder: new StateEncoder({version}), decoder: new StateDecoder()}));
  let index = 0;
  for (const value of battleSnapshots()) {
    assert.equal(value.enemies.length, 240);
    assert.equal(value.projectiles.length, 420);
    const expected = JSON.parse(JSON.stringify(value, (_, v) => typeof v === 'number' ? Math.round(v * 1000) / 1000 : v));
    for (const group of groups) for (const entity of expected[group]) {
      for (const key of Object.keys(entity)) if (entity[key] === null) delete entity[key];
    }
    for (const {encoder, decoder} of peers) {
      const frame = send(encoder, value, index * 50);
      assert.equal(frame.seq, index + 1);
      if (index && frame.base !== null) assert.ok(frame.groups.projectiles[0].length > 0);
      assert.deepEqual(decoder.decode(frame), expected);
    }
    index++;
  }
  assert.equal(index, 32);
});

for (const version of [1, 2]) {
  test(`v${version} skips sparse slots during schema discovery and preserves their wire positions`, () => {
    const encoder = new StateEncoder({version});
    const frame = send(encoder, state([, {id: 1, x: null}]), 0);
    assert.deepEqual(Object.keys(frame.keys), groups);
    assert.deepEqual(frame.keys.enemies, ['id', 'x']);
    assert.deepEqual(frame.groups.enemies, [null, [1, null]]);
  });

  test(`v${version} preserves field order, nulls, removals and dictionary growth`, () => {
    const encoder = new StateEncoder({version}), decoder = new StateDecoder();
    const first = send(encoder, {...state([{x: 1.23456, id: 'a', gone: undefined}, {id: 'b', hp: 3}]),
      boss: {hp: 7}, note: null}, 0);
    assert.deepEqual(first.keys.enemies, ['id', 'x', 'hp']);
    assert.deepEqual(first.groups.enemies, [['a', 1.235, null], ['b', null, 3]]);
    assert.equal(first.metaDelta, version === 2 ? false : undefined);
    decoder.decode(first);

    // A rejected send must not consume a sequence number, extend the schema or change the baseline.
    encoder.prepare(state([{id: 'a', x: 9, transient: true}]), 10);
    const second = send(encoder, {...state([{id: 'a', x: 1.2351, hp: null}, {id: 'c', hp: 0}]), note: null}, 50);
    assert.equal(second.seq, 2);
    assert.equal(second.base, 1);
    assert.ok(!('keys' in second));
    assert.deepEqual(second.groups.enemies, [[['a', [2, null]], ['c', [1, null, 2, 0]]], ['b']]);
    assert.deepEqual(second.meta, version === 2 ? {} : {note: null});
    assert.deepEqual(second.removedMeta, version === 2 ? ['boss'] : undefined);
    assert.deepEqual(decoder.decode(second), {...state([{id: 'a', x: 1.235}, {id: 'c', hp: 0}]), note: null});

    const third = send(encoder, state([{id: 'a', x: NaN}, {id: 'c', flag: false, kind: '冰'}]), 100);
    assert.deepEqual(third.keys.enemies, ['id', 'x', 'hp', 'flag', 'kind']);
    assert.equal(third.base, version === 2 ? 2 : null);
    assert.deepEqual(third.groups.enemies, version === 2
      ? [[['a', [1, null, 2, null]], ['c', [2, null, 3, false, 4, '冰']]], []]
      : [['a', null, null, null, null], ['c', null, null, false, '冰']]);
    assert.deepEqual(decoder.decode(third), state([{id: 'a'}, {id: 'c', flag: false, kind: '冰'}]));
    const empty = send(encoder, state(), 150);
    assert.deepEqual(empty.groups.enemies, [[], ['a', 'c']]);
    assert.deepEqual(decoder.decode(empty), state());
  });

  test(`v${version} rejects gaps and stale deltas until a full frame or reconnect`, () => {
    const encoder = new StateEncoder({version}), decoder = new StateDecoder();
    const interval = version === 2 ? 15000 : 2000;
    const value = state([{id: 1, x: 0}]);
    decoder.decode(send(encoder, value, 0));
    value.enemies[0].x++;
    send(encoder, value, 50); // Committed but lost in transit.
    const gap = send(encoder, value, interval - 1);
    assert.equal(gap.base, 2);
    assert.equal(decoder.decode(gap), null);
    assert.equal(decoder.seq, 1);
    const full = send(encoder, value, interval);
    assert.equal(full.base, null);
    assert.equal(full.seq, 4);
    assert.deepEqual(decoder.decode(full), value);
    const delta = send(encoder, value, interval + 50);
    assert.deepEqual(decoder.decode(delta), value);
    assert.equal(decoder.decode(delta), null);
    decoder.reset();
    assert.equal(decoder.decode(delta), null);
    encoder.reset();
    const fresh = send(encoder, state(), interval + 100);
    assert.equal(fresh.seq, 1);
    assert.equal(fresh.base, null);
    assert.deepEqual(fresh.keys.enemies, ['id']);
    assert.deepEqual(decoder.decode(fresh), state());
  });
}

test('v2 compares normalized nested values in JSON key order and isolates committed data', () => {
  const encoder = new StateEncoder({version: 2});
  const value = {...state([{id: 'a', data: [{x: 1, y: 2}]}]), config: {items: [undefined, -0, Infinity]}};
  send(encoder, value, 0);
  value.config.items = [null, 0, null];
  value.enemies[0].data[0].x = 1.0001;
  const same = send(encoder, value, 50);
  assert.deepEqual(same.meta, {});
  assert.deepEqual(same.groups.enemies, [[], []]);
  value.config.items[0] = false;
  value.enemies[0].data[0] = {y: 2, x: 1};
  const changed = send(encoder, value, 100);
  assert.deepEqual(changed.meta, {config: {items: [false, 0, null]}});
  assert.deepEqual(changed.groups.enemies, [[['a', [1, [{y: 2, x: 1}]]]], []]);
});
