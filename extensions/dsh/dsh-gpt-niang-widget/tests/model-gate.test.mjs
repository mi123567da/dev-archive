import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'
const source = readFileSync(new URL('../lib/client.js', import.meta.url), 'utf8')
const widget = readFileSync(new URL('../lib/gptniang-widget.js', import.meta.url), 'utf8')
function store(value) { const subs = new Set(); return { getSnapshot: () => value, subscribe(fn) { subs.add(fn); return () => subs.delete(fn) }, set(next) { value = next; for (const f of subs) f() }, subs } }
function setup() {
  let registration, component, cleanup
  const window = { dispatchEvent() {}, __ModuleLoader__: { load(value) { registration = value } } }
  const React = { useEffect(fn) { cleanup?.(); cleanup = fn() } }
  vm.runInNewContext(source, { window, setTimeout, clearTimeout, AbortController, CustomEvent: class {} })
  const plugin = registration.factory(name => { assert.equal(name, 'react'); return React })
  return { plugin, window, mount(ctx, id) {
    plugin.apply({ ...ctx, slots: { inject(_, fn) { fn() }, register(options, Component) { assert.equal(options.id, 'gptniang-model-observer'); component = Component; return () => {} } } })
    component({ sessionId: id })
  }, switch(id) { component({ sessionId: id }) }, unmount() { cleanup?.() } }
}
const snap = (provider, model, name) => ({ status: 'ready', current: { provider, model }, groups: [{ id: provider, models: [{ id: model, name }] }] })
test('GPT 6.1 Sol and GPT/Codex families recognized; no provider-only false positives', () => {
  const { plugin } = setup(); const detect = plugin.__internals.isGptSelection
  for (const id of ['gpt-6.1-sol', 'GPT6.1Sol', 'openai/gpt-6.1-sol', 'codex-mini-latest']) assert.equal(detect(snap('openai-codex', id)), true)
  assert.equal(detect(snap('custom', 'alias', 'GPT 6.1 Sol')), true)
  for (const id of ['deepseek-v4', 'claude-opus', 'gemini-pro', 'notgpt-6']) assert.equal(detect(snap('openai-codex', id)), false)
  assert.equal(detect(null), false)
})
test('visible composer session drives eligibility, not a global/default or background session', () => {
  const env = setup(); const a = store(snap('openai-codex', 'gpt-6.1-sol')); const b = store(snap('deepseek-account', 'deepseek-flash'))
  const ctx = { modelDirectories: { directoryFor(id) { return { store: id === 'a' ? a : b } } } }
  env.mount(ctx, 'a'); assert.equal(env.window.__dshGptniangModelEligible, true)
  assert.equal(env.window.__dshGptniangModelStatus.source, 'visible-session')
  env.switch('b'); assert.equal(env.window.__dshGptniangModelEligible, false); assert.equal(a.subs.size, 0)
  a.set(snap('openai-codex', 'gpt-6.1-sol')); assert.equal(env.window.__dshGptniangModelEligible, false)
  b.set(snap('custom', 'gpt-6.1-sol')); assert.equal(env.window.__dshGptniangModelEligible, true)
  b.set({ ...b.getSnapshot(), status: 'loading' }); assert.equal(env.window.__dshGptniangModelEligible, false)
  b.set(snap('custom', 'gpt-6.1-sol')); assert.equal(env.window.__dshGptniangModelEligible, true)
  env.unmount(); assert.equal(b.subs.size, 0); assert.equal(env.window.__dshGptniangModelEligible, false)
})
test('directory startup race retries and cancellation cleans all subscriptions/timers', () => {
  const { plugin } = setup(); const callbacks = new Map(); let index = 0, ready = false; const values = []
  const data = store(snap('openai-codex', 'gpt-6.1-sol'))
  const stop = plugin.__internals.watchDirectory({ modelDirectories: { directoryFor() { if (!ready) throw Error('not ready'); return { store: data } } } }, 'visible', value => values.push(value), { set(fn) { callbacks.set(++index, fn); return index }, clear(id) { callbacks.delete(id) } })
  assert.equal(values.at(-1).eligible, false); assert.equal(callbacks.size, 1)
  ready = true; const fn = [...callbacks.values()][0]; callbacks.clear(); fn(); assert.equal(values.at(-1).eligible, true)
  stop(); assert.equal(data.subs.size, 0); assert.equal(values.at(-1).eligible, false)
})
test('legacy widget waits for GPT and initializes only once', () => {
  const handlers = new Map(); let starts = 0
  const window = { addEventListener(type, fn) { handlers.set(type, fn) } }
  const code = widget.slice(0, widget.indexOf('function dshgnInit()'))
  vm.runInNewContext(code + '\nfunction dshgnInit(){ start(); }\ndshgnTryStart(true);\n})();', { window, document: { getElementById: () => ({ querySelector: () => ({}) }) }, setInterval() {}, start() { starts++ } })
  assert.equal(starts, 0)
  window.__dshGptniangModelEligible = true; handlers.get('dsh-gptniang/model-eligibility')(); assert.equal(starts, 1)
  window.__dshGptniangModelEligible = false; handlers.get('dsh-gptniang/model-eligibility')()
  window.__dshGptniangModelEligible = true; handlers.get('dsh-gptniang/model-eligibility')(); assert.equal(starts, 1)
})
test('switching away masks every owned pet node and pauses sound without changing user display preference', () => {
  let allowed = false, suspended = 0; const attrs = new Map()
  const node = { style: { display: 'none' }, setAttribute(k,v) { attrs.set(k,v) }, removeAttribute(k) { attrs.delete(k) } }
  const context = { node, dshgnModelAllowed: () => allowed, dshgnvAudioSuspendNow() { suspended++ } }
  vm.createContext(context)
  vm.runInContext(widget.slice(widget.indexOf('var dshgnBodyNodes = []'), widget.indexOf('function dshgnBodyAppend')) + '\ndshgnBodyNodes.push(node);', context)
  context.dshgnApplyModelVisibility(); assert.equal(attrs.get('data-dshgn-model-blocked'), 'true'); assert.equal(suspended, 1)
  allowed = true; context.dshgnApplyModelVisibility(); assert.equal(attrs.size, 0); assert.equal(node.style.display, 'none')
  assert.match(widget, /\[data-dshgn-model-blocked="true"\]\{display:none!important\}/)
})
