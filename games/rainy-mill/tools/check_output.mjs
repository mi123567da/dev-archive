import { chromium } from 'playwright';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const fileUrl = pathToFileURL(path.resolve(here, '..', 'output', 'index.html')).href;

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
const errors = [];
page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
page.on('pageerror', e => errors.push(e.message));

const st = () => page.evaluate(() => window.__test.state());
const tp = async (x, z) => { await page.evaluate(([x, z]) => window.__test.teleport(x, z), [x, z]); await page.waitForTimeout(300); };
const finish = async () => {
  for (let i = 0; i < 20; i++) {
    if (!(await st()).dialog) return true;
    await page.keyboard.press('KeyE');
    await page.waitForTimeout(120);
  }
  return false;
};

try {
  await page.goto(fileUrl, { waitUntil: 'load' });
  await page.waitForFunction(() => window.__test && window.__test.ready, null, { timeout: 30000 });
  console.log('title ok, file://');
  await page.click('#btn-start');
  await page.waitForTimeout(800);

  await tp(-7.2, 43.5);
  await page.keyboard.press('KeyE');
  await page.waitForTimeout(400);
  await finish();
  let s = await st();
  console.log('A villager talked=', s.talkedVillager, 'dialogClosed=', !s.dialog);

  await tp(-17.4, -15.1);
  await page.keyboard.press('KeyE');
  await page.waitForTimeout(400);
  await finish();
  s = await st();
  console.log('B upstream clue=', s.clues.driftwood);

  await tp(-12.55, 4.85);
  await page.keyboard.press('KeyE');
  await page.waitForTimeout(400);
  await finish();
  s = await st();
  console.log('C gate=', s.gate);

  console.log('console errors:', errors.length ? errors : 'none');
  console.log('OUTPUT CHECK DONE');
} finally {
  await browser.close();
}
