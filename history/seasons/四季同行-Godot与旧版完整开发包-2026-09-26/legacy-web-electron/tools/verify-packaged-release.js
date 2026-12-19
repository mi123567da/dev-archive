import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';

const version = JSON.parse(fs.readFileSync(new URL('../package.json', import.meta.url), 'utf8')).version;

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const browser = await chromium.connectOverCDP('http://127.0.0.1:9333');
const errors = [];
const failedRequests = [];
const context = browser.contexts()[0];
const page = context.pages()[0];
assert.ok(page, 'packaged Electron window is available over CDP');
page.on('pageerror', error => errors.push(error.message));
page.on('requestfailed', request => {
  if (request.method() !== 'HEAD' && request.failure()?.errorText !== 'net::ERR_ABORTED') failedRequests.push(`${request.url()} ${request.failure()?.errorText || ''}`);
});

const appState = await page.evaluate(() => window.seasonsDesktop.action('state'));
assert.equal(appState.version, version);
assert.equal(appState.ready, true);

await page.locator('#play').click();
await page.waitForFunction(() => location.protocol === 'http:');
const home = await page.evaluate(() => ({
  mapButtons: document.querySelectorAll('.world-overview button').length,
  seasonChoices: document.querySelectorAll('.world-overview [data-season]').length,
  storeCount: document.querySelector('#permanent-store-count')?.textContent,
}));
assert.equal(home.mapButtons, 0);
assert.equal(home.seasonChoices, 0);
assert.match(home.storeCount, /0\/6/);
await page.screenshot({ path: `artifacts/package-${version}-home.png`, fullPage: true });
await page.locator('#home-settings-menu summary').click();
assert.equal(await page.locator('#home-settings-menu .home-settings-links button').count(), 4);
await page.locator('#controls-btn').click();
await page.locator('#controls-modal').waitFor({ state: 'visible' });
await page.locator('[data-close="controls-modal"]').first().click();
await page.locator('#controls-modal').waitFor({ state: 'hidden' });
await page.locator('#upgrade-btn').click();
await page.locator('#shop-modal').waitFor({ state: 'visible' });
await page.locator('[data-close="shop-modal"]').first().click();
await page.locator('#shop-modal').waitFor({ state: 'hidden' });

// A real packaged co-op room confirms the main CTA remains separate from role selection.
await page.locator('.character-options [data-character=shade]').click();
await page.locator('#create-btn').click();
await page.locator('#lobby-modal').waitFor({ state: 'visible' });
assert.match(await page.locator('#lobby-code').innerText(), /^[A-Z0-9-]{4,}$/);
await page.locator('#leave-lobby').click();
await page.locator('#lobby-modal').waitFor({ state: 'hidden' });

const health = await page.evaluate(async () => fetch('/api/health').then(response => response.json()));
assert.equal(health.version, version);
assert.equal(health.game, 'seasons-together');

const audioAssets = await page.evaluate(async () => {
  const context = new AudioContext();
  const files = ['creature_hurt_02.ogg', 'creature_die_01.ogg'];
  const results = await Promise.all(files.map(async name => {
    const response = await fetch(`/assets/audio/sfx-candidates-v1/${name}`);
    const buffer = await response.arrayBuffer();
    const decoded = await context.decodeAudioData(buffer.slice(0));
    return { name, status: response.status, bytes: buffer.byteLength, duration: decoded.duration, channels: decoded.numberOfChannels };
  }));
  await context.close();
  return results;
});
assert.ok(audioAssets.every(asset => asset.status === 200 && asset.bytes > 1000 && asset.duration > 0), JSON.stringify(audioAssets));

const animationAssets = await page.evaluate(async () => {
  const manifest = await fetch('/assets/animations/manifest.json').then(response => response.json());
  const used = Object.entries(manifest.animations).filter(([name]) => name.startsWith('shadow_') || name.startsWith('blade_'));
  const results = await Promise.all(used.flatMap(([, animation]) => animation.frames.map(async frame => {
    const response = await fetch(`/assets/animations/${frame.src}`, { method: 'HEAD' });
    return { src: frame.src, status: response.status };
  })));
  return { names: used.map(([name]) => name), results, unrelated: Object.keys(manifest.animations).filter(name => name.startsWith('bloom_') || name.startsWith('gale_')) };
});
assert.ok(animationAssets.names.some(name => name.startsWith('shadow_')));
assert.ok(animationAssets.names.some(name => name.startsWith('blade_')));
assert.deepEqual(animationAssets.unrelated, []);
assert.ok(animationAssets.results.length > 0 && animationAssets.results.every(result => result.status === 200), JSON.stringify(animationAssets.results));

await page.waitForFunction(() => !document.querySelector('#practice-btn').disabled);

// Simulate a standard controller: A first selects the role, then the practice
// action requires a separate focus movement and A press (no accidental start).
await page.evaluate(() => {
  window.__qaPad = { connected: true, id: 'QA Simulated Standard Gamepad', mapping: 'standard', axes: [0, 0, 0, 0], buttons: Array.from({ length: 16 }, () => ({ pressed: false, value: 0 })) };
  Object.defineProperty(navigator, 'getGamepads', { configurable: true, value: () => [window.__qaPad] });
  window.dispatchEvent(new Event('gamepadconnected'));
});
await page.waitForFunction(() => document.querySelector('#gamepad-status')?.textContent.includes('QA Simulated Standard Gamepad'));
const pressButton = async index => page.evaluate(i => { window.__qaPad.buttons[i].pressed = true; }, index);
const releaseButton = async index => page.evaluate(i => { window.__qaPad.buttons[i].pressed = false; }, index);
const pulse = async (index, wait = 180) => { await pressButton(index); await page.waitForTimeout(wait); await releaseButton(index); await page.waitForTimeout(100); };
await pulse(0);
await page.waitForFunction(() => document.activeElement?.id === 'create-btn');
await page.locator('#lobby-modal').waitFor({ state: 'hidden' });
await pulse(0);
await page.locator('#lobby-modal').waitFor({ state: 'visible' });
await page.locator('#leave-lobby').click();
await page.locator('#lobby-modal').waitFor({ state: 'hidden' });
await pulse(0);
await page.waitForFunction(() => document.activeElement?.id === 'create-btn');
await pulse(13);
await page.waitForFunction(() => document.activeElement?.id === 'practice-btn');
await pulse(0);
await page.locator('#game-screen').waitFor({ state: 'visible' });
await page.waitForFunction(() => document.querySelector('#run-clock')?.textContent.includes('/ 12:00'));
await page.waitForFunction(() => ['X', 'Y', 'B'].every(key => document.querySelector('#gamepad-hint')?.textContent.includes(key)));
const initial = await page.locator('#run-clock').innerText();
assert.match(initial, /00:\d\d\s*\/\s*12:00/);
const staticAbilityHints = await page.locator('#gamepad-hint').innerText();
assert.ok(['X', 'Y', 'B'].every(key => staticAbilityHints.includes(key)), staticAbilityHints);
await page.screenshot({ path: `artifacts/package-${version}-gameplay.png` });

// Approach the merchant, then forge; Select must reach existing server-side checks.
await page.evaluate(() => { window.__qaPad.axes[0] = -.5; window.__qaPad.axes[1] = .5; });
await page.waitForTimeout(500);
await page.evaluate(() => { window.__qaPad.axes[0] = 0; window.__qaPad.axes[1] = 0; });
await pulse(8);
await page.locator('#shop-modal').waitFor({ state: 'visible' });
await pulse(1);
await page.locator('#shop-modal').waitFor({ state: 'hidden' });
await page.evaluate(() => { window.__qaPad.axes[0] = .8; });
await page.waitForTimeout(850);
await page.evaluate(() => { window.__qaPad.axes[0] = 0; });
await pulse(8);
const forgeSelectOpened = await page.locator('#shop-modal').isVisible();
if (forgeSelectOpened) { await pulse(1); await page.locator('#shop-modal').waitFor({ state: 'hidden' }); }
assert.ok(forgeSelectOpened, 'Select should also open the forge when the player is near it');

// Leave the sanctuary, move into combat, then exercise A attacks and RB dodge.
await page.evaluate(() => { window.__qaPad.axes[0] = 1; });
await page.waitForTimeout(7000);
await page.evaluate(() => { window.__qaPad.axes[0] = 0; });
await pulse(7);
const beforeCombatInput = await page.locator('#player-hud').innerText();
await pulse(0);
await pulse(5);
await page.waitForTimeout(300);
const afterCombatInput = await page.locator('#player-hud').innerText();
assert.ok(afterCombatInput.length > 0 && beforeCombatInput.length > 0);
const dashCooldown = await page.locator('#ability-bar [data-dash] small').innerText();
assert.match(dashCooldown, /\d+\.\d 秒/, `RB dodge did not enter the server cooldown: ${dashCooldown}`);

// Retry the attack edge while the real server simulates; level-up choices must open naturally.
let choiceOpened = false;
for (let i = 0; i < 100 && !choiceOpened; i++) {
  await pulse(7, 90);
  await pulse(0, 90);
  choiceOpened = await page.locator('#choice-modal').isVisible();
}
assert.ok(choiceOpened, 'a real in-game level-up choice opened while attacking with the simulated pad');
const cards = page.locator('#choice-cards [data-choice]');
await page.waitForFunction(() => [...document.querySelectorAll('#choice-cards [data-choice]')].length === 3);
assert.equal(await cards.count(), 3);
assert.equal(await cards.nth(0).isDisabled(), true, 'choice cards are locked during the two-second gate');
await page.waitForFunction(() => !document.querySelector('#choice-cards [data-choice]')?.disabled, { timeout: 5000 });
await page.evaluate(() => { window.__qaPad.buttons[13].pressed = true; });
await page.waitForTimeout(150);
await page.evaluate(() => { window.__qaPad.buttons[13].pressed = false; });
await page.waitForFunction(() => document.activeElement?.matches('#choice-cards [data-choice]'));
const selectedBeforeConfirm = await page.evaluate(() => document.activeElement.dataset.choice);
await pulse(0);
await page.waitForFunction(() => document.querySelector('#choice-modal')?.classList.contains('hidden'), { timeout: 5000 });
await page.waitForTimeout(300);
assert.ok(selectedBeforeConfirm, 'D-pad navigation focused an actual level-up card');
assert.deepEqual(errors, []);
assert.deepEqual(failedRequests, []);
await page.screenshot({ path: `artifacts/package-${version}-combat.png` });

console.log(JSON.stringify({ version, home, health, lobby: 'co-op room created after separate role confirmation', practice: 'gamepad A select then D-pad down and A', settings: 'controls submenu opened', permanentStore: 'opened', audioAssets, initialClock: initial.trim(), animationNames: animationAssets.names, verifiedFrames: animationAssets.results.length, simulatedGamepad: 'QA Simulated Standard Gamepad', staticAbilityHints, merchantSelect: 'opened and closed', forgeSelectOpened, dashCooldown, gameplay: 'A attack, RB dodge, target lock, D-pad card navigation, two-second gate, A confirmation', chosenCard: selectedBeforeConfirm, errors, failedRequests }, null, 2));
await browser.close();
