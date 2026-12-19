"use strict";
const fs = require("node:fs");

function csvRecords(text) {
  const result = []; let row = [], field = "", quoted = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (ch === '"') { if (quoted && text[i + 1] === '"') { field += '"'; i++; } else quoted = !quoted; }
    else if (ch === "," && !quoted) { row.push(field); field = ""; }
    else if (ch === "\n" && !quoted) { row.push(field.replace(/\r$/, "")); result.push(row); row = []; field = ""; }
    else field += ch;
  }
  // A live writer can leave an incomplete row. Never invent a sample from it.
  return result;
}
function number(value) {
  if (value === undefined || value === null || !String(value).trim()) return null;
  const n = Number(String(value).trim().replace(",", "."));
  return Number.isFinite(n) ? n : null;
}
function sourceTime(date, time) {
  const d = String(date).match(/^(\d{1,2})\.(\d{1,2})\.(\d{4})$/);
  const t = String(time).match(/^(\d{1,2}):(\d{1,2}):(\d{1,2})(?:\.(\d{1,3}))?$/);
  if (!d || !t) return null;
  const value = new Date(+d[3], +d[2] - 1, +d[1], +t[1], +t[2], +t[3], +(t[4] || "0").padEnd(3, "0"));
  if (value.getFullYear() !== +d[3] || value.getMonth() !== +d[2] - 1 || value.getDate() !== +d[1]) return null;
  return value.toISOString();
}
const normalized = (s) => String(s).toLowerCase().replace(/\b(?:nvidia|amd|geforce|radeon|gpu|tm)\b/g, "").replace(/[^\p{L}\p{N}]/gu, "");
// HWiNFO 8.26 does not quote commas in the drive letter list of the final
// identity footer (for example Drive: ... [E:, F:]). Those belong to one device.
function deviceGroups(line) {
  return csvRecords(line.replace(/\[[^\]]*\]/g, (s) => s.replace(/,/g, "\u0001")) + "\n")[0].map((s) => s.replace(/\u0001/g, ","));
}
function readSensorCsv(file, options = {}) {
  let raw;
  if (options.tailRows && fs.statSync(file).size > 131072) {
    const fd = fs.openSync(file, 'r');
    try {
      const size = fs.fstatSync(fd).size, first = Buffer.alloc(Math.min(65536, size));
      fs.readSync(fd, first, 0, first.length, 0);
      const headerLine = first.toString('utf8').replace(/^\uFEFF/, '').split('\n')[0];
      const start = Math.max(0, size - Math.max(131072, options.tailRows * 8192)), tail = Buffer.alloc(size - start);
      fs.readSync(fd, tail, 0, tail.length, start);
      const text = tail.toString('utf8'), lines = (start ? text.slice(text.indexOf('\n') + 1) : text).split('\n');
      const footer = lines.findLast(line => line.startsWith(',,') && /GPU \[#\d+\]:/.test(line));
      raw = headerLine + '\n' + lines.filter(line => /^\d{1,2}\.\d{1,2}\./.test(line)).slice(-options.tailRows).join('\n') + '\n' + (footer ? footer + '\n' : '');
    } finally { fs.closeSync(fd); }
  } else raw = fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '');
  const records = csvRecords(raw);
  const header = records.find((r) => r[0] === "Date" && r[1] === "Time");
  if (!header) throw new Error("HWiNFO CSV header missing");
  const footerLine = raw.split(/\r?\n/).findLast((line) => line.startsWith(",,") && /GPU \[#\d+\]:/.test(line));
  let groups = footerLine ? deviceGroups(footerLine) : null;
  // The live writer can append a partial footer. Prefer the completed startup
  // probe only after verifying that its complete header matches this log.
  if (fs.existsSync(file + ".mapping.json")) {
    const sidecar = JSON.parse(fs.readFileSync(file + ".mapping.json", "utf8").replace(/^\uFEFF/, ""));
    const expected = csvRecords(sidecar.header + "\n")[0];
    if (JSON.stringify(expected) !== JSON.stringify(header)) throw new Error("HWiNFO live header differs from device mapping probe");
    groups = deviceGroups(sidecar.groups);
  }
  if (!groups || groups.length !== header.length) throw new Error("HWiNFO device identity mapping missing");
  const gpuGroups = [...new Set(groups.filter((g) => /^GPU \[#\d+\]:/.test(g)))];
  let gpuGroup;
  if (options.gpuName) {
    const target = normalized(options.gpuName);
    const candidates = gpuGroups.filter((g) => normalized(g.replace(/^GPU \[#\d+\]:\s*/, "")) === target);
    if (candidates.length !== 1) throw new Error("Selected GPU has no unambiguous HWiNFO sensor mapping: " + options.gpuName);
    gpuGroup = candidates[0];
  } else {
    if (gpuGroups.length !== 1) throw new Error("Select the tested GPU when multiple GPUs are present");
    gpuGroup = gpuGroups[0];
  }
  const pick = (patterns, predicate) => {
    for (const pattern of patterns) {
      const index = header.findIndex((name, i) => predicate(groups[i]) && pattern.test(name));
      if (index >= 0) return { index, column: header[index], device: groups[index] };
    }
    return null;
  };
  const cpu = (g) => /^CPU \[#\d+\]/.test(g);
  const gpu = (g) => g === gpuGroup;
  const mapping = {
    cpuTemp: pick([/^CPU \(Tctl\/Tdie\) /i, /^CPU Package /i, /^CPU (?:Die|外壳)/i], cpu),
    cpuPower: pick([/^CPU (?:Package Power|封装功率) /i], cpu),
    cpuMHz: pick([/^(?:Core Effective Clocks|核心有效频率) \(avg\)/i, /^(?:Average Effective Clock|平均有效频率) /i, /^(?:Core Clocks|核心频率) \(avg\)/i], cpu),
    cpuLoad: pick([/^(?:Total CPU Usage|CPU 总使用率) /i], cpu),
    gpuTemp: pick([/^GPU (?:Temperature|温度) /i], gpu),
    gpuPower: pick([/^GPU (?:Power|功率) /i, /^GPU ASIC Power /i], gpu),
    gpuMHz: pick([/^GPU (?:Clock|频率) /i], gpu),
    gpuLoad: pick([/^GPU (?:Core Load|核心使用率) /i, /^GPU (?:Utilization|使用率) /i], gpu),
  };
  if (!mapping.cpuTemp || !mapping.gpuTemp) throw new Error("CPU package/die or selected GPU temperature column missing");
  // Supplementary temperatures are best-effort: HWiNFO exposes different
  // columns per laptop. Missing columns stay null; no value is invented.
  const indexes = (patterns, predicate) => header.flatMap((name, i) => predicate(groups[i]) && patterns.some((p) => p.test(name)) ? [i] : []);
  const extra = {
    cpuHotspotTemp: indexes([/^CPU IOD Hotspot/i, /^CPU 热点/i], cpu),
    cpuVrmTemp: indexes([/^CPU VDDCR_VDD VRM/i, /^CPU VDDCR_SOC VRM/i, /^CPU VDD_MISC VRM/i, /^CPU 供电温度/i], cpu),
    gpuVramTemp: indexes([/^显存结温/i, /^GPU Memory Junction/i], gpu),
    ssdTemp: indexes([/^磁盘温度(?:\s*\d+)?\s*\[/i, /^Drive Temperature/i], (g) => /^(?:S\.M\.A\.R\.T\.|Drive:)/i.test(g)),
    motherboardTemp: indexes([/^主板温度/i, /^Motherboard Temperature/i], (g) => /^(?:主板|Motherboard)/i.test(g)),
    batteryTemp: indexes([/^电池温度/i, /^Battery Temperature/i], (g) => /^(?:电池|Battery)/i.test(g)),
  };
  const maxOf = (record, list) => {
    const values = list.map((i) => number(record[i])).filter((v) => v !== null);
    return values.length ? Math.max(...values) : null;
  };
  const rows = []; let lastTimestamp = -Infinity;
  for (const record of records) {
    const timestamp = sourceTime(record[0], record[1]);
    if (!timestamp || record.length !== header.length) continue;
    const ms = Date.parse(timestamp); if (ms <= lastTimestamp) continue;
    const row = { timestamp, sourceTimestamp: timestamp };
    for (const [key, entry] of Object.entries(mapping)) row[key] = entry ? number(record[entry.index]) : null;
    for (const [key, list] of Object.entries(extra)) row[key] = maxOf(record, list);
    if (row.cpuTemp === null || row.gpuTemp === null) continue;
    rows.push(row); lastTimestamp = ms;
  }
  return { rows, mapping, gpuGroup, source: "HWiNFO GUI CSV", lastSourceTimestamp: rows.at(-1)?.sourceTimestamp || null };
}
module.exports = { readSensorCsv, csvRecords };
