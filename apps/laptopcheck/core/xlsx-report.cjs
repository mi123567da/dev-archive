'use strict';
const XLSX = require('xlsx');
const { buildTableData, measurements } = require('./positive-report.cjs');

const fmt = (x, digits = 2) => Number.isFinite(x) ? Number(x.toFixed(digits)) : null;

function sheetFromRows(rows, widths) {
  const ws = XLSX.utils.aoa_to_sheet(rows);
  if (widths) ws['!cols'] = widths.map((w) => ({ wch: w }));
  return ws;
}

function buildWorkbook(before, after) {
  const data = buildTableData(before, after);
  const a = measurements(after);
  const b = measurements(before);
  const wb = XLSX.utils.book_new();

  const summary = [
    ['LaptopCheck 验机对比档案'],
    ['设备型号', data.device.model],
    ['CPU', data.device.cpu],
    ['GPU', data.device.gpu],
    ['测试日期', data.device.date],
    ['对比类型', '清灰前 → 清灰后'],
    ['说明', '仅“对比表”展示正向改善；本工作簿保留完整测量和未列入项。'],
    [],
    ['测试项目', '说明', '清灰前', '清灰后', '变化%', '变化值', '单位', '是否列入'],
  ];
  for (const m of data.allRows) {
    const included = data.rows.some((x) => x.key === m.key);
    summary.push([
      m.label,
      m.detail,
      fmt(m.before, m.unit === '℃' || m.unit === 'W' ? 1 : 2),
      fmt(m.after, m.unit === '℃' || m.unit === 'W' ? 1 : 2),
      m.change ? fmt(m.change.percent, 2) : null,
      m.change ? fmt(m.change.absolute, m.unit === '℃' || m.unit === 'W' ? 1 : 2) : null,
      m.unit,
      included ? '是' : (m.available ? '否（未达到正向阈值）' : '否（缺少数据）'),
    ]);
  }
  const ws1 = sheetFromRows(summary, [22, 28, 14, 14, 12, 12, 8, 22]);
  XLSX.utils.book_append_sheet(wb, ws1, '对比表');

  const rounds = [['CPU-Z 逐轮成绩'], ['轮次', '单核', '多核', '日期', '耗时(秒)']];
  for (const run of (after.runs || [])) {
    rounds.push([run.round, fmt(run.single, 2), fmt(run.multi, 2), run.startedAt || '', fmt(run.durationSeconds, 1)]);
  }
  rounds.push([]);
  rounds.push(['FurMark 汇总', '数值']);
  rounds.push(['平均 FPS', fmt(a?.fps, 2)]);
  rounds.push(['最高 FPS', fmt(a?.fpsMax, 2)]);
  rounds.push(['GPU 最高温度(℃)', fmt(a?.gpuTempMax, 1)]);
  rounds.push(['GPU 平均温度(℃)', fmt(a?.gpuTempAvg, 1)]);
  rounds.push(['CPU 最高温度(℃)', fmt(a?.cpuTempMax, 1)]);
  rounds.push(['CPU 平均功耗(W)', fmt(a?.cpuPowerAvg, 1)]);
  rounds.push(['GPU 平均功耗(W)', fmt(a?.gpuPowerAvg, 1)]);
  if (b) {
    rounds.push([]);
    rounds.push(['清灰前 CPU 单核 / 多核', fmt(b.single, 2), fmt(b.multi, 2)]);
    rounds.push(['清灰后 CPU 单核 / 多核', fmt(a?.single, 2), fmt(a?.multi, 2)]);
  }
  const ws2 = sheetFromRows(rounds, [26, 14, 14, 24, 12]);
  XLSX.utils.book_append_sheet(wb, ws2, '成绩与汇总');

  const header = ['时间', '阶段', 'CPU温度(℃)', 'GPU温度(℃)', 'CPU功耗(W)', 'GPU功耗(W)', 'CPU热点(℃)', 'CPU供电(℃)', 'GPU显存结温(℃)', 'SSD温度(℃)', '主板温度(℃)'];
  const rows = [['HWiNFO 原始温度 / 功耗采样（清灰后）'], header];
  const samples = [...(after.cpuSamples || []), ...(after.samples || [])]
    .filter((x) => x && x.timestamp)
    .sort((x, y) => Date.parse(x.timestamp) - Date.parse(y.timestamp));
  const seen = new Set();
  for (const s of samples) {
    const key = s.timestamp + '|' + (s.phase || '');
    if (seen.has(key)) continue;
    seen.add(key);
    rows.push([
      s.timestamp,
      s.phase || '',
      fmt(s.cpuTemp, 1),
      fmt(s.gpuTemp, 1),
      fmt(s.cpuPower, 1),
      fmt(s.gpuPower, 1),
      fmt(s.cpuHotspotTemp, 1),
      fmt(s.cpuVrmTemp, 1),
      fmt(s.gpuVramTemp, 1),
      fmt(s.ssdTemp, 1),
      fmt(s.motherboardTemp, 1),
    ]);
  }
  const ws3 = sheetFromRows(rows, [26, 10, 12, 12, 12, 12, 12, 12, 14, 12, 12]);
  XLSX.utils.book_append_sheet(wb, ws3, '原始采样');

  return { workbook: wb, data };
}

function writeXlsx(before, after, file) {
  const { workbook } = buildWorkbook(before, after);
  XLSX.writeFile(workbook, file, { compression: true });
  return file;
}

module.exports = { buildWorkbook, writeXlsx };
