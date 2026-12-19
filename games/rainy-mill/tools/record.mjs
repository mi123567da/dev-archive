import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const BASE = 'http://127.0.0.1:8137/';
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const VIDEO_DIR = path.join(ROOT, 'tools', 'video');
fs.mkdirSync(VIDEO_DIR, { recursive: true });

const browser = await chromium.launch();
const ctx = await browser.newContext({
  viewport: { width: 1280, height: 720 },
  recordVideo: { dir: VIDEO_DIR, size: { width: 1280, height: 720 } },
});
const page = await ctx.newPage();
const errors = [];
page.on('console', m => { if (m.type() === 'error') errors.push(`[error] ${m.text()}`); });
page.on('pageerror', e => errors.push(`[pageerror] ${e.message}`));

const st = () => page.evaluate(() => window.__test.state());
const wait = ms => page.waitForTimeout(ms);

let curCam = { yaw: 0, pitch: 0.34, dist: 5.8 };

async function camTo(yaw, pitch, dist, ms = 1100) {
  const s0 = (await st()).cam;
  curCam = s0;
  const steps = Math.max(1, Math.round(ms / 50));
  for (let i = 1; i <= steps; i++) {
    const t = i / steps;
    const e = t * t * (3 - 2 * t);
    const y = curCam.yaw + (yaw - curCam.yaw) * e;
    const p = curCam.pitch + (pitch - curCam.pitch) * e;
    const d = curCam.dist + (dist - curCam.dist) * e;
    await page.evaluate(([a, b, c]) => window.__test.setCam(a, b, c), [y, p, d]);
    await wait(50);
  }
  curCam = { yaw, pitch, dist };
}

async function walk(x, z, run = false, tol = 1.05) {
  await page.evaluate(() => window.__test.autoCam(true));
  await page.evaluate(([x, z]) => window.__test.walkTo(x, z), [x, z]);
  if (run) await page.evaluate(() => window.__test.hold('ShiftLeft'));
  try {
    await page.waitForFunction(
      ([x, z, tol]) => {
        const s = window.__test.state();
        return Math.hypot(s.pos[0] - x, s.pos[1] - z) <= tol;
      },
      [x, z, tol],
      { timeout: 30000 }
    );
  } catch {
    console.log(`walk fallback teleport -> ${x},${z}`);
    await page.evaluate(([x, z]) => window.__test.teleport(x, z), [x, z]);
  }
  await page.evaluate(() => { window.__test.stopWalk(); window.__test.release('ShiftLeft'); window.__test.autoCam(false); });
  await wait(180);
}

async function talk(maxPresses = 30) {
  await page.keyboard.press('KeyE');
  await wait(500);
  for (let i = 0; i < maxPresses; i++) {
    const s = await st();
    if (!s.dialog) return;
    await wait(1450);
    await page.keyboard.press('KeyE');
  }
}

try {
  await page.goto(BASE, { waitUntil: 'load' });
  await page.waitForFunction(() => window.__test && window.__test.ready, null, { timeout: 30000 });
  await wait(2200);
  await page.click('#btn-start');
  await wait(1400);

  // --- 阿岚：村口 ---
  await walk(-6.4, 43.6);
  await camTo(0.1, 0.3, 5.4, 900);
  await talk();
  await wait(600);

  // --- 过桥，沿巷子去磨坊屋 ---
  await walk(-6.97, 42.55, true);
  await walk(-1.63, 35.05, true);
  await walk(0.4, 31.8, true);
  await walk(3.2, 24.2, true);
  await walk(3.9, 21.4);
  await walk(1.6, 17.2);
  await walk(-1.4, 13.8);
  await walk(-2.9, 10.6);
  await walk(-3.2, 9.4);
  await walk(-5.5, 9.4);
  await camTo(1.5, 0.26, 3.8, 1000);
  await talk();
  await wait(500);

  // --- 出屋，沿上游小径去断桥河滩 ---
  await walk(-2.4, 9.2);
  await walk(-2.2, 7.4);
  await walk(-6.0, 1.0, true);
  await walk(-9.6, -5.4, true);
  await walk(-13.0, -10.4, true);
  await walk(-16.4, -13.8);
  await walk(-18.5, -15.2);
  await camTo(0.7, 0.32, 6.4, 1200);
  await talk();
  await wait(500);

  // --- 折返，回到水闸平台看水车 ---
  await walk(-16.4, -13.8, true);
  await walk(-13.0, -10.4, true);
  await walk(-9.6, -5.4, true);
  await walk(-6.0, 1.0, true);
  await walk(-8.9, 6.2);
  await walk(-9.0, 12.0);
  await walk(-10.0, 9.0);
  await camTo(0.62, 0.36, 6.6, 1200);
  await talk();
  await wait(400);

  // --- 试拽断木（受阻）---
  await walk(-9.45, 10.4);
  await camTo(0.28, 0.34, 5.2, 900);
  await talk();
  await wait(400);

  // --- 扳绞盘，闸门落下截流 ---
  await walk(-12.55, 4.85);
  await camTo(0.72, 0.3, 5.6, 1100);
  await talk();
  await wait(1800);
  // 再试开闸，确认仍受阻
  await page.keyboard.press('KeyE');
  await wait(500);
  await talk(6);
  await wait(600);

  // --- 清障 ---
  await walk(-9.45, 10.4);
  await camTo(0.3, 0.33, 5.0, 900);
  await talk();
  await wait(2400);

  // --- 恢复引水，水车转动 ---
  await walk(-12.55, 4.85);
  await camTo(0.72, 0.3, 5.6, 900);
  await talk();
  await wait(800);

  // --- 走到平台看水车重新转动、雨势渐收 ---
  await walk(-10.0, 8.9);
  await wait(400);
  await camTo(0.12, 0.3, 7.0, 1500);
  await wait(2600);
  await page.screenshot({ path: path.join(ROOT, 'tools', 'cover_raw.png') });
  console.log('cover captured');

  await page.waitForFunction(() => window.__test.state().ended, null, { timeout: 90000 });
  await wait(4200);
  console.log('ended:', JSON.stringify(await st()));

  const video = page.video();
  await page.close();
  const webmPath = await video.path();
  await ctx.close();
  fs.writeFileSync(path.join(ROOT, 'tools', 'video_path.txt'), webmPath);
  console.log('video:', webmPath);
  console.log('console errors:', errors.length ? errors.slice(0, 10) : 'none');
  console.log('RECORD DONE');
  await browser.close();
} catch (err) {
  console.error('RECORD FAILED:', err);
  try {
    const video = page.video();
    await page.close();
    const p = await video.path();
    console.log('partial video:', p);
    await ctx.close();
  } catch { }
  console.log('console errors:', errors.slice(0, 20));
  await browser.close();
  process.exitCode = 1;
}
