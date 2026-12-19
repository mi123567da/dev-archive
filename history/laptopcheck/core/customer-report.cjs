'use strict';
const fs = require('node:fs');
const path = require('node:path');
const {coverData} = require('./report-cover.cjs');

const STYLE_VERSION = 'customer-service-v2';
const esc = x => String(x ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const fmt = x => Number.isFinite(x) ? x.toFixed(2) : '—';
const value = x => Number.isFinite(x) ? x.toLocaleString('en-US', {minimumFractionDigits:2, maximumFractionDigits:2}) : '—';
let font;

function customerData(after, before) {
  const data = coverData(after, before);
  return {...data, positive:data.complete && data.sameProtocol ? data.metrics.filter(m => m.available && m.percent > 0) : []};
}

function renderCustomerReport(after, before) {
  const data = customerData(after, before);
  const best = data.best;
  const paired = Boolean(before);
  const labels = data.qualified ? ['清灰前', '清灰后'] : ['首次测试', '本次复测'];
  const heading = data.qualified ? '清灰维护报告' : paired ? '性能复测报告' : '设备测试报告';
  let title = '清灰前测试记录', number = '已完成采集', unit = '', detail = '等待完成维护后复测';
  if (paired) {
    if (!data.complete || !data.sameProtocol) {
      title = '本次测试记录'; number = '等待完成复测'; detail = '完成相同项目后生成对比';
    } else if (best) {
      title = best.label + (data.qualified ? (best.thermal ? '下降' : '提升') : '实测变化');
      number = (best.thermal ? '' : '+') + fmt(best.thermal ? best.drop : best.percent);
      unit = best.thermal ? '℃' : '%';
      detail = best.thermal ? '同一测试负载 · 平均温度' : best.key === 'fps' ? 'FurMark · GPU 单烤平均帧率' : 'CPU-Z · ' + data.scoreBasis;
    } else {
      title = '本次测试记录'; number = '已完成复测'; detail = '已记录两次测试结果';
    }
  }
  const date = after.startedAt ? String(after.startedAt).slice(0, 10).replaceAll('-', '.') : '日期未记录';
  const id = String(after.id ?? '').slice(0, 8).toUpperCase();
  const hardware = after.hardware ?? {};
  const model = [hardware.system?.manufacturer, hardware.system?.model].filter(Boolean).join(' ') || '设备型号未记录';
  const cpu = hardware.cpu?.model?.trim() || '未记录';
  const gpu = after.protocol?.gpuName || after.renderGpu || '未记录';
  const rows = data.positive.map(m => `<tr>
    <th scope="row">${esc(m.label)}<small>${m.thermal ? '平均温度 / ℃' : m.key === 'fps' ? '平均帧率 / FPS' : 'CPU-Z / 分'}</small></th>
    <td>${value(m.before)}</td><td class="current">${value(m.after)}</td>
    <td class="change">${m.thermal ? '↓ ' + fmt(m.drop) + '<small>℃</small>' : '+' + fmt(m.percent) + '<small>%</small>'}</td>
  </tr>`).join('');
  if (!font) font = fs.readFileSync(path.join(__dirname, '..', 'ui', 'fonts', 'ReportSans.woff')).toString('base64');
  return `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; font-src data:">
  <title>${heading} · LaptopCheck</title><style>
  @font-face{font-family:ReportSans;src:url(data:font/woff;base64,${font}) format('woff');font-weight:100 900;font-display:block}
  :root{--paper:#fff;--ink:#172b3a;--muted:#6c7985;--line:#dce3e8;--accent:#11715d;--mint:#a2ecd0;--hero:#152f3e;--hero-muted:#b6c8d0;--wash:#f3f6f7;--white:#fff}
  *{box-sizing:border-box}html,body{margin:0;background:var(--paper);color:var(--ink);font-family:ReportSans,'Microsoft YaHei',sans-serif;font-synthesis:none}
  body{width:1080px}main{width:100%;min-height:1440px;padding:48px 64px 38px;display:flex;flex-direction:column}
  .masthead{display:flex;justify-content:space-between;align-items:center;padding-bottom:26px;border-bottom:2px solid var(--ink);gap:24px}
  .brand{font-size:29px;font-weight:750;letter-spacing:-1px;display:flex;align-items:center;gap:12px}.brand::before{content:'';width:10px;height:26px;background:var(--accent)}
  .edition{font-size:20px;color:var(--muted);text-align:right;letter-spacing:1px}.heading{display:flex;justify-content:space-between;align-items:flex-end;margin:32px 0 30px;gap:20px}
  h1{font-size:52px;font-weight:700;letter-spacing:1px;margin:0;line-height:1.3}.date{font-size:23px;color:var(--muted);white-space:nowrap;padding-bottom:5px}
  .hero{padding:34px 40px 30px;background:var(--hero);color:var(--white);border-radius:20px;position:relative}
  .hero-top{display:flex;align-items:center;gap:14px;font-size:23px;color:var(--hero-muted)}.hero-top::before{content:'';width:8px;height:8px;border-radius:50%;background:var(--mint)}
  .result{display:flex;justify-content:space-between;align-items:flex-end;gap:24px;margin:14px 0 24px}.number{font-size:152px;font-weight:650;letter-spacing:-8px;line-height:1.12;font-variant-numeric:tabular-nums;white-space:nowrap}.number small{font-size:62px;font-weight:450;letter-spacing:-2px;margin-left:9px;color:var(--mint)}
  .result-label{font-size:24px;line-height:1.5;color:var(--mint);text-align:right;padding-bottom:15px;max-width:190px}.words .number{font-size:58px;letter-spacing:-1px;white-space:normal;line-height:1.45}.hero-detail{font-size:22px;color:var(--hero-muted);padding-top:21px;border-top:1px solid var(--muted);line-height:1.6}
  .section-heading{display:flex;justify-content:space-between;align-items:center;margin:34px 0 14px;gap:20px}h2{font-size:29px;font-weight:650;letter-spacing:.5px;margin:0}.section-heading span{font-size:21px;color:var(--muted)}
  table{border-collapse:collapse;width:100%;table-layout:fixed;font-variant-numeric:tabular-nums}col.metric{width:33%}col.score{width:23%}col.delta{width:21%}
  thead th{font-size:21px;color:var(--muted);font-weight:400;padding:14px 0;border-bottom:1px solid var(--line);text-align:right}thead th:first-child{text-align:left}
  tbody th,tbody td{padding:22px 0 23px;border-bottom:1px solid var(--line);vertical-align:middle}tbody th{text-align:left;font-size:26px;font-weight:600;line-height:1.5}tbody th small{display:block;font-size:19px;color:var(--muted);font-weight:400;line-height:1.6;margin-top:3px}
  tbody td{text-align:right;font-size:29px;font-weight:450;white-space:nowrap}.current{font-weight:650}.change{color:var(--accent);font-size:31px;font-weight:650}.change small{font-size:22px;margin-left:3px}
  .empty{padding:30px 0 42px;font-size:26px;color:var(--muted);border-bottom:1px solid var(--line)}
  .device{background:var(--wash);padding:24px 28px;margin-top:32px;border-left:4px solid var(--accent)}.device h2{font-size:20px;color:var(--muted);font-weight:450;margin-bottom:10px}.model{font-size:27px;font-weight:650;line-height:1.5;overflow-wrap:anywhere}
  .hardware{display:grid;grid-template-columns:48px minmax(0,1fr);column-gap:18px;row-gap:7px;font-size:22px;line-height:1.5;margin-top:13px}.hardware dt{color:var(--muted)}.hardware dd{margin:0;overflow-wrap:anywhere}
  footer{display:flex;justify-content:space-between;gap:22px;align-items:flex-end;margin-top:auto;padding-top:27px;font-size:19px;line-height:1.6;color:var(--muted)}footer span:last-child{white-space:nowrap}
  @media(max-width:767px){body{width:100%}main{min-height:100vh;padding:24px 20px}h1{font-size:30px}.masthead{padding-bottom:16px}.brand{font-size:22px}.edition{font-size:13px}.heading{margin:24px 0}.date{font-size:14px}.hero{padding:23px 22px;border-radius:14px}.hero-top{font-size:16px}.number{font-size:clamp(56px,17vw,116px);letter-spacing:-4px}.number small{font-size:30px;letter-spacing:0}.result-label{font-size:15px;max-width:95px}.hero-detail{font-size:14px}.words .number{font-size:32px}.section-heading{margin-top:26px}h2{font-size:21px}.section-heading span{font-size:13px}thead th{font-size:12px}tbody th{font-size:16px}tbody th small{font-size:11px}tbody td{font-size:16px}.change{font-size:17px}.change small{font-size:12px}.device{padding:18px;margin-top:24px}.device h2{font-size:14px}.model{font-size:18px}.hardware{font-size:13px;grid-template-columns:28px minmax(0,1fr);gap:6px 10px}footer{font-size:11px;gap:10px}}
  @media(max-width:767px){tbody td{font-size:15px}.change{font-size:16px;letter-spacing:-.3px}}
  </style></head><body><main>
  <header class="masthead"><div class="brand">LaptopCheck</div><div class="edition">设备服务 · 测试报告</div></header>
  <div class="heading"><h1>${heading}</h1><span class="date">${esc(date)}</span></div>
  <section class="hero${unit ? '' : ' words'}" aria-label="本次测试结果">
    <div class="hero-top">${esc(title)}</div><div class="result"><div class="number">${esc(number)}${unit ? '<small>' + unit + '</small>' : ''}</div><div class="result-label">${best ? (best.thermal ? '平均温度下降' : data.qualified ? '性能提升' : '实测对比') : ''}</div></div>
    <div class="hero-detail">${esc(detail)}</div>
  </section>
  <section aria-label="测试数据"><div class="section-heading"><h2>实测数据对比</h2><span>${paired ? '两次测试 · 同一设备' : '单次实测'}</span></div>
    ${rows ? `<table><colgroup><col class="metric"><col class="score"><col class="score"><col class="delta"></colgroup><thead><tr><th scope="col">测试项目</th><th scope="col">${labels[0]}</th><th scope="col">${labels[1]}</th><th scope="col">变化</th></tr></thead><tbody>${rows}</tbody></table>` : `<p class="empty">${paired ? '本次暂无可展示的改善指标' : '完成复测后生成前后对比'}</p>`}
  </section>
  <section class="device" aria-label="设备信息"><h2>本次测试设备</h2><div class="model">${esc(model)}</div><dl class="hardware"><dt>CPU</dt><dd>${esc(cpu)}</dd><dt>GPU</dt><dd>${esc(gpu)}</dd></dl></section>
  <footer><span>${data.qualified ? '清灰前后 · 实测对比' : paired ? '测试前后 · 实测对比' : '清灰前 · 实测记录'}</span><span>报告编号 ${esc(id)}</span></footer>
  </main></body></html>`;
}

module.exports = {STYLE_VERSION, customerData, renderCustomerReport};
