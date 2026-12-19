// Local GPT-only model gate, applied by the upstream builder before validation.
export function gateWidget(source) {
  function replace(oldText, next) {
    if (!source.includes(oldText)) throw new Error('Model gate anchor missing: ' + oldText.slice(0, 90))
    source = source.replace(oldText, next)
  }
  replace("window.__dshGptniangWidget = true\n", "window.__dshGptniangWidget = true\n\nvar dshgnApplyModelVisibility = null\nfunction dshgnModelAllowed() { return window.__dshGptniangModelEligible === true }\nwindow.addEventListener('dsh-gptniang/model-eligibility', function () {\n  if (dshgnApplyModelVisibility) dshgnApplyModelVisibility()\n  if (dshgnModelAllowed()) dshgnTryStart(true)\n})\n")
  replace('if (dshgnStarted) return\n', 'if (dshgnStarted || !dshgnModelAllowed()) return\n')
  replace('function dshgnTryStart(force) {\n', 'function dshgnTryStart(force) {\n  if (!dshgnModelAllowed()) return false\n')
  replace('styleEl.textContent = css\n', 'styleEl.textContent = css + \'\\n[data-dshgn-model-blocked="true"]{display:none!important}\'\n')
  replace('var dshgnBodyNodes = []\n', `var dshgnBodyNodes = []
function dshgnGateNode(el) {
  if (dshgnModelAllowed()) el.removeAttribute('data-dshgn-model-blocked')
  else el.setAttribute('data-dshgn-model-blocked', 'true')
}
dshgnApplyModelVisibility = function () {
  for (var i = 0; i < dshgnBodyNodes.length; i++) {
    try { dshgnGateNode(dshgnBodyNodes[i]) } catch (err) {}
  }
  if (!dshgnModelAllowed()) dshgnvAudioSuspendNow()
}
`)
  replace('    document.body.appendChild(el)\n', '    dshgnGateNode(el)\n    document.body.appendChild(el)\n')
  replace('function dshgnvAudio() {\n', 'function dshgnvAudio() {\n  if (!dshgnModelAllowed()) return null\n')
  replace('setInterval(function () { refresh(false); try { loadApiModels(null, true) } catch (err) {} }, REFRESH_MS)', 'setInterval(function () { if (!dshgnModelAllowed()) return; refresh(false); try { loadApiModels(null, true) } catch (err) {} }, REFRESH_MS)')
  replace('function pollWaitState() {\n', 'function pollWaitState() {\n  if (!dshgnModelAllowed()) return\n')
  replace('function pollLastTurn() {\n', 'function pollLastTurn() {\n  if (!dshgnModelAllowed()) return\n')
  replace('if (!d || !d.ok) return\n        if (typeof d.sessionName', 'if (!dshgnModelAllowed() || !d || !d.ok) return\n        if (typeof d.sessionName')
  replace("if (!d || !d.ok || typeof d.seq !== 'number') return", "if (!dshgnModelAllowed() || !d || !d.ok || typeof d.seq !== 'number') return")
  return source
}
