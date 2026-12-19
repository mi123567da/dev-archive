import test from 'node:test';
import assert from 'node:assert/strict';
import { iconMarkup } from '../public/choice-icons.js';

test('shadow orb uses the shared magic-core icon', () => {
  const html = iconMarkup({ skillId: 'shadowOrb' }, '◉');
  assert.match(html, /choice-icon-orb/);
  assert.match(html, /aria-hidden="true"/);
  assert.doesNotMatch(html, /◉/);
  assert.match(iconMarkup({ id: 'level:shadowOrb' }), /choice-icon-orb/);
  assert.match(iconMarkup({ name: '影弹' }), /choice-icon-orb/);
});

test('dragon and dog choices use the existing atlas CSS classes', () => {
  assert.match(iconMarkup({ kind: 'pet', petId: 'dragon' }, '♨'), /choice-icon-dragon/);
  assert.match(iconMarkup({ kind: 'pet', petId: 'dog' }, '🐕'), /choice-icon-dog/);
  assert.match(iconMarkup({ petId: 'dragon' }), /aria-hidden="true"/);
});

test('unknown choices fall back to the supplied glyph', () => {
  const html = iconMarkup({ id: 'perk:power' }, '✧');
  assert.match(html, /choice-icon/);
  assert.match(html, /✧/);
  assert.doesNotMatch(html, /choice-icon-orb|choice-icon-dragon|choice-icon-dog/);
});

test('fallback glyph text is HTML escaped and IDs cannot inject markup', () => {
  const html = iconMarkup({ skillId: 'shadowOrb" onmouseover="alert(1)' }, '<img src=x onerror=alert(1)>');
  assert.doesNotMatch(html, /onmouseover|<img/);
  assert.match(html, /&lt;img src=x onerror=alert\(1\)&gt;/);
});
