import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'
const source = readFileSync(new URL('../lib/client.js', import.meta.url), 'utf8')
const widget = readFileSync(new URL('../lib/gptniang-widget.js', import.meta.url), 'utf8')
function api() {
  let row
  vm.runInNewContext(source, { window: { __ModuleLoader__: { load(value) { row = value } } }, AbortController })
  return row.factory(() => ({})).__internals
}
const sample = { planType: 'plus', rateLimits: [
  { id: 'code_review', windows: [{ usedPercent: 80, windowSeconds: 604800 }] },
  { id: 'codex', windows: [{ usedPercent: 21.5, windowSeconds: 18000, resetsAt: 2000000000 }, { usedPercent: 63, windowSeconds: 604800, resetsAt: 2000500000 }] },
], credits: { privateField: 'not-for-widget' }, fetchedAt: 200 }
const tick = () => new Promise(resolve => setImmediate(resolve))
test('projects actual Codex windows, percent remaining and reset times without unrelated fields', () => {
  const data = api().normalizeQuota(sample)
  assert.equal(data.short.label, '5小时'); assert.equal(data.short.remainingPercent, 78.5)
  assert.equal(data.long.label, '每周'); assert.equal(data.long.remainingPercent, 37)
  assert.equal(data.long.resetsAt, 2000500000); assert.equal(data.planType, 'plus')
  assert.equal(data.credits, undefined)
  const missing = api().normalizeQuota({ rateLimits: [] })
  assert.equal(missing.short, null); assert.equal(missing.long, null, 'unknown is not invented 100%')
})
test('reads once when activated, coalesces pending calls, uses cache and honors manual force', async () => {
  let calls = 0; const packets = []; const forces = []
  const reader = api().createQuotaReader(async force => { calls++; forces.push(force); return { ok: true, value: sample } }, p => packets.push(p))
  await reader.read(); assert.equal(calls, 0)
  reader.setActive(true)
  const a = reader.read(); const b = reader.read(); assert.equal(a, b)
  await a; assert.equal(calls, 1); assert.equal(packets.at(-1).status, 'ready')
  await reader.read(); assert.equal(calls, 1)
  await reader.read(true); assert.equal(calls, 2); assert.equal(forces.at(-1), true)
  reader.dispose(); assert.equal(packets.at(-1).status, 'disabled')
})
test('model switch aborts in-flight quota read and discards late response', async () => {
  let resolve, signal; const packets = []
  const reader = api().createQuotaReader((_force, s) => { signal = s; return new Promise(r => { resolve = r }) }, p => packets.push(p))
  reader.setActive(true); await tick(); reader.setActive(false)
  assert.equal(signal.aborted, true)
  resolve({ ok: true, value: sample }); await tick()
  assert.equal(packets.at(-1).status, 'disabled'); assert.equal(packets.some(p => p.status === 'ready'), false)
})
test('login/server error is explicit and clears quota; never masquerades as DeepSeek balance', async () => {
  const packets = []
  const reader = api().createQuotaReader(async () => ({ ok: false, error: { message: 'not signed in' } }), p => packets.push(p))
  reader.setActive(true); await reader.read()
  assert.equal(packets.at(-1).status, 'error'); assert.equal(packets.at(-1).data, undefined)
  assert.match(packets.at(-1).message, /登录/)
  reader.dispose()
})
test('legacy display shows Codex short/weekly percentages, correct reset hint and unknown markers', () => {
  const start = widget.indexOf('function dshgnCodexQuota()'), end = widget.indexOf("window.addEventListener('dsh-gptniang/codex-quota'")
  const context = { window: { __dshGptniangCodexQuota: { status: 'ready', data: api().normalizeQuota(sample) } }, Date }
  vm.createContext(context); vm.runInContext(widget.slice(start, end), context)
  assert.equal(context.dshgnCodexWindowText('short'), '5小时剩余 78.5%')
  assert.equal(context.dshgnCodexWindowText('long'), '每周剩余 37%')
  assert.match(context.dshgnCodexResetText(), /^5小时 \d{2}:\d{2} · 每周 \d+月\d+日$/)
  assert.doesNotMatch(context.dshgnCodexResetText(), /后重置|分/)
  context.window.__dshGptniangCodexQuota = { status: 'ready', data: api().normalizeQuota({}) }
  assert.equal(context.dshgnCodexWindowText('short'), '短周期额度 --')
  context.window.__dshGptniangCodexQuota = { status: 'error', message: '请检查登录' }
  assert.equal(context.dshgnCodexResetText(), '请检查登录')
})
test('default refresh/render no longer request DeepSeek balance, local transcript scan or money animation', () => {
  const refresh = widget.slice(widget.indexOf('function refresh(manual) {'), widget.indexOf('var soundOn ='))
  assert.doesNotMatch(refresh, /fetch\(|BALANCE_URL|animateAmount|checkUsageAlerts/)
  assert.match(refresh, /__dshGptniangRefreshCodex/)
  const models = widget.slice(widget.indexOf('function loadApiModels(cb, force) {'), widget.indexOf('function apiModelsFetch(tries) {'))
  assert.doesNotMatch(models, /fetch\(|apiModelsFetch\(/)
  assert.match(source, /rpc\.call\('\/api', 'codex-subscription\/usage', \{ force \}, signal\)/)
})
