import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const client = fs.readFileSync(new URL('../lib/client.js', import.meta.url), 'utf8');
const legacy = fs.readFileSync(new URL('../assets/whale-widget.js', import.meta.url), 'utf8');
function loadPlugin(extras = {}) {
  let plugin;
  const window = { __ModuleLoader__: { load(row) { plugin = row.factory(); } }, ...extras.window };
  vm.runInNewContext(client, { ...extras, window, CustomEvent: class { constructor(type, data) { this.type = type; this.detail = data.detail; } } });
  return { plugin, window };
}
const { isDeepSeekSelection, watchEligibility } = loadPlugin().plugin.__internals;
function snapshot(provider, model, name) {
  return { current: { provider, model }, groups: [{ id: provider, models: [{ id: model, name }] }] };
}
function store(value) {
  const listeners = new Set();
  return { getSnapshot: () => value, subscribe(fn) { listeners.add(fn); return () => listeners.delete(fn); }, set(next) { value = next; for (const fn of [...listeners]) fn(); }, listeners };
}
function timers() {
  const pending = new Map(); let next = 0;
  return { set(fn) { pending.set(++next, fn); return next; }, clear(id) { pending.delete(id); }, run() { const all = [...pending.values()]; pending.clear(); all.forEach(fn => fn()); }, pending };
}
test('exact provider whitelist and model/catalog DeepSeek identity; unknown fails closed', () => {
  for (const provider of ['deepseek', 'deepseek-account', 'deepseek-official', 'DEEPSEEK-ACCOUNT']) assert.equal(isDeepSeekSelection(snapshot(provider, 'flash')), true);
  for (const model of ['deepseek-v4-flash', 'deepseek/deepseek-r1', 'org/DeepSeekV4', 'deepseek', 'openrouter/DeepSeek-R1']) assert.equal(isDeepSeekSelection(snapshot('custom', model)), true);
  assert.equal(isDeepSeekSelection(snapshot('custom', 'alias', 'DeepSeek V4 Flash')), true);
  assert.equal(isDeepSeekSelection(snapshot('custom', 'gpt', 'DeepSeek-compatible endpoint')), false);
  assert.equal(isDeepSeekSelection(snapshot('custom', 'deepseek-compatible-gpt')), false);
  for (const [provider, model] of [['openai-codex', 'gpt-6.1'], ['anthropic', 'claude'], ['google', 'gemini'], ['deepseek-compatible', 'gpt-4'], ['my-deepseek-endpoint', 'gpt'], ['custom', 'notdeepseek-v4']]) assert.equal(isDeepSeekSelection(snapshot(provider, model)), false, provider + '/' + model);
  for (const s of [null, {}, { current: null }, snapshot('', 'deepseek'), snapshot('deepseek', ''), { groups: snapshot('deepseek', 'x').groups }]) assert.equal(isDeepSeekSelection(s), false);
  const unrelated = snapshot('custom', 'gpt', 'GPT');
  unrelated.groups.push({ id: 'other', models: [{ id: 'gpt', name: 'DeepSeek V4' }] });
  assert.equal(isDeepSeekSelection(unrelated), false, 'catalog name must belong to exact provider/model');
});
test('active-session and model switches react immediately; background sessions cannot show pet', () => {
  const active = store({ key: 'a' });
  const a = store(snapshot('deepseek-account', 'deepseek-flash'));
  const b = store(snapshot('openai-codex', 'gpt-6.1'));
  const loaded = []; const values = [];
  const ctx = { uiSession: { current: active }, modelDirectories: { directoryFor(id) { return { store: id === 'a' ? a : b, load() { loaded.push(id); } }; } } };
  const dispose = watchEligibility(ctx, value => values.push(value), timers());
  assert.equal(values.at(-1), true);
  a.set(snapshot('anthropic', 'claude')); assert.equal(values.at(-1), false);
  a.set(snapshot('deepseek-official', 'flash')); assert.equal(values.at(-1), true);
  active.set({ key: 'b' }); assert.equal(values.at(-1), false);
  assert.equal(a.listeners.size, 0);
  a.set(snapshot('deepseek', 'deepseek-v4')); assert.equal(values.at(-1), false);
  b.set(snapshot('google', 'gemini')); assert.equal(values.at(-1), false);
  b.set(snapshot('custom', 'alias', 'DeepSeek V4')); assert.equal(values.at(-1), true);
  active.set({ key: undefined }); assert.equal(values.at(-1), false);
  assert.equal(b.listeners.size, 0);
  active.set({ key: 'a' }); assert.equal(values.at(-1), true);
  dispose(); assert.equal(values.at(-1), false);
  assert.equal(active.listeners.size, 0); assert.equal(a.listeners.size, 0);
  const count = values.length; a.set(snapshot('deepseek', 'deepseek-v4')); assert.equal(values.length, count);
  assert.deepEqual(loaded, ['a', 'b', 'a']);
});
test('directory boot race retries and load publications; disposal clears retry', () => {
  const active = store({ key: 'a' }); const d = store({ current: null }); const clock = timers();
  let ready = false; const values = [];
  const ctx = { uiSession: { current: active }, modelDirectories: { directoryFor() { if (!ready) throw new Error('scope not ready'); return { store: d, load() { d.set(snapshot('deepseek', 'deepseek-v4')); } }; } } };
  const dispose = watchEligibility(ctx, v => values.push(v), clock);
  assert.equal(values.at(-1), false); assert.equal(clock.pending.size, 1);
  ready = true; clock.run(); assert.equal(values.at(-1), true);
  d.set({ current: null }); assert.equal(values.at(-1), false);
  ready = false; active.set({ key: 'b' }); assert.equal(clock.pending.size, 1);
  dispose(); assert.equal(clock.pending.size, 0); assert.equal(d.listeners.size, 0);
});
test('bridge owns its subscriptions and hides on plugin disposal', () => {
  const active = store({ key: 'a' }); const d = store(snapshot('deepseek', 'v4')); const events = [];
  const env = loadPlugin({ window: { dispatchEvent(event) { events.push(event); } }, setTimeout, clearTimeout });
  let dispose;
  env.plugin.apply({ uiSession: { current: active }, modelDirectories: { directoryFor: () => ({ store: d }) }, effect(fn) { dispose = fn(); } });
  assert.equal(env.window.__dshWhaleModelEligible, true);
  dispose(); assert.equal(env.window.__dshWhaleModelEligible, false);
  assert.equal(active.listeners.size, 0); assert.equal(d.listeners.size, 0);
  assert.equal(events.at(-1).detail.allowed, false);
});
test('legacy startup fails closed, activates once, then restores without reinitializing settings', () => {
  const handlers = new Map(); let starts = 0;
  const window = { addEventListener(type, fn) { handlers.set(type, fn); } };
  const sandbox = { window, document: { getElementById() { return { querySelector() { return {}; } }; } }, setInterval() {}, clearInterval() {}, MutationObserver: undefined };
  const prefix = legacy.slice(0, legacy.indexOf('function dshwInit()'));
  vm.runInNewContext(prefix + '\nfunction dshwInit(){ countStart(); }\ndshwTryStart(true);\n})();', { ...sandbox, countStart() { starts++; } });
  assert.equal(starts, 0);
  window.__dshWhaleModelEligible = true; handlers.get('dsh-whale/model-eligibility')(); assert.equal(starts, 1);
  window.__dshWhaleModelEligible = false; handlers.get('dsh-whale/model-eligibility')();
  window.__dshWhaleModelEligible = true; handlers.get('dsh-whale/model-eligibility')(); assert.equal(starts, 1);
});
test('owned node visibility masks and restores without changing user display settings', () => {
  let allowed = false; let suspended = 0;
  const attrs = new Map(); const node = { style: { display: 'none' }, setAttribute(k,v) { attrs.set(k,v); }, removeAttribute(k) { attrs.delete(k); } };
  const slice = legacy.slice(legacy.indexOf('var dshwBodyNodes = []'), legacy.indexOf('// v789（issue #179）：输入法组字期间'));
  const ctx = { dshwModelAllowed: () => allowed, dshwvAudioSuspendNow() { suspended++; } };
  vm.createContext(ctx); vm.runInContext(slice + '\ndshwBodyNodes.push(node);', Object.assign(ctx, { node }));
  ctx.dshwApplyModelVisibility(); assert.equal(attrs.get('data-dshw-model-blocked'), 'true'); assert.equal(suspended, 1);
  allowed = true; ctx.dshwApplyModelVisibility(); assert.equal(attrs.has('data-dshw-model-blocked'), false);
  assert.equal(node.style.display, 'none', 'existing user-hidden display stays hidden');
  assert.ok(legacy.includes('[data-dshw-model-blocked="true"]{display:none!important}'));
});
