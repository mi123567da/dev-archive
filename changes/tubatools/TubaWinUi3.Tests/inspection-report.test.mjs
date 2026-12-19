// 验机报告渲染（inspection-report.js）的 Node 测试：node --test TubaWinUi3.Tests/inspection-report.test.mjs
// 在无浏览器的 vm 上下文里执行真实脚本，断言渲染出的 HTML：不编造数据、不丢「未获取」、改善绿 / 退步红、无外部资源。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const script = fs.readFileSync(path.join(here, '../TubaWinUi3.WinUI3/Assets/Benchmark/inspection-report.js'), 'utf8');
const FORBIDDEN = '仅显示改善项';

function load() {
  const ctx = { window: {}, document: { getElementById: () => ({ innerHTML: '' }) } };
  vm.createContext(ctx);
  vm.runInContext(script, ctx);
  return ctx.window;
}

// 形态与软件 BuildReportJson 的输出一致（数值取自真实记录的量级）。
function record(testTime, values) {
  return {
    inspection: true, recordId: values.id, runStatus: 'Completed', completedStages: [0, 4], requestedStages: [0, 4], recordDirectory: './fixtures/' + values.id,
    testTime, durationMode: '自用验机', totalDuration: '2m56s', cpuName: 'Example CPU 8-Core', gpuName: 'Example GPU 1',
    osName: 'Windows 11 (test)', motherboardName: 'Test board BIOS 1.0', memoryInfo: 'Example RAM 16 GB', diskInfo: 'Test SSD 512 GB', displayInfo: 'Test monitor 1920 x 1080',
    gamingScore: 0, gamingGrade: '', officeScore: 0, officeGrade: '', winScore: 0, winGrade: '', winBestAvgMs: 0,
    cpu: { singleCoreScore: values.single > 600 ? 84 : 60, rounds: [{ Round: 1, SingleCore: values.single + 48, MultiCore: values.multi + 80 }, { Round: 2, SingleCore: values.single, MultiCore: values.multi }], singleCoreIterations: values.single, multiCoreScore: 52, multiCoreIterations: values.multi, latencyScore: 0, latencyMatrix: null, grade: 'B+', totalScore: 68 },
    gpu: {
      gpuName: 'Example GPU 1', gpuIndex: 0, renderScore: 139, renderFps: values.fps, furMarkScore: values.score, avgFps: values.fps, minFps: values.fps - 7, maxFps: values.fps + 3,
      averageTemperatureC: values.temp, maximumTemperatureC: values.temp + 3.321428571428, averagePowerW: values.power ?? null, temperatureSampleCount: 56, powerSampleCount: values.power ? 56 : 0,
      requestedSeconds: 60, benchmarkSeconds: 60.009, telemetryWarning: values.power ? '' : '功耗未获取或采样不足，未填入0。', grade: 'S', totalScore: 139,
      samples: [{ s: 5.027, t: values.temp - 4.7, p: values.power ?? null }, { s: 6.106, t: values.temp - 3, p: values.power ? 139.2 : null }, { s: -1, t: -1, p: -1 }]
    },
    memory: { capacityScore: 0, totalCapacityGB: 0 }, disk: { seqReadScore: 0 }, browser: { totalScore: 0 }, filename: 'x.pdf', appVersion: '1.8.1-selfuse.3'
  };
}
const low = record('2026-12-03 19:18:06', { id: 'fixture-1', single: 476.22, multi: 3049.096666666667, score: 1343, fps: 22, temp: 58.0178571428, power: null });
const high = record('2026-12-03 20:34:08', { id: 'fixture-2', single: 618.3933333333333, multi: 4362.4766666666665, score: 5575, fps: 93, temp: 63.67857142857143, power: null });
const powered = record('2026-12-03 19:39:24', { id: 'fixture-3', single: 607.5666666666667, multi: 3573.316666666667, score: 5470, fps: 91, temp: 77, power: 139.5 });
// 与 C# InspectionComparison.Compare 相同口径的差值（测试里手算，用来核对报告展示）
const rows = [
  { key: 'cpu-single', label: 'CPU-Z 单核均分', unit: '分', before: 476.22, after: 618.3933333333333, improved: true, delta: 142.1733333333333, percent: 29.8546305268061 },
  { key: 'cpu-multi', label: 'CPU-Z 多核均分', unit: '分', before: 3049.096666666667, after: 4362.4766666666665, improved: true, delta: 1313.3799999999997, percent: 43.07118511305952 },
  { key: 'gpu-score', label: 'GPU FurMark 分数', unit: '分', before: 1343, after: 5575, improved: true, delta: 4232, percent: 315.1121353654505 },
  { key: 'gpu-fps', label: 'GPU 平均帧率', unit: 'FPS', before: 22, after: 93, improved: true, delta: 71, percent: 322.72727272727275 },
  { key: 'gpu-temperature', label: 'GPU 平均温度', unit: '℃', before: 58.017857142857146, after: 63.67857142857143, improved: false, delta: 5.660714285714283, percent: null },
  { key: 'gpu-peak', label: 'GPU 最高温度', unit: '℃', before: 59, after: 67, improved: false, delta: 8, percent: null }
];
const power = { key: 'gpu-power', label: 'GPU 平均功耗（参考）', unit: 'W', before: null, after: null, improved: null, delta: null, percent: null };
const comparison = (before, after, extra = {}) => ({ comparison: true, cleaning: true, mode: 'cleaning', before, after, allowed: true, message: '', rows, power, ...extra });

test('单次报告：概览卡 / 关键指标 / 成绩表 / 曲线 / 硬件信息 / 原始数据齐全，数据不编造', () => {
  const w = load(); const h = w.buildInspectionReport(high);
  assert.ok(h.includes('CPU 与 GPU 验机报告'));
  assert.ok(h.includes('Test board BIOS 1.0'), '机型');
  assert.ok(h.includes('测试完成'), '总体结论里的完成状态');
  assert.ok(h.includes('CPU-Z B+') && h.includes('FurMark S'), '软件评定等级来自数据');
  assert.ok(h.includes('2026-12-03 20:34:08') && h.includes('2m56s'));
  assert.ok(h.includes('<div class="number">618.4<small>分</small></div>'), 'CPU-Z 单核均分 618.3933 显示为 618.4（与原报告口径一致）');
  assert.ok(h.includes('<div class="number">93.0<small>FPS</small></div>'));
  assert.ok(h.includes('<div class="number">63.7<small>℃</small></div>'));
  assert.ok(h.includes('<div class="metric na"><div class="label">GPU 平均功耗</div><div class="number">未获取</div>'), '功耗缺失如实显示未获取');
  assert.ok(h.includes('功耗未获取或采样不足，未填入0。'), 'telemetryWarning 原样显示');
  assert.ok(h.includes('第 1 轮') && h.includes('第 2 轮'), '各轮原始成绩保留');
  assert.ok(h.includes('温度 / 功耗有效样本') && h.includes('56 / 0 条'));
  assert.ok(h.includes('<path d="M'), '有温度采样就画曲线');
  assert.ok((h.match(/<svg class="chart"/g) || []).length === 1, '只有温度曲线，功耗不画');
  assert.ok(h.includes('CPU-Z 测试）不采集 CPU 温度'), 'CPU 温度无数据要说明');
  assert.ok(h.includes('硬件信息') && h.includes('Test SSD 512 GB'));
  assert.ok(h.includes('原始数据（全部字段，未删减）') && h.includes('&quot;gamingScore&quot;: 0'), '原始数据折叠区含全部字段');
  assert.ok(h.includes('FurMark Vulkan · 1920 × 1080 · 关闭垂直同步'), '原有测试参数说明保留');
  assert.ok(h.includes('图吧工具箱 CE 1.8.1 自用修改版 · 原始成绩、传感器 CSV 和本次记录已留档。'), '原有页脚保留');
  assert.ok(!h.includes(FORBIDDEN));
  assert.ok(!/https?:\/\//i.test(h), '无外部资源');
});

test('单次报告：有功耗读数时画功耗曲线；取消 / 部分失败如实标注；字符串转义', () => {
  const w = load();
  const p = w.buildInspectionReport(powered);
  assert.ok(p.includes('<div class="number">139.5<small>W</small></div>'));
  assert.ok((p.match(/<svg class="chart"/g) || []).length === 2, '温度 + 功耗两块曲线');
  assert.ok(p.includes('平均 139.5 W'));
  const cancelled = w.buildInspectionReport({ ...high, runStatus: 'Cancelled', completedStages: [0], cpuName: '<img src=x onerror=alert(1)>' });
  assert.ok(cancelled.includes('测试已取消') && cancelled.includes('测试已取消，以下仅列已完成项目。'));
  assert.ok(!cancelled.includes('<img src=x'), 'HTML 注入被转义');
  assert.ok(cancelled.includes('&lt;img src=x onerror=alert(1)&gt;'));
  assert.ok(cancelled.includes('<div class="number">未获取</div>'), '未完成的 GPU 指标不填数');
  assert.ok(!cancelled.includes('<path d="M'), 'GPU 未完成不画曲线');
  const partial = w.buildInspectionReport({ ...high, runStatus: 'PartialFailure' });
  assert.ok(partial.includes('部分项目失败，请结合原始记录查看。'));
  const zero = w.buildInspectionReport({ ...high, cpu: { ...high.cpu, singleCoreIterations: 0, multiCoreIterations: -1 } });
  assert.ok(zero.includes('<div class="metric na"><div class="label">CPU-Z 单核均分</div><div class="number">未获取</div>'));
  assert.ok(zero.includes('<div class="metric na"><div class="label">CPU-Z 多核均分</div><div class="number">未获取</div>'), '0 / -1 不是成绩，不显示成 0.0');
});

test('对比报告：改善绿 / 退步红、功耗单独分区、差值文字与对比窗口口径一致', () => {
  const w = load(); const h = w.buildInspectionComparisonReport(comparison(low, high));
  assert.ok(h.includes('清灰前后对比报告'));
  assert.ok(h.includes('可作清灰前后对比'));
  assert.ok(h.includes('4</span> 项改善') && h.includes('2</span> 项退步'), '4 项改善 2 项退步，由数据数出来');
  assert.ok(h.includes('2026-12-03 19:18:06') && h.includes('2026-12-03 20:34:08'));
  // 改善 → 绿色 good；退步 → 红色 bad
  assert.ok(h.includes('<td class="d good">+142.2 分（+29.85%）</td>'), '单核 +142.2 分');
  assert.ok(h.includes('<td class="d good">+71.0 FPS（+322.73%）</td>'));
  assert.ok(h.includes('<td class="d good">+4232.0 分（+315.11%）</td>'));
  assert.ok(h.includes('<td class="d bad">升高 5.7 ℃</td>'), '温度升高 = 退步 = 红色');
  assert.ok(h.includes('<td class="d bad">升高 8.0 ℃</td>'));
  // 前 / 后数值
  assert.ok(h.includes('<td class="v">476.2 分</td>') && h.includes('<td class="v">618.4 分</td>'));
  assert.ok(h.includes('<td class="v">22.0 FPS</td>') && h.includes('<td class="v">93.0 FPS</td>'));
  assert.ok(h.includes('<td class="v">58.0 ℃</td>') && h.includes('<td class="v">63.7 ℃</td>'));
  // 功耗参考单独分区，且未获取如实显示
  assert.ok(h.includes('功耗参考 <span class="hint">不计入改善项</span>'));
  assert.ok(h.includes('GPU 平均功耗（参考）</td><td class="na-val">未获取</td><td class="na-val">未获取</td><td class="d na">未获取完整数据</td>'));
  assert.ok(h.includes('<div class="headline">'), '顶部三条醒目对比');
  assert.ok((h.match(/<path d="M/g) || []).length === 2, '前后两条温度曲线');
  assert.ok(h.includes('不采集 CPU 温度'));
  assert.ok(h.includes('原始数据（两次记录与差值计算的全部字段，未删减）'));
  assert.ok(!h.includes(FORBIDDEN));
  assert.ok(!/https?:\/\//i.test(h));
});

test('对比报告：不可比时显示原因且不带窗口操作语；不同机型模式用「前 / 后」表头', () => {
  const w = load();
  const denied = w.buildInspectionComparisonReport(comparison(low, high, { allowed: false, message: '这两次记录的电脑、测试工具版本或参数不一致，不能作为清灰前后对比。' }));
  assert.ok(denied.includes('不可作清灰前后对比'));
  assert.ok(denied.includes('<p class="hero-message">这两次记录的电脑、测试工具版本或参数不一致，不能作为清灰前后对比。</p>'));
  const powerRow = { key: 'gpu-power', label: 'GPU 平均功耗（参考）', unit: 'W', before: 99.9, after: 129.9, improved: null, delta: 30, percent: null };
  const otherMachine = { ...powered, cpuName: 'AMD Ryzen 9 9955HX', gpuName: 'NVIDIA GeForce RTX 5070 Ti Laptop GPU' };
  const ordinary = w.buildInspectionComparisonReport({ comparison: true, cleaning: false, mode: 'ordinary', before: otherMachine, after: high, allowed: true, message: '完整显示两次数据与“后 − 前”差值；允许不同平台，差异也可能来自硬件、测试参数与环境。', rows, power: powerRow });
  assert.ok(ordinary.includes('两次验机对比报告'));
  assert.ok(ordinary.includes('<th class="num">前</th><th class="num">后</th>'), '不同机型模式不写「清灰前 / 清灰后」');
  assert.ok(ordinary.includes('<td class="v">99.9 W</td><td class="v">129.9 W</td><td class="d flat">+30.0 W</td>'), '功耗参考只给差值、不着色');
  assert.ok(ordinary.includes('不同机型对比允许不同平台，差异也可能来自硬件、测试参数与环境。'));
  assert.ok(ordinary.includes('两次记录来自不同电脑'));
  assert.ok(ordinary.includes('前次记录</h3>') && ordinary.includes('后次记录</h3>'), '不同电脑分别列出硬件信息');
  assert.ok(ordinary.includes('AMD Ryzen 9 9955HX') && ordinary.includes('Example CPU 8-Core'));
  // 同一台电脑时不重复列两份硬件信息
  assert.ok(!w.buildInspectionComparisonReport(comparison(low, high)).includes('前次记录</h3>'));
});

test('渲染入口与样式：深色专业风格、1366→2560 响应式、打印样式、无外部字体 / 脚本', () => {
  const w = load();
  assert.equal(typeof w.renderInspectionReport, 'function');
  const style = w.buildInspectionReport(high).slice(0, w.buildInspectionReport(high).indexOf('</style>'));
  for (const needle of ['--bg:#0e1116', '.cmp td.good{color:var(--good)', '.cmp td.bad{color:var(--bad)', '@media (min-width:1900px)', '@media print{', 'font-variant-numeric:tabular-nums', '.no-print{display:none}'])
    assert.ok(style.includes(needle), needle);
  assert.ok(!/@import|url\(|<link|fonts\.googleapis/i.test(style), '不引用外部资源');
  assert.ok(!script.includes(FORBIDDEN));
  assert.ok(!script.includes('</script'));
});
