import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { createService } from '../server.js';
import { CAMP } from '../public/world.js';

const require = createRequire(import.meta.url);
const { chromium } = require(path.join(os.homedir(), '.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright'));
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'seasons-gamepad-home-'));
const service = createService({ dataFile: path.join(tmp, 'profiles.json') });
let browser;
const errors = [];
const address = await service.listen(0);
try {
  browser = await chromium.launch({ headless: true, executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe' });
  const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
  page.on('pageerror', error => errors.push(error.message));
  await page.addInitScript(() => {
    window.__qaPad = { connected: true, id: 'QA Standard Gamepad', mapping: 'standard', axes: [0, 0, 0, 0], buttons: Array.from({ length: 16 }, () => ({ pressed: false, value: 0 })) };
    Object.defineProperty(navigator, 'getGamepads', { configurable: true, value: () => [window.__qaPad] });
  });
  await page.goto(`http://127.0.0.1:${address.port}`);
  await page.waitForFunction(() => !document.querySelector('#create-btn').disabled && document.querySelector('#gamepad-status')?.textContent.includes('QA Standard Gamepad'));

  const viewportChecks = [];
  for (const [width, height] of [[1920, 1080], [1366, 768]]) {
    await page.setViewportSize({ width, height });
    await page.evaluate(() => scrollTo(0, 0));
    const layout = await page.evaluate(() => {
      const rect = selector => { const box = document.querySelector(selector).getBoundingClientRect(); return { top: box.top + scrollY, bottom: box.bottom + scrollY, visible: box.top >= 0 && box.bottom <= innerHeight }; };
      const overview = rect('.world-overview');
      const portraits = [...document.querySelectorAll('.hero-art .portrait-wrap')].map(el => el.getBoundingClientRect().height);
      return { width: innerWidth, height: innerHeight, documentWidth: document.documentElement.scrollWidth, documentHeight: document.documentElement.scrollHeight, store: rect('#upgrade-btn'), create: rect('#create-btn'), practice: rect('#practice-btn'), settings: rect('#home-settings-menu summary'), overview, portraits };
    });
    assert.ok(layout.documentWidth <= layout.width + 1, `home page overflows horizontally at ${width}x${height}`);
    assert.ok(layout.store.bottom <= layout.documentHeight && layout.create.bottom <= layout.documentHeight && layout.practice.bottom <= layout.documentHeight && layout.settings.bottom <= layout.documentHeight, `home controls are clipped from the document at ${width}x${height}: ${JSON.stringify(layout)}`);
    if (width === 1366) assert.ok(layout.store.visible && layout.create.visible && layout.practice.visible && layout.settings.visible, `normal 1366x768 menu actions must be visible without scrolling: ${JSON.stringify(layout)}`);
    if (width === 1366) {
      assert.ok(layout.overview.bottom - layout.overview.top <= 280, `compact map overview must stay within 280px: ${JSON.stringify(layout.overview)}`);
      assert.ok(layout.portraits.every(height => height >= 150 && height <= 190), `compact portraits must remain 150-190px tall: ${JSON.stringify(layout.portraits)}`);
    }
    await page.screenshot({ path: `artifacts/gamepad-home-${width}x${height}.png` });
    await page.locator('#home-settings-menu summary').click();
    const menuRect = await page.locator('.home-settings-links').boundingBox();
    assert.ok(menuRect && menuRect.x >= 0 && menuRect.x + menuRect.width <= width + 1 && menuRect.y >= 0 && menuRect.y + menuRect.height <= height + 1, `settings popover is outside the viewport at ${width}x${height}: ${JSON.stringify(menuRect)}`);
    await page.locator('#home-settings-menu summary').click();
    viewportChecks.push({ ...layout, verticalScrollNeededAtTop: layout.practice.bottom > height, settingsPopoverWithinViewport: true });
  }
  await page.setViewportSize({ width: 1366, height: 768 });
  await page.evaluate(() => scrollTo(0, 0));

  const mapOverview = await page.evaluate(() => ({
    buttons: document.querySelectorAll('.world-overview button').length,
    seasonChoices: document.querySelectorAll('.world-overview [data-season]').length,
    description: document.querySelector('#season-description').textContent,
    storeText: document.querySelector('#upgrade-btn').innerText,
    linksInSettings: document.querySelectorAll('#home-settings-menu .home-settings-links button').length,
  }));
  assert.equal(mapOverview.buttons, 0);
  assert.equal(mapOverview.seasonChoices, 0);
  assert.match(mapOverview.description, /中央营地/);
  assert.match(mapOverview.storeText, /0\/6/);
  assert.equal(mapOverview.linksInSettings, 4);

  const press = async index => page.evaluate(i => { window.__qaPad.buttons[i].pressed = true; }, index);
  const release = async index => page.evaluate(i => { window.__qaPad.buttons[i].pressed = false; }, index);
  const pulse = async (index, delay = 160) => { await press(index); await page.waitForTimeout(delay); await release(index); await page.waitForTimeout(120); };

  await pulse(13); // D-pad down: shade -> bloom
  await page.waitForFunction(() => document.activeElement?.dataset.character === 'bloom');
  await pulse(0); // A selects the role only
  await page.waitForFunction(() => document.activeElement?.id === 'create-btn');
  assert.equal(service.rooms.size, 0, 'choosing a character must not create a room');
  for (let i = 0; i < 3; i++) await pulse(13); // create -> practice -> permanent shop -> settings submenu
  await page.waitForFunction(() => document.activeElement?.tagName === 'SUMMARY' && document.activeElement?.closest('#home-settings-menu'));
  await pulse(0);
  await page.waitForFunction(() => document.activeElement?.id === 'controls-btn');
  await pulse(13);
  await page.waitForFunction(() => document.activeElement?.id === 'bestiary-btn');
  await pulse(0);
  await page.locator('#bestiary-modal').waitFor({ state: 'visible' });
  await pulse(1);
  await page.locator('#bestiary-modal').waitFor({ state: 'hidden' });
  await pulse(1); // B returns to role selection
  await page.waitForFunction(() => document.activeElement?.dataset.character === 'bloom');
  assert.equal(service.rooms.size, 0, 'B returns without starting practice or multiplayer');
  await pulse(0); await page.waitForFunction(() => document.activeElement?.id === 'create-btn');
  await pulse(0); // A again creates the requested multiplayer room
  await page.locator('#lobby-modal').waitFor({ state: 'visible' });
  let room = [...service.rooms.values()][0];
  assert.equal(room.players[0].character, 'bloom');
  assert.equal(room.status, 'lobby');

  await page.locator('#leave-lobby').click();
  await page.locator('#lobby-modal').waitFor({ state: 'hidden' });
  // Keep the separate practice choice reachable after the role-confirm step.
  await page.evaluate(() => { window.__qaPad.buttons[0].pressed = false; });
  await pulse(0); // role confirm
  await page.waitForFunction(() => document.activeElement?.id === 'create-btn');
  await pulse(13); // practice
  await page.waitForFunction(() => document.activeElement?.id === 'practice-btn');
  const practiceRect = await page.locator('#practice-btn').boundingBox();
  assert.ok(practiceRect && practiceRect.y >= 0 && practiceRect.y + practiceRect.height <= 768, 'gamepad focus scrolls the separately selectable practice action into view');
  await pulse(0);
  await page.locator('#game-screen').waitFor({ state: 'visible' });
  room = [...service.rooms.values()].find(candidate => candidate.status === 'playing');
  assert.ok(room);
  const player = room.game.players[0];
  room.game.spawnBudget = -10000;

  // View opens camp trading anywhere in the server-confirmed camp radius.
  player.x = CAMP.x; player.y = CAMP.y;
  player.input = { x: 0, y: 0, dash: false };
  await page.waitForFunction(() => !document.querySelector('#camp-btn').disabled);
  await page.waitForTimeout(300);
  await pulse(8);
  await page.locator('#shop-modal').waitFor({ state: 'visible' });
  await page.waitForFunction(() => document.activeElement?.closest('#shop-modal'));
  assert.equal(await page.evaluate(() => document.activeElement.dataset.forgeSeason), 'spring', 'trade modal focuses its first actionable filter');
  await pulse(12); // D-pad can reach the close action without leaving the modal.
  assert.ok(await page.evaluate(() => document.activeElement.closest('#shop-modal')), 'D-pad focus remains inside the active trade modal');
  await pulse(13); // Return from the close control to the first shop action.
  await page.waitForFunction(() => document.activeElement?.dataset.forgeSeason === 'spring');
  await pulse(13);
  await page.waitForFunction(() => document.activeElement?.dataset.forgeSeason === 'summer');
  await pulse(0); // Confirm a filter and verify a shop redraw preserves focus.
  await page.waitForFunction(() => document.activeElement?.dataset.forgeSeason === 'summer');
  assert.equal(await page.locator('#shop-modal .gamepad-focused').count(), 1, 'gamepad selection has a visible selected state');
  await pulse(1);
  await page.locator('#shop-modal').waitFor({ state: 'hidden' });
  for (let i = 0; i < 20 && room.shoppingBy.size; i++) await page.waitForTimeout(50);
  player.x = CAMP.x + 400; player.y = CAMP.y;
  player.input = { x: 0, y: 0, dash: false };
  await page.waitForFunction(() => document.querySelector('#camp-btn').textContent.includes('返回中央营地交易'));
  await pulse(8);
  await page.waitForFunction(() => document.querySelector('#toast-container').textContent.includes('回到中央营地圈内'));
  assert.equal(await page.locator('#shop-modal').isVisible(), false, 'Select outside the camp is not an NPC shop interaction');
  assert.equal(room.shoppingBy.size, 0);

  // Inject a valid authoritative choice payload to isolate the browser's input path.
  player.x = CAMP.x + CAMP.radius + 100; player.y = CAMP.y;
  player.choices = [
    { id: 'perk:power', name: '星火之心', description: '所有技能伤害提高 4%。', icon: '✧', kind: 'perk' },
    { id: 'perk:vitality', name: '生生不息', description: '最大生命增加 20，立即恢复 35 点生命。', icon: '♥', kind: 'perk' },
    { id: 'perk:haste', name: '轻风祝福', description: '技能冷却缩短，移动速度增加 8。', icon: '↟', kind: 'perk' },
  ];
  player.choicesReadyAt = Date.now() + 2000;
  await page.locator('#choice-modal').waitFor({ state: 'visible' });
  await page.waitForFunction(() => document.querySelector('#choice-cards [data-choice]')?.disabled === false, { timeout: 5000 });
  await page.evaluate(() => { window.__qaPad.buttons[13].pressed = true; });
  await page.waitForFunction(() => document.activeElement?.matches('#choice-cards [data-choice]'));
  const chosen = await page.evaluate(() => document.activeElement.dataset.choice);
  await page.evaluate(() => { window.__qaPad.buttons[13].pressed = false; });
  await pulse(0);
  await page.locator('#choice-modal').waitFor({ state: 'hidden' });
  assert.ok(chosen);
  await page.waitForTimeout(250);
  await pulse(9); // Start opens the isolated pause menu.
  await page.locator('#game-menu-modal').waitFor({ state: 'visible' });
  await page.waitForFunction(() => document.activeElement?.closest('#game-menu-modal'));
  assert.equal(await page.evaluate(() => document.activeElement.id), 'rest-controls-btn');
  await pulse(13);
  await page.waitForFunction(() => document.activeElement?.id === 'rest-bestiary-btn');
  const scrollTop = await page.locator('#game-menu-modal .modal-card').evaluate(node => node.scrollTop);
  await page.evaluate(() => { window.__qaPad.axes[1] = .9; });
  await page.waitForFunction(previous => document.querySelector('#game-menu-modal .modal-card').scrollTop > previous, scrollTop);
  await page.evaluate(() => { window.__qaPad.axes[1] = 0; });
  await pulse(12); // D-pad returns to settings; A opens another modal without leaking focus.
  await page.waitForFunction(() => document.activeElement?.id === 'rest-controls-btn');
  await pulse(0);
  await page.locator('#controls-modal').waitFor({ state: 'visible' });
  await page.waitForTimeout(120);
  const controlsFocus = await page.evaluate(() => ({ active: document.activeElement.outerHTML, inside: !!document.activeElement.closest('#controls-modal'), owner: window.__qaPad.mapping, visible: !document.querySelector('#controls-modal').classList.contains('hidden') }));
  assert.ok(controlsFocus.inside, `top-dialog focus isolation failed: ${JSON.stringify(controlsFocus)}`);
  assert.equal(await page.evaluate(() => document.activeElement?.closest('#game-menu-modal')), null, 'focus is isolated to the top dialog');
  await page.evaluate(() => { window.__qaPad.mapping = ''; });
  await pulse(8);
  await page.waitForFunction(() => document.querySelector('#gamepad-status')?.textContent.includes('mapping=空') && document.querySelector('#gamepad-hint')?.textContent.includes('按钮8（mapping=空）'));
  await pulse(1); await page.locator('#controls-modal').waitFor({ state: 'hidden' });
  await pulse(9); await page.locator('#game-menu-modal').waitFor({ state: 'hidden' });
  assert.deepEqual(errors, []);
  console.log(JSON.stringify({ viewportChecks, mapOverview, homeFlow: 'D-pad character focus; A select only; B returns; second A creates co-op; practice, permanent shop, and settings submenu are separately reachable', campSelect: 'View opens at camp center and outside-camp press gives a clear message', modalInput: 'scoped focus, preserved shop redraw focus, pause scrolling, D-pad/A menu actions, Start/B close and nonstandard button diagnostics', skillChoice: { selected: chosen, gate: '2 seconds', confirm: 'A' }, simulatedGamepad: 'QA Standard Gamepad with a raw-mapping phase', physicalController: 'not tested', errors }, null, 2));
} finally {
  await browser?.close();
  await service.close();
  fs.rmSync(tmp, { recursive: true, force: true });
}
