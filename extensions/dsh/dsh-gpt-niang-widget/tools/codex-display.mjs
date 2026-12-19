// Codex-only presentation changes. Runs after model-gate and keeps upstream sources intact.
export function codexDisplay(source) {
  function replace(a, b) { if (!source.includes(a)) throw Error('Codex display anchor missing: ' + a.slice(0, 80)); source = source.replace(a, b) }
  function section(start, end, replacement) {
    const a = source.indexOf(start), b = source.indexOf(end, a + start.length)
    if (a < 0 || b < 0) throw Error('Codex display section missing: ' + start)
    source = source.slice(0, a) + replacement + '\n' + source.slice(b)
  }
  const helpers = `
// Codex quota projection contains percentages/reset times only, never credentials.
function dshgnCodexQuota() { return window.__dshGptniangCodexQuota || { status: 'loading' } }
function dshgnCodexWindowText(which) {
  var q = dshgnCodexQuota()
  if (q.status === 'error') return 'Codex 额度暂不可用'
  var w = q.data && q.data[which]
  if (!w) return (which === 'short' ? '短周期额度' : '每周额度') + ' --'
  var remaining = Math.round(w.remainingPercent * 10) / 10
  return w.label + '剩余 ' + remaining + '%'
}
function dshgnCodexResetText() {
  var q = dshgnCodexQuota()
  if (q.status === 'error') return q.message || '请在 Codex 订阅插件中检查登录'
  if (q.status === 'loading') return '正在读取 Codex 额度…'
  var data = q.data || {}
  var parts = []
  // Absolute reset moment instead of a countdown: 5-hour window shows clock time, weekly shows date.
  if (data.short && Number.isFinite(data.short.resetsAt)) {
    var s = new Date(data.short.resetsAt * 1000)
    parts.push('5小时 ' + ('0' + s.getHours()).slice(-2) + ':' + ('0' + s.getMinutes()).slice(-2))
  }
  if (data.long && Number.isFinite(data.long.resetsAt)) {
    var l = new Date(data.long.resetsAt * 1000)
    parts.push('每周 ' + (l.getMonth() + 1) + '月' + l.getDate() + '日')
  }
  return parts.length ? parts.join(' · ') : '重置时间 --'
}
function dshgnCodexUpdated() {
  if (!dshgnModelAllowed()) return
  try { render() } catch (err) {}
}
window.addEventListener('dsh-gptniang/codex-quota', dshgnCodexUpdated)
`
  replace('window.__dshGptniangInit = true\n', 'window.__dshGptniangInit = true\n' + helpers)
  replace("img.alt = 'DeepSeek 余额'", "img.alt = 'GPT 娘 · Codex 额度'")
  // Smaller bubble text: upstream sizes targeted a large CNY balance number.
  replace('.dshgnv-label{font-size:calc(var(--dshgn-u) * 66)', '.dshgnv-label{font-size:calc(var(--dshgn-u) * 44)')
  replace('.dshgnv-amount{font-size:calc(var(--dshgn-u) * 128)', '.dshgnv-amount{font-size:calc(var(--dshgn-u) * 72)')
  replace('.dshgnv-hint{font-size:calc(var(--dshgn-u) * 56)', '.dshgnv-hint{font-size:calc(var(--dshgn-u) * 40)')
  replace('min-height:calc(var(--dshgn-u) * 64);line-height:1.15}', 'min-height:calc(var(--dshgn-u) * 46);line-height:1.15}')
  // Replace the DeepSeek default bubble: title, huge amount and green/red peak background boxes.
  section('function bubbleDefaultFirstModules() {', '\n// —— 第2次点击', `function bubbleDefaultFirstModules() {
  return codexFirstModules()
}
function codexFirstModules() {
  return [
    { type: 'text', text: 'Codex 额度', size: 3, bold: true, rgb: '', ul: false, italic: false, color: '' },
    { type: 'balance', size: 7, rgb: '', color: '', tpl: '{balance_ds}' },
    { type: 'today', size: 3, color: '#8a80a8', tpl: '{expense_ds}' },
    { type: 'peak', size: 2, bold: false, peakStyle: 'count', peakColor: '#8a80a8', offColor: '#8a80a8', tpl: '{countdown}' },
  ]
}
`)
  section('var BUBBLE_DEFAULT_ITEMS = [', '"kind":  "choice",', `var BUBBLE_DEFAULT_ITEMS = [
    {
        "kind":  "custom",
        "modules":  [
                        { "type": "text", "text": "Codex 额度", "size": 3, "bold": true, "rgb": "", "ul": false, "italic": false, "color": "" },
                        { "type": "balance", "size": 7, "rgb": "", "color": "", "tpl": "{balance_ds}", "bgRgb": "", "bg": "", "fontFamily": "", "bold": false },
                        { "type": "today", "size": 3, "color": "#8a80a8", "tpl": "{expense_ds}" },
                        { "type": "peak", "size": 2, "peakColor": "#8a80a8", "offColor": "#8a80a8", "tpl": "{countdown}", "peakRgb": "", "offRgb": "", "peakBgRgb": "", "peakBg": "", "offBgRgb": "", "offBg": "", "peakStyle": "count", "bold": false, "fontFamily": "" }
                    ]
    },
    {
        `)
  // Purge any remaining deprecated DeepSeek title in defaults.
  source = source.split('"DeepSeek 余额"').join('"Codex 额度"').split("'DeepSeek 余额'").join("'Codex 额度'")
  source = source.split("labelEl.textContent = 'DeepSeek 余额'").join("labelEl.textContent = 'Codex 额度'")
  replace("key: 'balance', label: '余额数值'", "key: 'balance', label: 'Codex 短周期额度'")
  replace("key: 'today', label: '今日已用'", "key: 'today', label: 'Codex 每周额度'")
  replace("key: 'peak', label: '峰谷时段'", "key: 'peak', label: '额度重置时间'")
  replace("key: 'nextpeak', label: '时段倒计时'", "key: 'nextpeak', label: '额度重置倒计时'")
  replace('function bubbleAmountText() {\n', "function bubbleAmountText() {\n  return dshgnCodexWindowText('short')\n")
  replace('function bubbleTodayText() {\n', "function bubbleTodayText() {\n  return dshgnCodexWindowText('long')\n")
  replace('function bubblePeakText(m) {\n', 'function bubblePeakText(m) {\n  return dshgnCodexResetText()\n')
  replace('function bubbleCountdownText() {\n', 'function bubbleCountdownText() {\n  return dshgnCodexResetText()\n')
  replace('function bubbleRowContentOf(mod) {\n', `function bubbleRowContentOf(mod) {
  if (mod && mod.type === 'balance') return { txt: dshgnCodexWindowText('short'), line: null }
  if (mod && mod.type === 'today') return { txt: dshgnCodexWindowText('long'), line: null }
  if (mod && (mod.type === 'peak' || mod.type === 'nextpeak')) return { txt: dshgnCodexResetText(), line: null }
`)
  replace('function bubbleRenderDefault() { restoreBubbleLines() }', `function bubbleRenderDefault() {
  var q = dshgnCodexQuota()
  bubbleRenderModules([
    { type: 'text', text: 'Codex 额度' + (q.data && q.data.planType ? ' · ' + q.data.planType : ''), size: 3 },
    { type: 'balance', size: 4 }, { type: 'today', size: 4 }, { type: 'peak', size: 2 }
  ])
}`)
  section('function render() {', 'function express() {', `function render() {
  if (costBubbleActive) return
  labelEl.textContent = 'Codex 额度'
  amountEl.textContent = dshgnCodexWindowText('short')
  if (bubbleRandomActive && bubbleRandomLines) applyBubbleLines(bubbleRandomLines)
  else setHint(dshgnCodexWindowText('long'))
  if (bubbleShown && bubbleScene && bubbleScene.kind === 'normal') bubbleRenderDefault()
  else if (bubbleShown && bubbleScene && bubbleScene.kind === 'custom' && bubbleLiveMods) bubbleRenderModules(bubbleLiveMods)
}`)
  section('function refresh(manual) {', 'var soundOn =', `function refresh(manual) {
  if (!dshgnModelAllowed()) return
  if (typeof window.__dshGptniangRefreshCodex === 'function') {
    Promise.resolve(window.__dshGptniangRefreshCodex(manual === true)).catch(function () {})
  }
  render()
}`)
  // Do not perform any DeepSeek balance lookup, local Codex transcript scan or money alerts.
  section('function loadApiModels(cb, force) {', 'function apiModelsFetch(tries) {', `function loadApiModels(cb, force) {
  apiModelsLoaded = true
  apiModelsLoading = false
  apiModelsError = ''
  if (typeof cb === 'function') cb({ ok: true, models: [] })
}`)
  replace('function pollLastTurn() {\n', 'function pollLastTurn() {\n  return // Codex subscription quotas are not a CNY per-turn charge.\n')
  replace('function showCostBubble(amount) {\n', 'function showCostBubble(amount) {\n  return // Never present DeepSeek-priced turn costs as Codex usage.\n')
  // Pet click must not force a quota request: reuse the shared cache, refresh happens on the timer.
  replace('    gptniangClick()\n    refresh(true)\n    return', '    gptniangClick()\n    return')
  // Manual bubbles stay open until the user clicks again instead of disappearing after 5s.
  replace("sceneOpen('random', function () { bubbleRenderRandom(lines) }, BUBBLE_MS)", "sceneOpen('random', function () { bubbleRenderRandom(lines) }, 0)")
  replace("sceneOpen('custom', function () { bubbleRenderModules(item.modules || []) }, BUBBLE_MS)", "sceneOpen('custom', function () { bubbleRenderModules(item.modules || []) }, 0)")
  replace("sceneOpen('normal', bubbleRenderDefault, BUBBLE_MS)", "sceneOpen('normal', bubbleRenderDefault, 0)")
  return source
}
