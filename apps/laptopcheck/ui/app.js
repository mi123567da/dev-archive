'use strict';

const $ = (id) => document.getElementById(id);
const call = (action, data = {}) => window.laptop.call(action, data);
const esc = (x) => String(x ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmt = (x, d = 2) => Number.isFinite(x) ? Number(x).toLocaleString('en-US', { minimumFractionDigits: d, maximumFractionDigits: d }) : '—';
const sec = (v) => {
  if (!Number.isFinite(v) || v < 0) return '—';
  const n = Math.round(v), m = Math.floor(n / 60), s = n % 60;
  return String(m).padStart(2, '0') + ':' + String(s).padStart(2, '0');
};
const stamp = (iso) => {
  if (!iso) return '—';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return String(iso);
  return d.toLocaleString('zh-CN', { hour12: false, month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit' });
};
const kindName = (k) => k === 'after' ? '清灰后' : '清灰前';
const statusName = (r) => {
  if (!r) return '未测试';
  if (r.status === 'complete') return r.validity?.status || '已完成';
  if (r.status === 'running') return '测试中';
  if (r.status === 'attention') return '等待确认';
  if (r.status === 'cancelled') return '已停止';
  return r.status === 'failed' ? '失败' : (r.status || '未知');
};

let info = {};
let stateInfo = {};
let busy = false;
let currentRecordId = null;
let previewRecordId = null;
let cleanupPreview = null;
let currentCleanupIds = [];
let toastTimer = null;

function toast(message, error = false) {
  const el = $('toast');
  el.textContent = message;
  el.style.background = error ? '#7d2b27' : '#173b33';
  el.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { el.hidden = true; }, 4200);
}

function records() {
  return (info.records || []).slice().sort((a, b) => String(b.startedAt || '').localeCompare(String(a.startedAt || '')));
}
function beforeRecords() {
  return records().filter((r) => r.kind === 'before' && r.status === 'complete');
}
function recordById(id) {
  return records().find((r) => r.id === id) || null;
}
function latestAfter() {
  return records().find((r) => r.kind === 'after' && r.status === 'complete') || null;
}
function recordStats(r) {
  if (!r) return null;
  const runs = Array.isArray(r.runs) ? r.runs : [];
  const avg = (key) => {
    const v = runs.map((x) => x[key]).filter(Number.isFinite);
    return v.length ? v.reduce((a, b) => a + b, 0) / v.length : null;
  };
  const gpuSamples = (r.samples || []).filter((x) => x.phase === 'gpu' || x.phase === 'dual');
  const cpuSamples = (r.cpuSamples || []).filter((x) => x.phase === 'initial');
  const max = (rows, key) => {
    const v = rows.map((x) => x[key]).filter(Number.isFinite);
    return v.length ? Math.max(...v) : null;
  };
  const avgField = (rows, key) => {
    const v = rows.map((x) => x[key]).filter(Number.isFinite);
    return v.length ? v.reduce((a, b) => a + b, 0) / v.length : null;
  };
  const fps = (r.fps || []).map((x) => x.fps).filter(Number.isFinite);
  return {
    single: avg('single'),
    multi: avg('multi'),
    fps: fps.length ? fps.reduce((a, b) => a + b, 0) / fps.length : null,
    gpuTemp: max(gpuSamples, 'gpuTemp'),
    cpuTemp: max(cpuSamples, 'cpuTemp'),
    cpuPower: avgField(cpuSamples, 'cpuPower'),
    gpuPower: avgField(gpuSamples, 'gpuPower'),
    rounds: runs.length,
    duration: r.protocol?.durationSeconds,
  };
}

function deviceInfoHtml() {
  const h = info.hardware;
  if (!h) return '<p class="empty">正在读取设备信息…</p>';
  const physical = (h.gpu || []).filter((g) => /^PCI/.test(g.deviceId || '')).map((g) => g.model).filter(Boolean);
  const gpu = physical.length ? physical.join(' / ') : (h.gpu || []).map((g) => g.model).filter(Boolean).join(' / ') || '未识别';
  const model = [h.system?.manufacturer, h.system?.model].filter(Boolean).join(' ') || '设备型号未记录';
  const ram = (h.memory || []).reduce((s, m) => s + (m.capacityBytes || 0), 0) / 1024 ** 3;
  const disks = (h.disks || []).map((d) => `${d.model || '硬盘'} · ${Math.round((d.capacityBytes || 0) / 1e9)}GB`).join('<br>') || '未识别';
  const ac = h.battery?.acOnline === true ? '已连接电源' : h.battery?.acOnline === false ? '未连接电源' : '供电未知';
  return `
    <div class="row wide"><span>设备型号</span><b>${esc(model)}</b></div>
    <div class="row wide"><span>CPU</span><b>${esc(h.cpu?.model || '未识别')}</b></div>
    <div class="row wide"><span>GPU</span><b>${esc(gpu)}</b></div>
    <div class="row"><span>内存</span><b>${ram ? fmt(ram, 0) + ' GB' : '未识别'}</b></div>
    <div class="row"><span>电源</span><b>${esc(ac)}</b></div>
    <div class="row wide"><span>硬盘</span><b>${disks}</b></div>
    <div class="row wide"><span>系统</span><b>${esc(h.system?.os || '未识别')} · ${esc(h.powerMode || '电源模式未知')}</b></div>`;
}

function renderDevice() {
  $('deviceInfo').innerHTML = deviceInfoHtml();
  $('adminBadge').textContent = info.administrator ? '管理员权限' : '非管理员';
  $('adminBadge').className = 'badge' + (info.administrator ? '' : ' idle');
  $('version').textContent = info.version ? 'v' + info.version : '';
  for (const btn of document.querySelectorAll('.tool-btn')) {
    const key = btn.dataset.tool;
    const available = Boolean(info.tools?.[key]);
    btn.disabled = busy || !available;
    btn.title = available ? '打开 ' + key : '未找到该工具';
  }
}

function renderRecords() {
  const list = records();
  if (!list.length) {
    $('recordList').innerHTML = '<p class="empty">还没有测试记录。先做一次“清灰前”，清灰后再做“清灰后复测”。</p>';
    return;
  }
  $('recordList').innerHTML = list.slice(0, 20).map((r) => {
    const st = recordStats(r);
    const active = r.id === currentRecordId;
    const scores = st && (Number.isFinite(st.single) || Number.isFinite(st.multi))
      ? `单核 ${fmt(st.single)} · 多核 ${fmt(st.multi)}`
      : (r.status === 'complete' ? '无有效成绩' : esc(r.error || '未完成'));
    return `<div class="record${active ? ' current' : ''}">
      <div><b>${kindName(r.kind)} · ${stamp(r.startedAt)}</b><span>${esc(statusName(r))} · ${scores}</span></div>
      <div class="record-actions">
        <button class="ghost small" data-view="${esc(r.id)}">查看</button>
        <button class="ghost small" data-data="${esc(r.id)}">数据</button>
      </div>
    </div>`;
  }).join('');
}

function renderBaseline() {
  const list = beforeRecords();
  const selected = $('baselineSelect').value;
  $('baselineSelect').innerHTML = list.length
    ? list.map((r) => `<option value="${esc(r.id)}">${stamp(r.startedAt)} · ${esc(statusName(r))}</option>`).join('')
    : '<option value="">暂无清灰前记录</option>';
  if (selected && list.some((r) => r.id === selected)) $('baselineSelect').value = selected;
  const isAfter = $('kindSelect').value === 'after';
  $('baselineWrap').hidden = !isAfter;
  $('startBtn').disabled = busy || !info.tools || (isAfter && !list.length);
  $('prepareBaseline').textContent = isAfter ? (list.length ? '将使用所选清灰前记录作为基线。' : '没有可用的清灰前记录，请先完成清灰前测试。') : '';
}

function metricHtml(label, value, unit, sub = '') {
  return `<div class="metric"><span>${esc(label)}</span><b>${value}<small>${esc(unit)}</small></b>${sub ? `<small>${esc(sub)}</small>` : ''}</div>`;
}

function renderResult() {
  const r = recordById(currentRecordId) || latestAfter() || records()[0];
  if (!r) {
    $('resultSummary').innerHTML = '<p class="empty">完成一次测试后显示实测数据。</p>';
    $('resultBadge').textContent = '未测试';
    $('resultBadge').className = 'badge idle';
    $('reportBtn').disabled = true;
    $('exportPngBtn').disabled = true;
    $('exportXlsxBtn').disabled = true;
    return;
  }
  currentRecordId = r.id;
  const st = recordStats(r);
  $('resultBadge').textContent = statusName(r);
  $('resultBadge').className = 'badge ' + (r.status === 'complete' ? 'running' : r.status === 'failed' ? 'failed' : 'idle');
  if (!st || (!Number.isFinite(st.single) && !Number.isFinite(st.fps))) {
    $('resultSummary').innerHTML = `<p class="empty">${esc(r.error || '本条记录没有可用的实测数据。')}</p>`;
  } else {
    $('resultSummary').innerHTML = [
      metricHtml('CPU 单核', fmt(st.single), '分', `${st.rounds || 0} 轮平均`),
      metricHtml('CPU 多核', fmt(st.multi), '分', `${st.rounds || 0} 轮平均`),
      metricHtml('GPU 平均帧率', fmt(st.fps), 'FPS', `FurMark ${st.duration || 60} 秒`),
      metricHtml('GPU 最高温度', fmt(st.gpuTemp, 1), '℃', '甜甜圈单烤'),
      metricHtml('CPU 最高温度', fmt(st.cpuTemp, 1), '℃', 'CPU-Z 期间'),
      metricHtml('CPU / GPU 功耗', `${fmt(st.cpuPower, 1)} / ${fmt(st.gpuPower, 1)}`, 'W', '平均'),
    ].join('');
  }
  const paired = r.kind === 'after' && r.baselineId;
  $('reportBtn').disabled = busy || !paired;
  $('exportPngBtn').disabled = busy || !paired;
  $('exportXlsxBtn').disabled = busy || !paired;
  if (paired && previewRecordId !== r.id) void loadPreview(r.id);
  if (!paired) {
    $('previewImg').hidden = true;
    $('previewEmpty').hidden = false;
    $('previewMeta').textContent = '';
    $('previewEmpty').textContent = r.kind === 'before' ? '完成清灰后复测，就能生成前后对比表。' : '需要先选择一条清灰前记录。';
  }
}

async function loadPreview(id) {
  const r = recordById(id);
  if (!r || r.kind !== 'after' || !r.baselineId) return;
  try {
    const p = await call('previewReport', { id });
    $('previewImg').src = p.dataUrl;
    $('previewImg').hidden = false;
    $('previewEmpty').hidden = true;
    $('previewMeta').textContent = `${p.rowCount ?? '—'} 项正向改善 · PNG / Excel 已生成`;
    previewRecordId = id;
  } catch (e) {
    toast('对比表生成失败：' + e.message, true);
  }
}

function render() {
  renderDevice();
  renderRecords();
  renderBaseline();
  renderResult();
  if (stateInfo.status) updateProgress(stateInfo, false);
}

function setBusy(value) {
  busy = value;
  $('startBtn').disabled = value || !info.tools;
  $('refreshBtn').disabled = value;
  $('cancelBtn').disabled = !value;
  for (const btn of document.querySelectorAll('.tool-btn')) btn.disabled = value || !info.tools?.[btn.dataset.tool];
  if (!value) renderBaseline();
}

function updateProgress(s, allowRefresh = true) {
  const active = ['initializing', 'running', 'attention', 'stopping', 'saving'].includes(s.status);
  const show = active || s.status === 'complete' || s.status === 'failed' || s.status === 'cancelled';
  $('progressBox').hidden = !show;
  if (show) {
    $('stepText').textContent = s.step || s.message || '处理中';
    $('elapsedText').textContent = sec(s.elapsedSeconds);
    $('progress').value = Number(s.progress) || 0;
    $('cpuTemp').textContent = Number.isFinite(s.temperature?.cpu) ? fmt(s.temperature.cpu, 1) : '—';
    $('gpuTemp').textContent = Number.isFinite(s.temperature?.gpu) ? fmt(s.temperature.gpu, 1) : '—';
    $('fps').textContent = Number.isFinite(s.fps) ? fmt(s.fps, 1) : '—';
    $('remain').textContent = Number.isFinite(s.remainingSeconds) ? sec(s.remainingSeconds) : '—';
    const labels = { initializing: '准备中', running: '测试中', attention: '等待确认', stopping: '正在停止', saving: '保存中', complete: '已完成', failed: '失败', cancelled: '已停止' };
    $('runState').textContent = labels[s.status] || s.status || '待机';
    $('runState').className = 'badge ' + (s.status === 'running' || s.status === 'initializing' ? 'running' : s.status === 'failed' ? 'failed' : 'idle');
  }
  setBusy(active);
  if (active && s.id) currentRecordId = s.id;
  if (allowRefresh && ['complete', 'failed', 'cancelled'].includes(s.status)) {
    setTimeout(() => refresh(false), 700);
  }
}

async function refresh(full = true) {
  try {
    info = await call(full ? 'refresh' : 'init');
    if (!currentRecordId || !recordById(currentRecordId)) {
      currentRecordId = latestAfter()?.id || records()[0]?.id || null;
    }
    render();
  } catch (e) {
    toast(e.message, true);
  }
}

function openPrepare() {
  const kind = $('kindSelect').value;
  if (kind === 'after' && !beforeRecords().length) {
    toast('请先完成一次清灰前测试', true);
    return;
  }
  const ac = info.hardware?.battery?.acOnline;
  $('powerStatus').textContent = ac === true
    ? '已检测到电源适配器。'
    : ac === false
      ? '未检测到电源适配器，请先插电。'
      : '无法读取供电状态，请人工确认电源已插好。';
  $('powerConfirm').checked = ac === true;
  $('modeConfirm').checked = false;
  $('loadConfirm').checked = false;
  const duration = Number($('durationSelect').value);
  $('prepareSummary').textContent = `CPU-Z 单核 / 多核各 3 轮 → FurMark ${duration === 60 ? '1 分钟' : duration / 60 + ' 分钟'} · ${$('resolutionSelect').value === '1080p' ? '1920×1080' : '1280×720'}`;
  renderBaseline();
  updateConfirm();
  $('prepareDialog').showModal();
}

function updateConfirm() {
  $('confirmStartBtn').disabled = !($('powerConfirm').checked && $('modeConfirm').checked && $('loadConfirm').checked);
}

async function startTest() {
  const kind = $('kindSelect').value;
  const baselineId = kind === 'after' ? $('baselineSelect').value : null;
  if (kind === 'after' && !baselineId) {
    toast('请选择清灰前基线记录', true);
    return;
  }
  const confirmations = {
    modeConfirmed: true,
    powerConfirmed: true,
    workflow: 'cpu-gpu',
    resolution: $('resolutionSelect').value,
    durationSeconds: Number($('durationSelect').value),
    allowIdleOverride: true,
  };
  const cleanup = cleanupPreview && currentCleanupIds.length ? { ids: currentCleanupIds, preview: cleanupPreview } : { skip: true };
  $('prepareDialog').close();
  $('progressBox').hidden = false;
  $('runState').textContent = '准备中';
  $('runState').className = 'badge running';
  currentRecordId = null;
  try {
    await call('start', { kind, baselineId, confirmations, cleanup });
    toast('测试已开始');
  } catch (e) {
    toast(e.message, true);
    $('progressBox').hidden = true;
  }
}

function updateKind() {
  renderBaseline();
  if ($('kindSelect').value === 'after') {
    const list = beforeRecords();
    if (list.length && !$('baselineSelect').value) $('baselineSelect').value = list[0].id;
  }
}

async function openCleanup() {
  try {
    cleanupPreview = await call('scanBackground');
    currentCleanupIds = [];
    const processes = (cleanupPreview.processes || []).filter((p) => p.class === 'approved');
    $('cleanupLoad').textContent = `后台 CPU ${fmt(cleanupPreview.load?.cpuPercent, 1)}% · 可正常关闭 ${processes.length} 个窗口`;
    $('cleanupList').innerHTML = processes.length
      ? processes.map((p) => `<label class="cleanup-item"><input type="checkbox" value="${esc(p.id)}"><span>${esc(p.name || p.title || '未命名')}</span><small>${esc(p.path || '')}</small></label>`).join('')
      : '<p class="empty">没有可自动关闭的后台窗口。</p>';
    $('cleanupDialog').showModal();
  } catch (e) {
    toast(e.message, true);
  }
}

async function applyCleanup() {
  if (!cleanupPreview) return;
  const ids = [...document.querySelectorAll('#cleanupList input:checked')].map((x) => x.value);
  if (!ids.length) {
    toast('没有选中要关闭的程序');
    return;
  }
  try {
    const audit = await call('cleanBackground', { token: cleanupPreview.previewToken, ids, saveRules: false });
    currentCleanupIds = ids;
    toast(`已正常关闭 ${audit.closed.length} 个程序；仍在运行 ${audit.pending.length} 个`);
    $('cleanupDialog').close();
  } catch (e) {
    toast(e.message, true);
  }
}

function bind() {
  $('kindSelect').addEventListener('change', updateKind);
  $('durationSelect').addEventListener('change', () => {
    if ($('prepareDialog').open) $('prepareSummary').textContent = `CPU-Z 单核 / 多核各 3 轮 → FurMark ${Number($('durationSelect').value) / 60} 分钟`;
  });
  $('startBtn').addEventListener('click', openPrepare);
  $('refreshBtn').addEventListener('click', () => refresh(true));
  $('openDataBtn').addEventListener('click', () => call('openResults').catch((e) => toast(e.message, true)));
  $('openDataBtn2').addEventListener('click', () => call('openResults').catch((e) => toast(e.message, true)));
  $('cancelBtn').addEventListener('click', async () => {
    try { await call('cancel'); toast('正在停止测试'); } catch (e) { toast(e.message, true); }
  });
  for (const btn of document.querySelectorAll('.tool-btn')) {
    btn.addEventListener('click', async () => {
      try { await call('launchTool', { tool: btn.dataset.tool }); toast('已打开 ' + btn.querySelector('b').textContent); }
      catch (e) { toast(e.message, true); }
    });
  }
  $('recordList').addEventListener('click', async (event) => {
    const view = event.target.closest('[data-view]');
    const data = event.target.closest('[data-data]');
    if (view) {
      currentRecordId = view.dataset.view;
      renderRecords();
      renderResult();
    }
    if (data) {
      try { await call('openRecordData', { id: data.dataset.data }); } catch (e) { toast(e.message, true); }
    }
  });
  $('reportBtn').addEventListener('click', async () => {
    if (!currentRecordId) return;
    try {
      const p = await call('previewReport', { id: currentRecordId });
      $('previewImg').src = p.dataUrl;
      $('previewImg').hidden = false;
      $('previewEmpty').hidden = true;
      $('previewMeta').textContent = `${p.rowCount ?? '—'} 项正向改善 · PNG / Excel 已生成`;
      previewRecordId = currentRecordId;
      toast('对比表已生成');
    } catch (e) { toast(e.message, true); }
  });
  $('exportPngBtn').addEventListener('click', async () => {
    if (!currentRecordId) return;
    try { const p = await call('exportReport', { id: currentRecordId, type: 'png' }); if (p) toast('PNG 已导出：' + p); }
    catch (e) { toast(e.message, true); }
  });
  $('exportXlsxBtn').addEventListener('click', async () => {
    if (!currentRecordId) return;
    try { const p = await call('exportReport', { id: currentRecordId, type: 'xlsx' }); if (p) toast('Excel 已导出：' + p); }
    catch (e) { toast(e.message, true); }
  });
  $('powerConfirm').addEventListener('change', updateConfirm);
  $('modeConfirm').addEventListener('change', updateConfirm);
  $('loadConfirm').addEventListener('change', updateConfirm);
  $('confirmStartBtn').addEventListener('click', startTest);
  $('cleanupOpenBtn').addEventListener('click', openCleanup);
  $('cleanupCloseBtn').addEventListener('click', () => $('cleanupDialog').close());
  $('cleanupApplyBtn').addEventListener('click', applyCleanup);
  $('baselineSelect').addEventListener('change', renderResult);
}

async function boot() {
  bind();
  try {
    info = await call('init');
    render();
    window.laptop.onState((s) => {
      stateInfo = s;
      updateProgress(s);
    });
    if (stateInfo.status) updateProgress(stateInfo);
  } catch (e) {
    toast('启动失败：' + e.message, true);
  }
}

boot();
