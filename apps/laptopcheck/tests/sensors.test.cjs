"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { readSensorCsv } = require("../core/sensors.cjs");
const header = 'Date,Time,CPU (Tctl/Tdie) [℃],CPU Package Power [W],Core Effective Clocks (avg) [MHz],Total CPU Usage [%],GPU Temperature [℃],GPU Clock [MHz],GPU Temperature [℃],GPU Power [W],GPU Clock [MHz],GPU Core Load [%],';
const cpu = 'CPU [#0]: AMD Ryzen 9: Enhanced';
const groups = ['', '', cpu, cpu, cpu, cpu, 'GPU [#1]: AMD Radeon 610M', 'GPU [#1]: AMD Radeon 610M', 'GPU [#0]: NVIDIA GeForce RTX 5070 Ti Laptop', 'GPU [#0]: NVIDIA GeForce RTX 5070 Ti Laptop', 'GPU [#0]: NVIDIA GeForce RTX 5070 Ti Laptop', 'GPU [#0]: NVIDIA GeForce RTX 5070 Ti Laptop', ''].join(',');
function fixture(t, text, sidecar = true) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sensor-test-')); t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const file = path.join(dir, 'sensors.csv'); fs.writeFileSync(file, header + '\n' + text);
  if (sidecar) fs.writeFileSync(file + '.mapping.json', JSON.stringify({ header, groups }));
  return file;
}
test('maps the chosen dedicated GPU using real footer identity rather than column order', (t) => {
  const file = fixture(t, '13.10.2026,12:00:00.000,72,45,3100,95,61,600,55,110,1800,99,\n13.10.2026,12:00:01.001,73,46,3200,96,62,600,56,111,1810,98,\n');
  const result = readSensorCsv(file, { gpuName: 'NVIDIA GeForce RTX 5070 Ti Laptop' });
  assert.equal(result.rows.length, 2); assert.equal(result.rows[0].gpuTemp, 55); assert.equal(result.rows[0].gpuPower, 110);
  assert.equal(result.rows[0].cpuMHz, 3100); assert.equal(result.rows[0].cpuLoad, 95); assert.equal(result.rows[0].gpuLoad, 99);
  assert.match(result.mapping.gpuTemp.device, /RTX 5070/); assert.equal(Date.parse(result.rows[1].timestamp) - Date.parse(result.rows[0].timestamp), 1001);
});
test('requires explicit GPU selection on hybrid laptops', (t) => {
  const file = fixture(t, ''); assert.throws(() => readSensorCsv(file), /multiple GPUs/);
  assert.throws(() => readSensorCsv(file, { gpuName: 'RTX 4090' }), /unambiguous/);
});
test('rejects duplicate timestamps, missing temperatures, and an incomplete live row', (t) => {
  const file = fixture(t, '13.10.2026,12:00:00.000,72,45,3100,95,61,600,55,110,1800,99,\n13.10.2026,12:00:00.000,72,45,3100,95,61,600,55,110,1800,99,\n13.10.2026,12:00:01.000,,45,3100,95,61,600,55,110,1800,99,\n13.10.2026,12:00:02.000,73,46');
  assert.equal(readSensorCsv(file, { gpuName: 'RTX 5070 Ti Laptop' }).rows.length, 1);
});
test('reads a completed HWiNFO log footer without a sidecar', (t) => {
  const file = fixture(t, '13.10.2026,12:00:00.000,72,45,3100,95,61,600,55,110,1800,99,\n' + header + '\n' + groups + '\n', false);
  assert.equal(readSensorCsv(file, { gpuName: 'RTX 5070 Ti Laptop' }).rows[0].gpuTemp, 55);
});
test('handles HWiNFO unquoted drive-letter commas in device footer', (t) => {
  const file = fixture(t, '13.10.2026,12:00:00.000,72,45,3100,95,61,600,55,110,1800,99,\n');
  const modified = groups.split(','); modified[3] = 'Drive: Example SSD [E:, F:]';
  fs.writeFileSync(file + '.mapping.json', JSON.stringify({ header, groups: modified.join(',') }));
  assert.equal(readSensorCsv(file, { gpuName: 'RTX 5070 Ti Laptop' }).rows[0].gpuTemp, 55);
});

test('partial live identity footer cannot replace the verified startup mapping',t=>{
 const row='13.10.2026,12:00:00.000,72,45,3100,95,61,600,55,110,1800,99,\n';
 const file=fixture(t,row.repeat(2500)+',,CPU [#0]: AMD Ryzen 9: Enhanced,GPU [#0]: NVIDIA GeForce RTX 5070 Ti Laptop');
 const result=readSensorCsv(file,{gpuName:'RTX 5070 Ti Laptop',tailRows:30});
 assert.equal(result.rows.at(-1).gpuTemp,55);assert.match(result.mapping.gpuTemp.device,/RTX 5070/);
});
