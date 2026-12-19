'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const helper = path.resolve(__dirname, '..', 'core', 'cpuz-bench.ps1');
const powershell = path.join(process.env.WINDIR || process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');

test('CPU-Z helper is BOM encoded and parses in Windows PowerShell 5.1', { skip: process.platform !== 'win32' }, () => {
  const bytes = fs.readFileSync(helper);
  assert.deepEqual([...bytes.subarray(0, 3)], [0xef, 0xbb, 0xbf]);
  const script = "$tokens=$null;$errors=$null;[System.Management.Automation.Language.Parser]::ParseFile($args[0],[ref]$tokens,[ref]$errors)|Out-Null;if($errors.Count){$errors|Out-String|Write-Error;exit 1}";
  const encoded = Buffer.from(script.replace('$args[0]', `'${helper.replace(/'/g, "''")}'`), 'utf16le').toString('base64');
  const result = spawnSync(powershell, ['-NoProfile', '-EncodedCommand', encoded], { encoding: 'utf8', windowsHide: true, timeout: 10000 });
  assert.equal(result.status, 0, result.stderr || result.stdout);
});

test('missing CPU-Z fails and writes an error instead of a score', { skip: process.platform !== 'win32' }, () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'cpuz-contract-'));
  const output = path.join(directory, 'round.json');
  try {
    const result = spawnSync(powershell, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', helper, '-Exe', path.join(directory, 'missing.exe'), '-Output', output], { encoding: 'utf8', windowsHide: true, timeout: 10000 });
    assert.equal(result.status, 1, result.stdout + result.stderr);
    const report = JSON.parse(fs.readFileSync(output, 'utf8'));
    assert.match(report.error, /does not exist/);
    assert.equal(report.single, undefined);
    assert.equal(report.multi, undefined);
    assert.ok(Date.parse(report.startedAt) <= Date.parse(report.finishedAt));
  } finally { fs.rmSync(directory, { recursive: true, force: true }); }
});

test('cancelled CPU-Z is reported as stopped even when no result file was produced', { skip: process.platform !== 'win32' }, async t => {
 const directory=fs.mkdtempSync(path.join(os.tmpdir(),'cpuz-cancel-contract-'));t.after(()=>fs.rmSync(directory,{recursive:true,force:true}));
 const controller=new AbortController();controller.abort();
 await assert.rejects(require('../core/cpuz.cjs').benchmark({path:path.join(directory,'unused.exe')},directory,controller.signal),e=>e.name==='AbortError'&&/已停止/.test(e.message)&&e.cleanupVerified===true);
 assert.equal(fs.existsSync(path.join(directory,'result.json')),false);
});
