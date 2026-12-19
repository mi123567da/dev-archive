import { chromium } from 'playwright';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

const BASE = 'http://127.0.0.1:8137/';
const SHOTS = fileURLToPath(new URL('./shots/', import.meta.url));
fs.mkdirSync(SHOTS, { recursive: true });

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1366, height: 768 } });
const errors = [];
page.on('console', m => { if (m.type() === 'error') errors.push(`[error] ${m.text()}`); });
page.on('pageerror', e => errors.push(`[pageerror] ${e.message}`));

const shot = async (name) => {
  await page.waitForTimeout(500);
  await page.screenshot({ path: `${SHOTS}${name}.png` });
  console.log('shot:', name);
};
const st = () => page.evaluate(() => window.__test.state());
const tp = async (x, z) => { await page.evaluate(([x, z]) => window.__test.teleport(x, z), [x, z]); await page.waitForTimeout(350); };
const pressE = async () => { await page.keyboard.press('KeyE'); await page.waitForTimeout(320); };

async function useNearby(expectDialog = true) {
  await pressE();
  if (expectDialog) await finishDialog();
}
async function finishDialog(maxPresses = 16) {
  for (let i = 0; i < maxPresses; i++) {
    const s = await st();
    if (!s.dialog) return true;
    await pressE();
  }
  return false;
}

try {
  await page.goto(BASE, { waitUntil: 'load' });
  await page.waitForFunction(() => window.__test && window.__test.ready, null, { timeout: 30000 });
  await shot('00-title');

  await page.click('#btn-start');
  await page.waitForTimeout(900);
  await shot('01-spawn');

  // --- real keyboard movement check ---
  const p0 = (await st()).pos;
  await page.keyboard.down('w');
  await page.waitForTimeout(1200);
  await page.keyboard.up('w');
  await page.waitForTimeout(250);
  const p1 = (await st()).pos;
  console.log('move check:', p0.map(v => v.toFixed(1)).join(','), '->', p1.map(v => v.toFixed(1)).join(','), 'dz=', (p1[1] - p0[1]).toFixed(2));

  // === Route A: villager → hut → upstream → platform view → log(blocked) → winch → blocked gate → log → winch → ending ===
  await tp(-7.2, 43.5);
  console.log('villager prompt =', (await st()).prompt);
  await pressE(); await shot('03-villager-dialog'); await finishDialog();
  let s = await st();
  console.log('A1 villager talked=', s.talkedVillager, 'dialogClosed=', !s.dialog);

  await tp(-4.6, 8.8);
  await tp(-6.2, 9.1);
  console.log('miller prompt =', (await st()).prompt);
  await pressE(); await shot('05-miller-dialog'); await finishDialog();
  s = await st();
  console.log('A2 miller met=', s.metMiller, 'clues=', JSON.stringify(s.clues));

  await tp(-17.4, -15.1);
  console.log('upstream prompt =', (await st()).prompt);
  await pressE(); await shot('07-upstream'); await finishDialog();
  s = await st();
  console.log('A3 upstream clues=', JSON.stringify(s.clues));

  await tp(-9.9, 8.4);
  console.log('platformView prompt =', (await st()).prompt);
  await pressE(); await finishDialog();
  await shot('08-wheel-view');
  s = await st();
  console.log('A4 pressure clues=', JSON.stringify(s.clues));

  await tp(-9.4, 10.5);
  console.log('driftwood prompt =', (await st()).prompt);
  await pressE(); await shot('09-log-blocked'); await finishDialog();
  s = await st();
  console.log('A5 log blocked: cleared=', s.logCleared, 'gate=', s.gate);

  await tp(-12.55, 4.85);
  console.log('winch prompt =', (await st()).prompt);
  await pressE(); await shot('10-winch-dialog'); await finishDialog();
  s = await st();
  console.log('A6 winch gate=', s.gate);
  await shot('11-gate-diverted');

  await pressE(); await shot('12-gate-blocked'); await finishDialog();
  s = await st();
  console.log('A7 blocked gate still=', s.gate);

  await tp(-9.4, 10.5);
  console.log('driftwood again prompt =', (await st()).prompt);
  await pressE(); await shot('13-log-clear'); await finishDialog();
  s = await st();
  console.log('A8 logCleared=', s.logCleared);
  await shot('14-log-cleared');

  await tp(-12.55, 4.85);
  await pressE(); await shot('15-restore-dialog'); await finishDialog();
  s = await st();
  console.log('A9 restored=', s.restored, 'gate=', s.gate);
  await page.waitForTimeout(1800);
  await shot('16-wheel-turning');
  await page.waitForFunction(() => window.__test.state().ended, null, { timeout: 45000 });
  s = await st();
  console.log('A10 victory=', s.victory, 'ended=', s.ended, 'clues=', JSON.stringify(s.clues));
  await shot('17-victory');

  await page.click('#btn-restart-v');
  await page.waitForTimeout(700);
  s = await st();
  console.log('RESTART gate=', s.gate, 'clues=', JSON.stringify(s.clues), 'victory=', s.victory, 'pos=', s.pos.map(v => v.toFixed(1)).join(','));
  await shot('18-restarted');

  // === Route B: villager → upstream → platform view → winch → log → winch (skip hut) ===
  await tp(-7.2, 43.5); await pressE(); await finishDialog();
  await tp(-17.4, -15.1); await pressE(); await finishDialog();
  await tp(-9.9, 8.4); await pressE(); await finishDialog();
  await tp(-12.55, 4.85); await pressE(); await finishDialog();
  await tp(-9.4, 10.5); await pressE(); await finishDialog();
  await tp(-12.55, 4.85); await pressE(); await finishDialog();
  await page.waitForFunction(() => window.__test.state().ended, null, { timeout: 45000 });
  s = await st();
  console.log('ROUTE B: restored=', s.restored, 'ended=', s.ended, 'clues=', JSON.stringify(s.clues), 'victory=', s.victory);
  await shot('19-route-b-victory');

  console.log('console errors:', errors.length ? errors.slice(0, 10) : 'none');
  console.log('ALL DONE');
} catch (err) {
  console.error('TEST FAILED:', err);
  try { await shot('99-fail'); } catch { }
  console.log('console errors:', errors.slice(0, 20));
  process.exitCode = 1;
} finally {
  await browser.close();
}
