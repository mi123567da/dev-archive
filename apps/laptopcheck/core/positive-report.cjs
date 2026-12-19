'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { stats } = require('./metrics.cjs');

const STYLE_VERSION = 'positive-table-v1';
const esc = (x) => String(x ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const num = (x, digits = 2) => Number.isFinite(x) ? x.toLocaleString('en-US', { minimumFractionDigits: digits, maximumFractionDigits: digits }) : '—';
const pct = (x) => Number.isFinite(x) ? (x >= 0 ? '+' : '') + x.toFixed(2) + '%' : '—';

function samplesOf(record) {
  const all = Array.isArray(record?.samples) ? record.samples : [];
  const gpu = all.filter((x) => x.phase === 'gpu' || x.phase === 'dual');
  const cpu = (Array.isArray(record?.cpuSamples) ? record.cpuSamples : []).filter((x) => x.phase === 'initial');
  return { all, gpu, cpu: cpu.length ? cpu : all.filter((x) => x.phase === 'dual') };
}

function maxOf(rows, field) { return stats(rows.map((x) => x[field])).max; }
function avgOf(rows, field) { return stats(rows.map((x) => x[field])).mean; }

function measurements(record) {
  if (!record) return null;
  const { all, gpu, cpu } = samplesOf(record);
  const runs = Array.isArray(record.runs) ? record.runs : [];
  const single = stats(runs.map((x) => x.single));
  const multi = stats(runs.map((x) => x.multi));
  const fps = stats((record.fps || []).map((x) => x.fps));
  const cpuRows = cpu.length ? cpu : all;
  const gpuRows = gpu.length ? gpu : all;
  return {
    single: single.mean,
    multi: multi.mean,
    singleRuns: runs.map((x) => x.single).filter(Number.isFinite),
    multiRuns: runs.map((x) => x.multi).filter(Number.isFinite),
    fps: fps.mean,
    fpsMax: fps.max,
    gpuTempMax: maxOf(gpuRows, 'gpuTemp'),
    gpuTempAvg: avgOf(gpuRows, 'gpuTemp'),
    cpuTempMax: maxOf(cpuRows, 'cpuTemp'),
    cpuTempAvg: avgOf(cpuRows, 'cpuTemp'),
    cpuPowerAvg: avgOf(cpuRows, 'cpuPower'),
    cpuPowerMax: maxOf(cpuRows, 'cpuPower'),
    gpuPowerAvg: avgOf(gpuRows, 'gpuPower'),
    gpuPowerMax: maxOf(gpuRows, 'gpuPower'),
    cpuHotspotMax: maxOf(all, 'cpuHotspotTemp'),
    cpuVrmMax: maxOf(all, 'cpuVrmTemp'),
    gpuVramMax: maxOf(gpuRows, 'gpuVramTemp'),
    ssdMax: maxOf(all, 'ssdTemp'),
    motherboardMax: maxOf(all, 'motherboardTemp'),
    batteryMax: maxOf(all, 'batteryTemp'),
  };
}

function delta(before, after, thermal) {
  if (!Number.isFinite(before) || !Number.isFinite(after) || before === 0) return null;
  const absolute = after - before;
  const percent = (absolute / Math.abs(before)) * 100;
  return { absolute, percent, improved: thermal ? absolute < 0 : absolute > 0 };
}

function makeMetric({ key, label, detail, before, after, unit, thermal = false, threshold = 3, minDelta = 0, requires = null }) {
  const change = delta(before, after, thermal);
  const available = Number.isFinite(before) && Number.isFinite(after);
  let positive = false;
  if (available && change) {
    positive = thermal
      ? after < before - Math.max(0, minDelta)
      : after > before * (1 + threshold / 100);
  }
  return { key, label, detail, before, after, unit, thermal, threshold, minDelta, requires, available, positive, change };
}

function buildTableData(before, after) {
  const b = measurements(before);
  const a = measurements(after);
  if (!a) return { device: {}, rows: [], allRows: [], meta: { available: false } };
  const base = [
    { key: 'cpuSingle', label: 'CPU 单核', detail: 'CPU-Z · 3 轮平均', before: b?.single, after: a.single, unit: '分', threshold: 3 },
    { key: 'cpuMulti', label: 'CPU 多核', detail: 'CPU-Z · 3 轮平均', before: b?.multi, after: a.multi, unit: '分', threshold: 3 },
    { key: 'gpuFps', label: 'GPU 甜甜圈帧率', detail: 'FurMark · 平均 FPS', before: b?.fps, after: a.fps, unit: 'FPS', threshold: 1 },
    { key: 'gpuTemp', label: 'GPU 甜甜圈温度', detail: 'FurMark · 最高温度', before: b?.gpuTempMax, after: a.gpuTempMax, unit: '℃', thermal: true, minDelta: 0.5 },
    { key: 'cpuTemp', label: 'CPU 最高温度', detail: 'CPU-Z 期间', before: b?.cpuTempMax, after: a.cpuTempMax, unit: '℃', thermal: true, minDelta: 2 },
    { key: 'cpuVrm', label: 'CPU 供电温度', detail: 'HWiNFO · 最高', before: b?.cpuVrmMax, after: a.cpuVrmMax, unit: '℃', thermal: true, minDelta: 2 },
    { key: 'gpuVram', label: 'GPU 显存结温', detail: 'FurMark · 最高', before: b?.gpuVramMax, after: a.gpuVramMax, unit: '℃', thermal: true, minDelta: 2 },
    { key: 'ssd', label: 'SSD 最高温度', detail: 'HWiNFO · 最高', before: b?.ssdMax, after: a.ssdMax, unit: '℃', thermal: true, minDelta: 2 },
    { key: 'cpuPower', label: 'CPU 封装功耗', detail: 'CPU-Z · 平均', before: b?.cpuPowerAvg, after: a.cpuPowerAvg, unit: 'W', threshold: 3, requires: 'cpuMulti' },
    { key: 'gpuPower', label: 'GPU 功耗', detail: 'FurMark · 平均', before: b?.gpuPowerAvg, after: a.gpuPowerAvg, unit: 'W', threshold: 3, requires: 'gpuFps' },
  ];
  const allRows = base.map(makeMetric);
  const byKey = Object.fromEntries(allRows.map((x) => [x.key, x]));
  const rows = allRows.filter((m) => m.positive && (!m.requires || byKey[m.requires]?.positive));
  const device = {
    model: [after.hardware?.system?.manufacturer, after.hardware?.system?.model].filter(Boolean).join(' ') || '设备型号未记录',
    cpu: after.hardware?.cpu?.model?.trim() || 'CPU 未记录',
    gpu: after.protocol?.gpuName || after.renderGpu || 'GPU 未记录',
    date: String(after.startedAt || '').slice(0, 10).replaceAll('-', '.') || '日期未记录',
    beforeDate: String(before?.startedAt || '').slice(0, 10).replaceAll('-', '.') || '',
    afterDate: String(after.startedAt || '').slice(0, 10).replaceAll('-', '.') || '',
    recordId: String(after.id || '').slice(0, 8).toUpperCase(),
    adapter: after.hardware?.system?.model || '',
  };
  return {
    device,
    rows,
    allRows,
    meta: {
      available: true,
      beforeId: before?.id || null,
      afterId: after?.id || null,
      beforeStatus: before?.status || null,
      afterStatus: after?.status || null,
      beforeKind: before?.kind || null,
      afterKind: after?.kind || null,
      generatedAt: new Date().toISOString(),
      styleVersion: STYLE_VERSION,
      rounds: after.protocol?.benchmarkRounds || 3,
      durationSeconds: after.protocol?.durationSeconds || 60,
      width: after.protocol?.width || 1920,
      height: after.protocol?.height || 1080,
    },
  };
}

function changeHtml(m) {
  if (!m.change) return '—';
  if (m.thermal) {
    const drop = Math.abs(m.change.absolute);
    return `<span class="down">↓ ${drop.toFixed(1)}<small>℃</small></span><span class="pct">${m.change.percent.toFixed(1)}%</span>`;
  }
  return `<span class="up">+${m.change.percent.toFixed(2)}<small>%</small></span>`;
}

function valueHtml(m, v) {
  if (!Number.isFinite(v)) return '—';
  const digits = m.unit === '℃' ? 1 : m.unit === 'W' ? 1 : 2;
  return num(v, digits);
}

let fontCache;
function fontData() {
  if (fontCache !== undefined) return fontCache;
  try { fontCache = fs.readFileSync(path.join(__dirname, '..', 'ui', 'fonts', 'ReportSans.woff')).toString('base64'); }
  catch { fontCache = null; }
  return fontCache;
}

function renderTableHtml(before, after) {
  const data = buildTableData(before, after);
  const { device, rows, meta } = data;
  const font = fontData();
  const fontFace = font ? `@font-face{font-family:ReportSans;src:url(data:font/woff;base64,${font}) format('woff');font-weight:100 900;font-display:block}` : '';
  const bodyRows = rows.length ? rows.map((m) => `<tr>
    <th scope="row"><b>${esc(m.label)}</b><span>${esc(m.detail)}</span></th>
    <td>${valueHtml(m, m.before)}</td>
    <td class="after">${valueHtml(m, m.after)}</td>
    <td class="change">${changeHtml(m)}</td>
  </tr>`).join('') : `<tr><td colspan="4" class="empty">本次未检测到达到阈值的正向改善。<br><span>完整测量数据仍保存在档案中。</span></td></tr>`;
  const total = rows.length;
  return `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; font-src data:">
  <title>LaptopCheck 验机对比表</title><style>${fontFace}
  :root{--paper:#f7f7f2;--ink:#18352d;--muted:#68766f;--line:#d7ded8;--accent:#167257;--mint:#d9efe3;--warm:#a45a2a;--warmbg:#f7e8d8}
  *{box-sizing:border-box}html,body{margin:0;background:var(--paper);color:var(--ink);font-family:ReportSans,'Microsoft YaHei','Segoe UI',sans-serif;font-synthesis:none}
  body{width:1080px}main{width:1080px;min-height:1240px;padding:52px 58px 42px;display:flex;flex-direction:column}
  .top{display:flex;justify-content:space-between;align-items:flex-end;gap:24px;border-bottom:2px solid var(--ink);padding-bottom:22px}
  .brand{font-size:31px;font-weight:750;letter-spacing:-1px;display:flex;align-items:center;gap:12px}.brand i{display:block;width:10px;height:30px;background:var(--accent);border-radius:2px}
  .tag{font-size:19px;color:var(--muted);text-align:right;line-height:1.5}.tag b{display:block;color:var(--accent);font-weight:650;font-size:20px}
  h1{font-size:44px;line-height:1.3;margin:30px 0 8px;font-weight:700;letter-spacing:1px}.sub{font-size:20px;color:var(--muted);margin:0 0 26px}
  .device{display:grid;grid-template-columns:1.4fr 1.2fr 1.2fr;border:1px solid var(--line);background:#fff;border-radius:12px;overflow:hidden;margin-bottom:26px}
  .device div{padding:18px 20px;border-right:1px solid var(--line);min-width:0}.device div:last-child{border-right:0}
  .device span{display:block;font-size:15px;color:var(--muted);margin-bottom:7px;letter-spacing:.5px}.device b{display:block;font-size:19px;line-height:1.45;font-weight:600;overflow-wrap:anywhere}
  table{width:100%;border-collapse:collapse;table-layout:fixed;background:#fff;border:1px solid var(--line);border-radius:12px;overflow:hidden;font-variant-numeric:tabular-nums}
  col.metric{width:39%}col.score{width:20%}col.delta{width:21%}
  thead th{font-size:17px;color:var(--muted);font-weight:500;text-align:right;padding:16px 18px;background:#eef2ed;border-bottom:1px solid var(--line)}
  thead th:first-child{text-align:left}
  tbody th{text-align:left;padding:17px 18px;border-bottom:1px solid var(--line);font-weight:600}
  tbody th b{display:block;font-size:23px;line-height:1.35;font-weight:650}tbody th span{display:block;font-size:15px;color:var(--muted);margin-top:4px;font-weight:400}
  tbody td{text-align:right;padding:17px 18px;border-bottom:1px solid var(--line);font-size:24px;white-space:nowrap;font-weight:450}
  tbody tr:last-child th,tbody tr:last-child td{border-bottom:0}
  tbody td.after{font-weight:700;color:var(--ink)}
  tbody td.change{font-size:25px;font-weight:700;color:var(--accent)}.change .down{color:var(--accent)}.change small{font-size:16px;margin-left:2px;font-weight:600}
  .change .pct{display:block;font-size:14px;color:var(--muted);font-weight:400;margin-top:3px}.change .up{color:var(--accent)}
  .empty{text-align:center!important;padding:54px 20px!important;font-size:23px;line-height:1.8;color:var(--muted);font-weight:400!important}.empty span{font-size:16px}
  .note{margin-top:22px;display:flex;justify-content:space-between;gap:20px;font-size:15px;line-height:1.7;color:var(--muted)}
  .note b{color:var(--ink);font-weight:600}.warm{margin-top:16px;background:var(--warmbg);color:var(--warm);padding:13px 16px;border-left:3px solid var(--warm);font-size:15px;line-height:1.7}
  footer{margin-top:auto;padding-top:26px;display:flex;justify-content:space-between;gap:24px;border-top:1px solid var(--line);font-size:14px;color:var(--muted);line-height:1.7}
  footer b{color:var(--ink);font-weight:600}
  </style></head><body><main>
    <div class="top"><div class="brand"><i></i>LaptopCheck</div><div class="tag"><b>仅展示正向改善</b>清灰前后实测对比</div></div>
    <h1>验机对比表</h1><p class="sub">CPU-Z 单核 / 多核各 ${esc(meta.rounds)} 轮平均 · FurMark 单烤 ${esc(meta.durationSeconds)} 秒 · ${esc(meta.width)}×${esc(meta.height)}</p>
    <section class="device" aria-label="设备信息">
      <div><span>设备型号</span><b>${esc(device.model)}</b></div>
      <div><span>CPU</span><b>${esc(device.cpu)}</b></div>
      <div><span>GPU</span><b>${esc(device.gpu)}</b></div>
    </section>
    <table><colgroup><col class="metric"><col class="score"><col class="score"><col class="delta"></colgroup>
      <thead><tr><th>测试项目</th><th>清灰前</th><th>清灰后</th><th>变化</th></tr></thead>
      <tbody>${bodyRows}</tbody>
    </table>
    <div class="note"><span><b>测试日期</b> ${esc(device.date)} · <b>共 ${total} 项改善</b></span><span>${esc(device.model)}</span></div>
    <div class="warm">温度上升、跑分下降或提升不足 3% 的项目不列入本表；完整数据、原始日志和未通过项保存在档案中。</div>
    <footer><span><b>仅展示正向变化</b> · 不代表综合性能结论<br>报告编号 ${esc(device.recordId)} · ${esc(device.date)}</span><span>LaptopCheck · 免安装验机</span></footer>
  </main></body></html>`;
}

module.exports = { STYLE_VERSION, measurements, buildTableData, renderTableHtml };
