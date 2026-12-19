window.__ModuleLoader__.load({
  id: 'dsh-gpt-niang-widget',
  factory: function (require) {
    const React = require('react')
    function isGptSelection(snapshot) {
      const current = snapshot?.current
      // An unresolved selection is not a provider statement: blanking here is silent.
      if (!current?.provider || !current?.model) return true
      const id = String(current.model).split('/').at(-1)
      if (/^(?:gpt(?:[-._\d]|$)|codex(?:[-._\d]|$)|o[134](?:[-._\d]|$)|gemini(?:[-._\d]|$))/i.test(id)) return true
      const model = snapshot.groups?.find(g => g.id === current.provider)?.models?.find(m => m.id === current.model)
      return typeof model?.name === 'string' && /^(?:chat)?gpt(?:[\s._-]|\d|$)/i.test(model.name)
    }
    function normalizeQuota(value) {
      const native = value?.rateLimits?.find(limit => limit.id === 'codex')
      const windows = (native?.windows || []).filter(w => typeof w.usedPercent === 'number' && w.usedPercent >= 0 && w.usedPercent <= 100 && Number.isFinite(w.windowSeconds) && w.windowSeconds > 0).map(w => {
        const hours = w.windowSeconds / 3600
        const days = w.windowSeconds / 86400
        const label = w.windowSeconds === 604800 ? '每周' : (hours < 24 ? hours + '小时' : days + '天')
        return { usedPercent: w.usedPercent, remainingPercent: 100 - w.usedPercent, windowSeconds: w.windowSeconds, label, ...(Number.isFinite(w.resetsAt) ? { resetsAt: w.resetsAt } : {}) }
      }).sort((a, b) => a.windowSeconds - b.windowSeconds)
      return { planType: typeof value?.planType === 'string' ? value.planType : '', short: windows.find(w => w.windowSeconds < 86400) ?? null, long: windows.filter(w => w.windowSeconds >= 86400).at(-1) ?? null, fetchedAt: Number.isFinite(value?.fetchedAt) ? value.fetchedAt : Date.now() }
    }
    function createQuotaReader(call, publish) {
      let active = false, generation = 0, controller = null, pending = null, cached = null, cachedAt = 0
      function read(force = false) {
        if (!active) return Promise.resolve()
        if (pending) return pending
        if (!force && cached && Date.now() - cachedAt < 120000) return Promise.resolve(cached)
        const version = generation
        controller = new AbortController()
        const signal = controller.signal
        publish({ status: 'loading' })
        pending = Promise.resolve().then(() => {
          if (!active || version !== generation || signal.aborted) return
          return call(force, signal)
        }).then(result => {
          if (!active || version !== generation || signal.aborted) return
          if (!result?.ok) throw new Error(result?.error?.message || '无法读取 Codex 额度')
          const data = normalizeQuota(result.value)
          cached = data; cachedAt = Date.now()
          publish({ status: 'ready', data })
          return data
        }).catch(error => {
          if (active && version === generation && !signal.aborted) {
            cached = null; cachedAt = 0
            publish({ status: 'error', message: 'Codex 额度读取失败，请检查订阅插件登录状态' })
          }
        }).finally(() => { if (version === generation) pending = null })
        return pending
      }
      return { read, setActive(next) {
        next = next === true
        if (next === active) return
        active = next; generation++; controller?.abort(); pending = null; cached = null; cachedAt = 0
        publish({ status: active ? 'loading' : 'disabled' })
        if (active) read()
      }, dispose() { active = false; generation++; controller?.abort(); pending = null; cached = null; publish({ status: 'disabled' }) } }
    }
    function watchDirectory(ctx, sessionId, publish, timers) {
      let closed = false, directory = null, unsubscribe = null, retry = null, attempt = 0
      const delays = [60, 240, 540, 960, 1500, 3000, 3000]
      function read() {
        if (closed || !directory) return
        try {
          const s = directory.store.getSnapshot()
          publish({ provider: s?.current?.provider ?? null, model: s?.current?.model ?? null, status: s?.status ?? 'unknown', eligible: s?.status === 'ready' && isGptSelection(s) })
        } catch { publish({ status: 'error', eligible: false }) }
      }
      function resolve() {
        if (closed) return
        try {
          directory = ctx.modelDirectories.directoryFor(sessionId)
          unsubscribe = directory.store.subscribe(read)
          read()
          if (typeof directory.load === 'function') Promise.resolve(directory.load()).catch(() => {})
          return
        } catch {
          unsubscribe?.(); unsubscribe = null; directory = null
          publish({ status: 'unavailable', eligible: false })
        }
        if (attempt < delays.length) retry = timers.set(() => { retry = null; resolve() }, delays[attempt++])
      }
      publish({ status: 'loading', eligible: false })
      resolve()
      return () => { closed = true; if (retry !== null) timers.clear(retry); unsubscribe?.(); publish({ status: 'disposed', eligible: false }) }
    }
    function bootstrapWidget() {
      if (typeof document === 'undefined' || window.__dshGptniangWidget) return () => {}
      const script = document.createElement('script')
      script.src = '/dsh-gptniang/widget.js'
      script.dataset.plugin = 'dsh-gpt-niang-widget'
      script.onerror = () => { window.__dshGptniangModelStatus = { ...window.__dshGptniangModelStatus, scriptError: true } }
      document.head.appendChild(script)
      return () => script.remove()
    }
    function apply(ctx) {
      ctx.slots.inject('conversation.input.right', () => ctx.slots.register({
        name: 'conversation.input.right', id: 'gptniang-model-observer', order: 45, label: 'GPT 娘模型识别',
      }, function GptNiangModelObserver(props) {
        React.useEffect(() => {
          if (!props.sessionId) return
          const owner = {}
          window.__dshGptniangModelOwner = owner
          const quota = createQuotaReader((force, signal) => {
            const rpc = ctx.get?.('connection')?.rpc
            if (!rpc) throw new Error('Codex subscription connection unavailable')
            return rpc.call('/api', 'codex-subscription/usage', { force }, signal)
          }, value => {
            if (window.__dshGptniangModelOwner !== owner) return
            window.__dshGptniangCodexQuota = value
            window.dispatchEvent(new CustomEvent('dsh-gptniang/codex-quota'))
          })
          window.__dshGptniangRefreshCodex = force => quota.read(force === true)
          const publish = value => {
            if (window.__dshGptniangModelOwner !== owner) return
            window.__dshGptniangModelEligible = value.eligible === true
            window.__dshGptniangModelStatus = { ...value, version: '0.3.19-local.1', source: 'visible-session' }
            quota.setActive(value.eligible === true)
            window.dispatchEvent(new CustomEvent('dsh-gptniang/model-eligibility'))
          }
          const release = watchDirectory(ctx, props.sessionId, publish, { set: setTimeout, clear: clearTimeout })
          const releaseScript = bootstrapWidget()
          return () => {
            release(); releaseScript(); quota.dispose()
            if (window.__dshGptniangModelOwner === owner) {
              delete window.__dshGptniangModelOwner
              delete window.__dshGptniangRefreshCodex
            }
          }
        }, [props.sessionId])
        return null
      }))
    }
    return { inject: ['slots', 'modelDirectories', 'sessions', 'remote', 'remote.session'], apply, __internals: { isGptSelection, watchDirectory, normalizeQuota, createQuotaReader } }
  },
})
