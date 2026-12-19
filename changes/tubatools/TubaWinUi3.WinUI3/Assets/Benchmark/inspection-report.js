(function () {
  'use strict';

  // ── 基础工具 ──────────────────────────────────────────────
  const esc = value => String(value ?? '').replace(/[&<>"']/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[ch]));
  const NA = '未获取';
  const valid = n => typeof n === 'number' && Number.isFinite(n) && n > 0;
  // 与原报告口径一致：有效读数（正数）保留 1 位小数 + 单位；未测 / 缺失 / -1 一律「未获取」，不填 0。
  const fmt = (n, unit = '', available = true, digits = 1) => available && valid(n) ? n.toFixed(digits) + (unit ? ' ' + unit : '') : NA;
  const text = (s, fallback = '—') => String(s ?? '').trim() ? esc(s) : fallback;
  const pretty = d => esc(JSON.stringify(d, null, 2));

  const STYLE = `<style>
:root{--bg:#0e1116;--surface:#151a21;--surface-2:#1b222b;--line:#29323e;--text:#e8edf3;--muted:#9aa8b6;--dim:#6f7d8c;--accent:#60a5fa;--good:#4ade80;--bad:#f87171;--warn:#fbbf24;
  --good-bg:rgba(74,222,128,.12);--bad-bg:rgba(248,113,113,.12);--accent-bg:rgba(96,165,250,.12);
  --font:'Segoe UI','Microsoft YaHei UI','Microsoft YaHei','PingFang SC','Noto Sans SC',system-ui,sans-serif;--mono:'Cascadia Mono',Consolas,'JetBrains Mono',ui-monospace,Menlo,monospace}
#report{font:15px/1.65 var(--font);color:var(--text);-webkit-font-smoothing:antialiased;text-align:left}
#report *{box-sizing:border-box}
body{margin:0;padding:0;background:var(--bg);color:var(--text);font-family:var(--font)}
#report .wrap{max-width:1320px;margin:0 auto;padding:28px 36px 40px}
#report .page-bar{display:flex;align-items:center;justify-content:space-between;gap:16px;margin:0 0 18px}
#report .page-bar h1{margin:0;font-size:28px;font-weight:700;letter-spacing:.5px;display:flex;align-items:center;gap:12px;line-height:1.25}
#report .brand{display:inline-block;width:34px;height:34px;border-radius:9px;background:linear-gradient(135deg,#60a5fa,#2563eb);flex:0 0 auto}
#report .page-bar .sub{color:var(--muted);font-size:14px;margin-top:4px}
#report .no-print{flex:0 0 auto;background:transparent;color:var(--text);border:1px solid var(--line);border-radius:8px;padding:9px 18px;font:600 14px var(--font);cursor:pointer}
#report .no-print:hover{background:var(--surface-2)}
#report .hero{background:linear-gradient(135deg,var(--surface-2),var(--surface));border:1px solid var(--line);border-radius:16px;padding:24px 28px}
#report .hero-top{display:flex;flex-wrap:wrap;align-items:center;gap:10px 14px;margin:0 0 12px}
#report .model{font-size:24px;font-weight:700;line-height:1.3;overflow-wrap:anywhere}
#report .badge{display:inline-block;padding:3px 12px;border-radius:999px;font-size:14px;font-weight:700;border:1px solid var(--line);color:var(--muted);background:var(--surface-2);white-space:nowrap}
#report .badge.ok{color:var(--good);border-color:rgba(74,222,128,.35);background:var(--good-bg)}
#report .badge.bad{color:var(--bad);border-color:rgba(248,113,113,.35);background:var(--bad-bg)}
#report .badge.warn{color:var(--warn);border-color:rgba(251,191,36,.35);background:rgba(251,191,36,.12)}
#report .verdict{margin:16px 0 0;font-size:15px;color:var(--muted)}
#report .verdict b{color:var(--text);font-weight:600}
#report .verdict .big{font-size:18px;font-weight:700;color:var(--text)}
#report .hero-message{margin:14px 0 0;padding:12px 14px;border-radius:10px;background:var(--bad-bg);color:var(--bad);font-size:15px;overflow-wrap:anywhere}
#report .specs{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px 32px;margin:4px 0 0}
#report .specs div{min-width:0}
#report dt{font-size:13px;color:var(--dim);letter-spacing:.5px}
#report dd{margin:2px 0 0;font-size:16px;font-weight:600;overflow-wrap:anywhere}
#report dd.mono{font-family:var(--mono);font-variant-numeric:tabular-nums}
#report .card{background:var(--surface);border:1px solid var(--line);border-radius:16px;padding:22px 28px;margin-top:18px}
#report h2{margin:0 0 14px;font-size:18px;font-weight:700;display:flex;align-items:baseline;gap:12px;flex-wrap:wrap}
#report h3.sub-title{margin:0 0 10px;font-size:15px;color:var(--accent)}
#report h2 .hint{font-size:13px;font-weight:400;color:var(--dim)}
#report .metrics{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:14px;margin-top:18px}
#report .metric{background:var(--surface);border:1px solid var(--line);border-radius:14px;padding:16px 20px;min-width:0}
#report .metric .label{font-size:14px;color:var(--muted);white-space:nowrap}
#report .metric .number{font:700 36px/1.15 var(--mono);font-variant-numeric:tabular-nums;margin-top:6px;overflow-wrap:anywhere}
#report .metric .number small{font:600 18px var(--font);color:var(--muted);margin-left:4px}
#report .metric.na .number{color:var(--dim);font:600 24px var(--font)}
#report table{width:100%;border-collapse:collapse}
#report .kv th,#report .kv td{padding:9px 8px;border-bottom:1px solid var(--line);vertical-align:top;text-align:left}
#report .kv th{width:200px;font-weight:500;color:var(--muted)}
#report .kv td{font-family:var(--mono);font-variant-numeric:tabular-nums;font-size:16px;overflow-wrap:anywhere}
#report .kv tr:last-child th,#report .kv tr:last-child td{border-bottom:0}
#report .kv td.plain{font-family:var(--font)}
#report .two{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,420px),1fr));gap:8px 40px}
#report .note{margin:14px 0 0;padding:12px 14px;border-radius:10px;background:var(--surface-2);color:var(--muted);font-size:14px;overflow-wrap:anywhere}
#report .note.warn{color:var(--warn)}
#report .cmp{border-collapse:separate;border-spacing:0 8px}
#report .cmp thead th{font-size:16px;font-weight:700;color:var(--muted);padding:6px 18px;text-align:left;border-bottom:1px solid var(--line)}
#report .cmp thead th.num{text-align:right}
#report .cmp td{background:var(--surface-2);padding:16px 18px;vertical-align:middle;transition:filter .12s}
#report .cmp td:first-child{border-radius:12px 0 0 12px;font-size:20px;font-weight:600;width:26%}
#report .cmp td.v{font:600 28px/1.2 var(--mono);font-variant-numeric:tabular-nums;text-align:right;white-space:nowrap}
#report .cmp td.d{border-radius:0 12px 12px 0;font:700 26px/1.25 var(--mono);font-variant-numeric:tabular-nums;text-align:right;white-space:nowrap;width:30%}
#report .cmp td.na-val{color:var(--dim);font-weight:500;font-family:var(--font);font-size:20px}
#report .cmp td.good{color:var(--good);background:var(--good-bg)}
#report .cmp td.bad{color:var(--bad);background:var(--bad-bg)}
#report .cmp td.flat{color:var(--muted)}
#report .cmp td.na{color:var(--dim);font-family:var(--font);font-size:18px;font-weight:500}
#report .cmp tbody tr:hover td{filter:brightness(1.12)}
#report .chart{width:100%;height:auto;display:block}
#report .charts{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,420px),1fr));gap:16px}
#report .chart-box{background:var(--surface-2);border-radius:12px;padding:14px 16px 8px;min-width:0}
#report .chart-box .chart-title{font-size:15px;font-weight:700;margin:0 0 4px;display:flex;justify-content:space-between;gap:8px 12px;flex-wrap:wrap}
#report .chart-box .legend{font-weight:400;color:var(--muted);font-size:13px;white-space:nowrap}
#report .legend i{display:inline-block;width:18px;height:3px;border-radius:2px;vertical-align:middle;margin:0 6px 3px 12px}
#report .placeholder{padding:34px 18px;text-align:center;color:var(--dim);font-size:16px;border:1px dashed var(--line);border-radius:12px}
#report .headline{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,300px),1fr));gap:14px;margin-top:18px}
#report .headline .tile{background:var(--surface);border:1px solid var(--line);border-radius:14px;padding:14px 20px;min-width:0}
#report .headline .label{color:var(--muted);font-size:14px}
#report .headline .pair{display:flex;align-items:baseline;justify-content:space-between;gap:10px;margin-top:6px}
#report .headline .v{font:700 32px/1.15 var(--mono);font-variant-numeric:tabular-nums;white-space:nowrap}
#report .headline .v small{font:600 15px var(--font);color:var(--muted);margin-left:4px}
#report .headline .change{font:700 18px var(--mono);margin-top:6px;text-align:right;overflow-wrap:anywhere}
#report .headline .change.good{color:var(--good)}
#report .headline .change.bad{color:var(--bad)}
#report .headline .change.na{color:var(--dim);font-family:var(--font);font-weight:500;font-size:15px}
#report details{margin-top:18px;border:1px solid var(--line);border-radius:14px;background:var(--surface)}
#report summary{cursor:pointer;padding:16px 28px;font-size:16px;font-weight:700;list-style:none;color:var(--muted)}
#report summary::-webkit-details-marker{display:none}
#report summary::before{content:'▸';display:inline-block;margin-right:10px;transition:transform .15s}
#report details[open] summary::before{transform:rotate(90deg)}
#report details pre{margin:0;padding:4px 28px 22px;max-height:520px;overflow:auto;font:13px/1.55 var(--mono);color:var(--muted);white-space:pre-wrap;overflow-wrap:anywhere}
#report footer{margin:26px 0 0;padding-top:14px;border-top:1px solid var(--line);color:var(--dim);font-size:13px;overflow-wrap:anywhere}
@media (max-width:1100px){
  #report .wrap{padding:20px 18px 30px}
  #report .specs{grid-template-columns:repeat(2,minmax(0,1fr))}
  #report .cmp td:first-child{font-size:18px}
  #report .cmp td.v{font-size:24px}
  #report .cmp td.d{font-size:22px}
  #report .kv th{width:150px}
}
@media (min-width:1900px){
  #report{font-size:17px}
  #report .wrap{max-width:1720px;padding:40px 56px 56px}
  #report .page-bar h1{font-size:34px}
  #report .model{font-size:30px}
  #report .metric .number{font-size:44px}
  #report .cmp td.v{font-size:32px}
  #report .cmp td.d{font-size:30px}
  #report .headline .v{font-size:38px}
}
@media print{
  @page{size:A4;margin:12mm}
  body{background:#fff}
  :root{--bg:#fff;--surface:#fff;--surface-2:#f4f6f9;--line:#d7dde5;--text:#111827;--muted:#4b5563;--dim:#6b7280;--accent:#2563eb;--good:#15803d;--bad:#b91c1c;--warn:#92400e;--good-bg:#eef7f0;--bad-bg:#fdeeee;--accent-bg:#eaf1fe}
  #report .wrap{max-width:none;padding:0}
  #report .no-print{display:none}
  #report .hero,#report .metric,#report .headline .tile,#report .card{border-color:#d7dde5;break-inside:avoid}
  #report details{display:none}
  #report .cmp tbody tr:hover td{filter:none}
}
</style>`;

  // ── 折线图（内联 SVG，无外部依赖）──────────────────────
  let chartId = 0;
  function niceStep(raw) {
    for (const s of [1, 2, 5, 10, 20, 25, 50, 100, 200, 500, 1000]) if (s >= raw) return s;
    return Math.ceil(raw / 1000) * 1000;
  }
  // lines: [{color, dash, points:[{x, y}]}]；只画真实存在的读数，缺失处断开。
  function lineChart(title, legend, lines, unit, ariaLabel) {
    const all = lines.flatMap(l => l.points).filter(p => Number.isFinite(p.x) && Number.isFinite(p.y));
    if (!all.length) return '<div class="chart-box"><div class="chart-title">' + esc(title) + '</div><div class="placeholder">未获取到有效读数，未绘制曲线</div></div>';
    const W = 1000, H = 320, L = 64, R = 28, T = 30, B = 46;
    const xmax = Math.max(1, ...all.map(p => p.x)), ymin = Math.min(...all.map(p => p.y)), ymax = Math.max(...all.map(p => p.y));
    const span = Math.max(ymax - ymin, 8), step = niceStep(span / 4);
    const lo = Math.max(0, Math.floor((ymin - span * 0.12) / step) * step), hi = Math.ceil((ymax + span * 0.12) / step) * step;
    const X = x => L + (W - L - R) * x / xmax, Y = y => T + (H - T - B) * (1 - (y - lo) / (hi - lo || 1));
    const mono = 'style="font-family:var(--mono)"', dim = 'style="fill:var(--dim)"', grid = 'style="stroke:var(--line)"', axis = 'style="stroke:var(--line);opacity:.55"';
    let s = '<svg class="chart" viewBox="0 0 ' + W + ' ' + H + '" role="img" aria-label="' + esc(ariaLabel || title) + '">';
    s += '<defs><clipPath id="c' + chartId + '"><rect x="' + L + '" y="' + T + '" width="' + (W - L - R) + '" height="' + (H - T - B) + '"/></clipPath></defs>';
    for (let v = lo; v <= hi + 1e-9; v += step)
      s += '<line x1="' + L + '" x2="' + (W - R) + '" y1="' + Y(v).toFixed(1) + '" y2="' + Y(v).toFixed(1) + '" ' + grid + '/><text x="' + (L - 10) + '" y="' + (Y(v) + 5).toFixed(1) + '" text-anchor="end" font-size="15" ' + dim + ' ' + mono + '>' + esc(Number.isInteger(v) ? v : v.toFixed(1)) + '</text>';
    const xticks = 6;
    for (let i = 0; i <= xticks; i++) {
      const x = xmax * i / xticks, px = X(x).toFixed(1);
      s += '<line x1="' + px + '" x2="' + px + '" y1="' + T + '" y2="' + (H - B) + '" ' + axis + '/><text x="' + px + '" y="' + (H - B + 26) + '" text-anchor="middle" font-size="15" ' + dim + ' ' + mono + '>' + Math.round(x) + ' s</text>';
    }
    lines.forEach(l => {
      let seg = [], d = '';
      l.points.forEach(p => { if (Number.isFinite(p.x) && Number.isFinite(p.y)) seg.push(X(p.x).toFixed(1) + ',' + Y(p.y).toFixed(1)); else if (seg.length) { d += 'M' + seg.join(' L') + ' '; seg = []; } });
      if (seg.length) d += 'M' + seg.join(' L');
      if (d) s += '<path d="' + d + '" fill="none" style="stroke:' + l.color + '" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"' + (l.dash ? ' stroke-dasharray="10 8"' : '') + ' clip-path="url(#c' + chartId + ')"/>';
    });
    s += '<text x="' + (W - R) + '" y="18" text-anchor="end" font-size="14" ' + dim + '>' + esc(unit) + '</text></svg>';
    chartId++;
    return '<div class="chart-box"><div class="chart-title"><span>' + esc(title) + '</span><span class="legend">' + legend + '</span></div>' + s + '</div>';
  }
  const points = (gpu, key) => (Array.isArray(gpu?.samples) ? gpu.samples : []).map(p => ({x: Number(p.s), y: valid(Number(p[key])) ? Number(p[key]) : NaN})).filter(p => Number.isFinite(p.x));

  // ── 公共块 ───────────────────────────────────────────────
  const pageBar = (title, sub) => '<div class="page-bar"><div><h1><span class="brand"></span>' + esc(title) + '</h1><div class="sub">' + esc(sub) + '</div></div><button class="no-print" onclick="window.print()">打印 / 保存 PDF</button></div>';
  const dl = items => '<dl class="specs">' + items.map(([k, v, mono]) => '<div><dt>' + esc(k) + '</dt><dd' + (mono ? ' class="mono"' : '') + '>' + v + '</dd></div>').join('') + '</dl>';
  const row = (label, value, plain) => '<tr><th>' + esc(label) + '</th><td' + (plain ? ' class="plain"' : '') + '>' + value + '</td></tr>';
  const hardware = d => '<table class="kv">' +
    row('处理器', text(d.cpuName || '未识别')) + row('显卡', text(d.gpuName || '未识别')) + row('机型 / 主板', text(d.motherboardName, '-')) +
    row('内存', text(d.memoryInfo, '-')) + row('硬盘', text(d.diskInfo, '-'), true) + row('显示器', text(d.displayInfo, '-')) + row('操作系统', text(d.osName, '-'), true) + '</table>';
  const hardwareSection = (a, b, same) => '<section class="card"><h2>硬件信息</h2>' + (same ? hardware(a) :
    '<div class="two"><div><h3 class="sub-title">前次记录</h3>' + hardware(a) + '</div><div><h3 class="sub-title">后次记录</h3>' + hardware(b) + '</div></div>') + '</section>';
  const footer = lines => '<footer>图吧工具箱 CE 1.8.1 自用修改版 · 原始成绩、传感器 CSV 和本次记录已留档。<br>' + lines.map(esc).join('<br>') + '</footer>';
  const raw = (title, data) => '<details><summary>' + esc(title) + '</summary><pre>' + pretty(data) + '</pre></details>';
  const tempNote = () => '<p class="note">CPU 温度：本次验机流程（CPU-Z 测试）不采集 CPU 温度，记录中没有 CPU 温度数据，因此不绘制 CPU 温度曲线。</p>';

  // ── 单次验机报告 ─────────────────────────────────────────
  window.buildInspectionReport = function (d) {
    const cpu = d.cpu || {}, gpu = d.gpu || {}, done = d.completedStages || [];
    const cpuDone = done.includes(0), gpuDone = done.includes(4);
    const status = d.runStatus === 'Cancelled' ? '测试已取消' : d.runStatus === 'PartialFailure' ? '部分项目失败' : '测试完成';
    const statusClass = d.runStatus === 'Completed' ? 'ok' : d.runStatus === 'Cancelled' ? 'warn' : 'bad';
    const statusNote = d.runStatus === 'Cancelled' ? '测试已取消，以下仅列已完成项目。' : d.runStatus === 'PartialFailure' ? '部分项目失败，请结合原始记录查看。' : '本次实测结果。';
    const grade = (g, ok) => ok && g ? esc(g) : '—';
    let h = STYLE + '<div class="wrap">' + pageBar('CPU 与 GPU 验机报告', '自用验机 · 图吧工具箱 CE');
    h += '<section class="hero"><div class="hero-top"><span class="badge ' + statusClass + '">' + esc(status) + '</span><span class="model">' + text(d.motherboardName || d.cpuName || '未识别机型') + '</span></div>';
    h += dl([['处理器', text(d.cpuName || '未识别')], ['显卡', text(d.gpuName || '未识别')], ['测试时间', text(d.testTime), true], ['总耗时', text(d.totalDuration), true], ['操作系统', text(d.osName, '-')], ['总体结论', '<span>' + esc(statusNote) + '</span><br>软件评定：<span class="big">CPU-Z ' + grade(cpu.grade, cpuDone) + '</span> · <span class="big">FurMark ' + grade(gpu.grade, gpuDone) + '</span>']]);
    h += '</section>';

    h += '<div class="metrics">';
    [['CPU-Z 单核均分', cpu.singleCoreIterations, '分', cpuDone], ['CPU-Z 多核均分', cpu.multiCoreIterations, '分', cpuDone],
     ['GPU 平均帧率', gpu.avgFps, 'FPS', gpuDone], ['GPU 平均温度', gpu.averageTemperatureC, '℃', gpuDone],
     ['GPU 最高温度', gpu.maximumTemperatureC, '℃', gpuDone], ['GPU 平均功耗', gpu.averagePowerW, 'W', gpuDone]].forEach(([label, v, unit, ok]) => {
      const has = ok && valid(v);
      h += '<div class="metric' + (has ? '' : ' na') + '"><div class="label">' + esc(label) + '</div><div class="number">' + (has ? esc(v.toFixed(1)) + '<small>' + esc(unit) + '</small>' : esc(NA)) + '</div></div>';
    });
    h += '</div>';

    h += '<section class="card"><h2>CPU 成绩 <span class="hint">CPU-Z 三轮取平均，各轮原始成绩单独保留</span></h2><table class="kv">';
    h += row('处理器', text(d.cpuName || '未识别')) + row('单核平均成绩', esc(fmt(cpu.singleCoreIterations, '分', cpuDone))) + row('多核平均成绩', esc(fmt(cpu.multiCoreIterations, '分', cpuDone)));
    h += row('有效轮次', esc(cpuDone ? (cpu.rounds || []).length + ' 轮，各轮原始成绩单独保留' : '未完成'), true) + row('软件评定等级', grade(cpu.grade, cpuDone), true);
    h += '</table>';
    if (cpuDone && cpu.rounds?.length) {
      h += '<table class="kv" style="margin-top:10px"><tr><th>轮次</th><td class="plain">单核 / 多核（CPU-Z 分）</td></tr>';
      cpu.rounds.forEach(r => { h += row('第 ' + esc(r.Round) + ' 轮', esc(fmt(r.SingleCore) + ' / ' + fmt(r.MultiCore))); });
      h += '</table>';
    }
    h += '</section>';

    h += '<section class="card"><h2>GPU 测试 <span class="hint">正式计分期间每秒采样，剔除预热</span></h2><table class="kv">';
    h += row('实际测试显卡', text(gpu.gpuName || d.gpuName || '未识别')) + row('测试参数', 'FurMark Vulkan · 1920 × 1080 · 关闭垂直同步', true);
    h += row('正式计分时长', esc(gpuDone ? fmt(gpu.benchmarkSeconds, '秒') : '未完成')) + row('FurMark 分数', esc(fmt(gpu.furMarkScore, '分', gpuDone)));
    h += row('平均帧率', esc(fmt(gpu.avgFps, 'FPS', gpuDone))) + row('帧率范围', gpuDone && valid(gpu.minFps) && valid(gpu.maxFps) ? esc(gpu.minFps + ' ~ ' + gpu.maxFps + ' FPS') : esc('未获取'));
    h += row('平均温度', esc(fmt(gpu.averageTemperatureC, '℃', gpuDone))) + row('最高温度', esc(fmt(gpu.maximumTemperatureC, '℃', gpuDone))) + row('平均功耗', esc(fmt(gpu.averagePowerW, 'W', gpuDone)));
    h += row('软件评定等级', grade(gpu.grade, gpuDone), true) + row('温度 / 功耗有效样本', esc(gpuDone ? (gpu.temperatureSampleCount || 0) + ' / ' + (gpu.powerSampleCount || 0) + ' 条' : '未完成'), true) + '</table>';
    if (gpuDone && gpu.telemetryWarning) h += '<p class="note warn">' + esc(gpu.telemetryWarning) + '</p>';
    h += '</section>';

    const temps = points(gpu, 't'), powers = points(gpu, 'p'), hasPower = gpuDone && powers.length > 0;
    h += '<section class="card"><h2>温度与功耗曲线 <span class="hint">正式计分期间逐秒采样的原始读数</span></h2><div class="charts">';
    h += gpuDone && temps.length
      ? lineChart('GPU 温度', '<span>平均 ' + esc(fmt(gpu.averageTemperatureC, '℃')) + ' · 最高 ' + esc(fmt(gpu.maximumTemperatureC, '℃')) + '</span>', [{color: 'var(--accent)', points: temps}], '℃', 'GPU 温度随时间变化曲线')
      : '<div class="chart-box"><div class="chart-title">GPU 温度</div><div class="placeholder">GPU 温度未获取，未绘制曲线</div></div>';
    h += hasPower
      ? lineChart('GPU 功耗', '<span>平均 ' + esc(fmt(gpu.averagePowerW, 'W')) + '</span>', [{color: 'var(--warn)', points: powers}], 'W', 'GPU 功耗随时间变化曲线')
      : '<div class="chart-box"><div class="chart-title">GPU 功耗</div><div class="placeholder">' + (gpuDone ? 'GPU 功耗未获取（传感器无有效读数），未绘制曲线' : 'GPU 测试未完成') + '</div></div>';
    h += '</div>' + tempNote() + '</section>';

    h += '<section class="card"><h2>硬件信息</h2>' + hardware(d) + '</section>';
    h += '<p class="note">温度、功耗按实际测试显卡在正式计分期间每秒采样的有效读数计算，剔除预热。成绩和温度、功耗分别记录。多次比较时，请保持相同测试参数、电源、风扇模式与环境条件。</p>';
    h += raw('原始数据（全部字段，未删减）', d) + footer([d.recordDirectory]) + '</div>';
    return h;
  };

  // ── 两次记录对比报告 ─────────────────────────────────────
  function deltaText(r) {
    if (r.delta == null || !Number.isFinite(r.delta)) return '未获取完整数据';
    if (r.unit === '℃') return r.delta < 0 ? '降低 ' + Math.abs(r.delta).toFixed(1) + ' ℃' : r.delta > 0 ? '升高 ' + r.delta.toFixed(1) + ' ℃' : '无变化';
    let t = (r.delta > 0 ? '+' : '') + r.delta.toFixed(1) + ' ' + r.unit;
    if (r.percent != null && Number.isFinite(r.percent)) t += '（' + (r.percent > 0 ? '+' : '') + r.percent.toFixed(2) + '%）';
    return t;
  }
  const tone = r => r.improved === true ? 'good' : r.improved === false ? 'bad' : 'na';
  const cmpRow = (r, unit) => '<tr><td>' + esc(r.label) + '</td><td' + (valid(r.before) ? ' class="v"' : ' class="na-val"') + '>' + esc(fmt(r.before, unit)) + '</td><td' + (valid(r.after) ? ' class="v"' : ' class="na-val"') + '>' + esc(fmt(r.after, unit)) + '</td><td class="d ' + (valid(r.before) && valid(r.after) ? tone(r) : 'na') + '">' + esc(deltaText(r)) + '</td></tr>';

  window.buildInspectionComparisonReport = function (d) {
    const a = d.before || {}, b = d.after || {}, rows = Array.isArray(d.rows) ? d.rows : [], power = d.power || {};
    const sameMachine = (a.cpuName || '') === (b.cpuName || '') && (a.gpuName || '') === (b.gpuName || '');
    const improved = rows.filter(r => r.improved === true).length, regressed = rows.filter(r => r.improved === false).length, unknown = rows.length - improved - regressed;
    const title = d.cleaning ? '清灰前后对比报告' : '两次验机对比报告', pre = d.cleaning ? '清灰前' : '前', post = d.cleaning ? '清灰后' : '后';
    let h = STYLE + '<div class="wrap">' + pageBar(title, d.cleaning ? '自用验机 · 同一台电脑清灰前后' : '自用验机 · 两次记录对比');
    h += '<section class="hero"><div class="hero-top"><span class="badge ' + (d.allowed ? 'ok' : 'bad') + '">' + (d.cleaning ? (d.allowed ? '可作清灰前后对比' : '不可作清灰前后对比') : '完整差值对比') + '</span>';
    h += sameMachine ? '<span class="model">' + text(a.motherboardName || a.cpuName || '未识别机型') + '</span>' : '<span class="model">' + text(a.cpuName || '记录一') + ' ↔ ' + text(b.cpuName || '记录二') + '</span></div>';
    h += dl([['对比方式', '<span>' + (d.cleaning ? '清灰前后对比' : '不同机型对比') + '</span><br>' + esc(sameMachine ? '同一台电脑' : '两次记录来自不同电脑')],
             ['总体结论', '<span class="big">' + improved + '</span> 项改善 · <span class="big">' + regressed + '</span> 项退步' + (unknown ? ' · <span class="big">' + unknown + '</span> 项无法判断' : '')],
             ['处理器', text(a.cpuName || '未识别') + (!sameMachine ? '<br>' + text(b.cpuName || '未识别') : '')],
             ['显卡', text(a.gpuName || '未识别') + (!sameMachine ? '<br>' + text(b.gpuName || '未识别') : '')],
             [pre + '记录时间', text(a.testTime), true], [post + '记录时间', text(b.testTime), true]]);
    if (d.cleaning && !d.allowed) h += '<p class="hero-message">' + esc(d.message || '这两次记录不能作为清灰前后对比。') + '</p>';
    else if (d.message) h += '<p class="note">' + esc(d.message) + '</p>'; // 不同机型模式：软件自带的说明
    h += '</section>';

    const byKey = k => rows.find(r => r.key === k);
    h += '<div class="headline">';
    [['GPU FurMark 分数', 'gpu-score'], ['GPU 平均帧率', 'gpu-fps'], ['GPU 平均温度', 'gpu-temperature']].forEach(([label, key]) => {
      const r = byKey(key); if (!r) return;
      const has = valid(r.before) && valid(r.after);
      h += '<div class="tile"><div class="label">' + esc(label) + '</div><div class="pair"><span class="v">' + esc(fmt(r.before)) + '<small>' + esc(pre) + '</small></span><span class="v">' + esc(fmt(r.after)) + '<small>' + esc(r.unit) + '</small></span></div>';
      h += '<div class="change ' + (has ? tone(r) : 'na') + '">' + esc(has ? deltaText(r) : NA) + '</div></div>';
    });
    h += '</div>';

    h += '<section class="card"><h2>' + (d.cleaning ? '清灰前后对比' : '两次数据对比') + ' <span class="hint">改善项绿色 · 退步项红色 · 变化 = ' + esc(post) + ' − ' + esc(pre) + '</span></h2><table class="cmp"><thead><tr><th>指标</th><th class="num">' + esc(pre) + '</th><th class="num">' + esc(post) + '</th><th class="num">变化</th></tr></thead><tbody>';
    rows.forEach(r => { h += cmpRow(r, r.unit); });
    h += '</tbody></table></section>';

    const pHas = valid(power.before) && valid(power.after);
    h += '<section class="card"><h2>功耗参考 <span class="hint">不计入改善项</span></h2><table class="cmp"><thead><tr><th>指标</th><th class="num">' + esc(pre) + '</th><th class="num">' + esc(post) + '</th><th class="num">变化</th></tr></thead><tbody>';
    h += '<tr><td>' + esc(power.label || 'GPU 平均功耗（参考）') + '</td><td' + (valid(power.before) ? ' class="v"' : ' class="na-val"') + '>' + esc(fmt(power.before, power.unit || 'W')) + '</td><td' + (valid(power.after) ? ' class="v"' : ' class="na-val"') + '>' + esc(fmt(power.after, power.unit || 'W')) + '</td><td class="d ' + (pHas ? 'flat' : 'na') + '">' + esc(deltaText(power)) + '</td></tr>';
    h += '</tbody></table><p class="note">功耗受电源、功率墙与风扇策略影响，只作参考，不参与改善 / 退步判定；未获取到有效读数时如实显示「' + NA + '」。</p></section>';

    const aT = points(a.gpu, 't'), bT = points(b.gpu, 't');
    h += '<section class="card"><h2>GPU 温度曲线对比 <span class="hint">正式计分期间逐秒采样的原始读数</span></h2>';
    if (aT.length || bT.length) {
      const lines = [];
      if (aT.length) lines.push({color: 'var(--muted)', dash: true, points: aT});
      if (bT.length) lines.push({color: 'var(--accent)', dash: false, points: bT});
      h += lineChart('GPU 温度', '<span>' + (aT.length ? '<i style="background:var(--muted)"></i>' + esc(pre) + ' 平均 ' + esc(fmt(a.gpu?.averageTemperatureC, '℃')) : '') + (bT.length ? '<i style="background:var(--accent)"></i>' + esc(post) + ' 平均 ' + esc(fmt(b.gpu?.averageTemperatureC, '℃')) : '') + '</span>', lines, '℃', '两次记录的 GPU 温度曲线对比');
    } else h += '<div class="placeholder">两次记录都没有 GPU 温度读数，未绘制曲线</div>';
    h += tempNote() + '</section>';

    h += hardwareSection(a, b, sameMachine);
    h += '<p class="note">温度、功耗按实际测试显卡在正式计分期间每秒采样的有效读数计算，剔除预热。成绩和温度、功耗分别记录。多次比较时，请保持相同测试参数、电源、风扇模式与环境条件。' + (d.cleaning ? '' : '不同机型对比允许不同平台，差异也可能来自硬件、测试参数与环境。') + '</p>';
    h += raw('原始数据（两次记录与差值计算的全部字段，未删减）', d);
    h += footer([(pre + '：') + (a.recordDirectory || ''), (post + '：') + (b.recordDirectory || '')]) + '</div>';
    return h;
  };

  window.renderInspectionReport = function (d) {
    document.getElementById('report').innerHTML = d && d.comparison ? window.buildInspectionComparisonReport(d) : window.buildInspectionReport(d);
    if (window.chrome?.webview) window.chrome.webview.postMessage(JSON.stringify({type:'report_ready'}));
  };
})();
