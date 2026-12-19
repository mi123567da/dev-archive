import assert from 'node:assert/strict';
import test from 'node:test';
import {createGame, snapshot} from '../source/app/game.js';
import * as hud from '../source/app/public/hud.js';

test('HUD shows rounded health without changing snapshot precision or thresholds', () => {
  const g = createGame({players: [{id: 'lead', character: 'blade'}], seed: 7});
  g.players[0].hp = g.players[0].maxHp = 320.80000000000007;
  const p = Object.freeze(snapshot(g).players[0]);
  assert.equal(p.hp, 321);
  assert.equal(p.maxHp, 320.80000000000007);
  assert.equal(hud.healthLabel(p), '321 / 321');
  assert.equal(hud.healthLabel({hp: 12345.4, maxHp: 54321.7}), '12345 / 54322');
  assert.equal(hud.healthLabel({hp: 259.2, maxHp: 260.8}, '/'), '259/261');
  assert.equal(hud.healthLabel({hp: 9877, maxHp: 9876.49}), '9876 / 9876');
  assert.equal(hud.healthLabel({hp: 0, maxHp: 99.5}), '0 / 100');
  assert.equal(hud.hpState({hp: 96, maxHp: 320.4}), 'critical');
  assert.equal(hud.hpState({hp: 60, maxHp: 100.49}), 'hurt');
});

test('player card updates the label only, retaining shield and rescue rules', () => {
  const doc = {createElement: () => ({
    ownerDocument: doc, children: [], style: {}, classList: {toggle() {}},
    append(...nodes) { this.children.push(...nodes); }
  })};
  const root = doc.createElement();
  const update = hud.createPlayerHud(root);
  const p = {id: 'lead', name: '旅人甲', hp: 144, maxHp: 320.80000000000007, level: 6};
  update([p], p.id);
  const [title, track, label] = root.children[0].children;
  assert.equal(label.textContent, '144 / 321');
  assert.equal(title.children[0].children[0].textContent, '旅人甲 · 你');
  for (const bar of track.children) assert.equal(bar.style.width, `${p.hp / p.maxHp * 100}%`);
  update([{...p, hp: 144.2, shield: 18.1}], p.id);
  assert.equal(label.textContent, '144 / 321 · 护盾 19');
  update([{...p, dead: true, reviveProgress: 76.9, reviveRequired: 220}], p.id);
  assert.equal(label.textContent, '救援 76 / 220');
  for (const bar of track.children) assert.equal(bar.style.width, `${76.9 / 220 * 100}%`);
});
