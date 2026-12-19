// Isolated browser QA: real service + temporary saves, no production profile writes.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { createService } from '../server.js';
import {createGame,tick} from '../game.js';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const require = createRequire(import.meta.url);
let playwright;
for (const candidate of [process.env.PLAYWRIGHT_MODULE, 'playwright', 'playwright'].filter(Boolean)) {
  try { playwright = require(candidate); break; } catch {}
}
if (!playwright) throw new Error('Playwright is required. Set PLAYWRIGHT_MODULE to an existing installation.');
const executablePath = [process.env.BROWSER_PATH, 'C:/Program Files/Google/Chrome/Application/chrome.exe', 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe'].find(p => p && fs.existsSync(p));
if (!executablePath) throw new Error('Chrome or Edge is required. Set BROWSER_PATH.');
const initialOnly = process.argv.includes('--initial');
const output = path.join(root, 'artifacts');
fs.mkdirSync(output, { recursive: true });
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'seasons-browser-'));
const service = createService({ dataFile: path.join(temporary, 'profiles.json') });
const report = { mode: initialOnly ? 'initial' : 'continuation', checks: [], errors: [], consoleErrors: [], failedResources: [] };
let browser;
const check = (name, value = true) => { assert.ok(value, name); report.checks.push(name); };
const capture = (page, name) => page.screenshot({ path: path.join(output, `${initialOnly ? 'initial' : 'continued'}-${name}.png`), fullPage: true });
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
async function until(predicate, description) {
  const deadline = Date.now() + 6000;
  while (!predicate()) { if (Date.now() > deadline) throw new Error(`Timed out: ${description}`); await sleep(25); }
}
function completeRun(room, victory) {
  // Fast-forward only the isolated test simulation. The production game has no test endpoint.
  room.pausedBy.clear();
  room.game.players.forEach(player => { player.choices = []; player.dead = !victory; });
  room.game.enemies = []; room.game.projectiles = [];
  room.game.coins = 120; room.game.kills = 35;
  room.game.time = victory ? 720 : 45;
  room.game.miniSpawned = true; room.game.finalSpawned = true; room.game.finalKilled = victory;
}
async function playFromLobby(host, guest) {
  if (guest) {
    await host.locator('#ready-btn').click();
    await guest.locator('#ready-btn').click();
  }
  await host.waitForFunction(() => !document.querySelector('#start-btn').disabled);
  await host.locator('#start-btn').click();
  await host.locator('#game-screen').waitFor({ state: 'visible' });
  if (guest) await guest.locator('#game-screen').waitFor({ state: 'visible' });
}
async function ready(page, base) {
  page.on('pageerror', e => report.errors.push(e.message));
  page.on('console', m => { if (m.type() === 'error') report.consoleErrors.push(m.text()); });
  page.on('response', response => { if (response.status() >= 400) report.failedResources.push({ url: response.url(), status: response.status() }); });
  await page.goto(base);
  await page.waitForFunction(() => !document.querySelector('#create-btn').disabled && document.querySelector('.world-overview'));
  await page.evaluate(() => Promise.all([...document.images].map(image => image.decode().catch(() => {}))));
}
try {
  const address = await service.listen(0, '127.0.0.1');
  const base = `http://127.0.0.1:${address.port}`;
  browser = await playwright.chromium.launch({ executablePath, headless: true });
  const desktop = await browser.newContext({ viewport: { width: 1440, height: 1080 } });
  const a = await desktop.newPage();
  await a.addInitScript(() => {
    const Original=window.AudioContext;window.__musicQA={starts:0,contexts:[],analysers:[]};
    window.AudioContext=class extends Original {
      constructor(...args){super(...args);window.__musicQA.contexts.push(this);}
      createOscillator(){const oscillator=super.createOscillator(),start=oscillator.start.bind(oscillator);oscillator.start=(...args)=>{window.__musicQA.starts++;return start(...args);};return oscillator;}
      createGain(){const gain=super.createGain(),connect=gain.connect.bind(gain),context=this;gain.connect=(target,...args)=>{const result=connect(target,...args);if(target===context.destination){const analyser=context.createAnalyser();connect(analyser);window.__musicQA.analysers.push(analyser);}return result;};return gain;}
    };
  });
  await ready(a, base);
  await capture(a, 'desktop-camp');
  check('Desktop camp has no horizontal overflow', await a.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1));
  const mobile = await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
  const m = await mobile.newPage();
  await ready(m, base);
  await capture(m, 'mobile-camp');
  check('Mobile camp has no horizontal overflow', await m.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1));
  check('Character images load', await a.evaluate(() => [...document.querySelectorAll('.portrait-wrap img')].every(image => image.complete && image.naturalWidth > 0)));
  if (!initialOnly) {
    check('Stage briefing describes the current 12-minute, eight-Boss loop', /1:15 起每 75 秒[\s\S]*10:00[\s\S]*12:00/.test(await a.locator('#stage-brief').innerText()));
    check('The four-season overview is informational, not a fake map selector', await a.locator('.world-overview button,.world-overview [data-season]').count() === 0 && (await a.locator('#season-description').innerText()).includes('中央营地'));
    await a.locator('#skill-guide-btn').click();
    check('Skill guide lists six skills and twelve branches', await a.locator('#skill-guide-grid article').count() === 6 && await a.locator('#skill-guide-grid .skill-branch').count() === 12);
    await capture(a, 'skill-guide');
    await a.locator('#skill-guide-modal .close-button').click();

    await a.locator('#practice-btn').click();
    await a.locator('#game-screen').waitFor({ state: 'visible' });
    const solo = [...service.rooms.values()].find(room => room.status === 'playing');
    check('Solo practice starts with one player', solo?.players.length === 1);
    const startX = solo.game.players[0].x;
    await a.keyboard.down('KeyD'); await sleep(350); await a.keyboard.up('KeyD');
    check('Keyboard movement reaches authoritative simulation', solo.game.players[0].x > startX + 20);
    await a.keyboard.press('Space');
    await until(() => solo.game.players[0].dashCd > 0, 'dash accepted');
    check('Dash reaches authoritative simulation');
    await a.locator('#game-menu-btn').click();
    await until(() => solo.pausedBy.size === 1, 'solo pause acknowledged');
    const frozenSolo = JSON.stringify({ time: solo.game.time, hp: solo.game.players[0].hp, x: solo.game.players[0].x });
    await sleep(450);
    check('Solo rest freezes server time, health and position', frozenSolo === JSON.stringify({ time: solo.game.time, hp: solo.game.players[0].hp, x: solo.game.players[0].x }));
    await capture(a, 'solo-rest');
    await a.locator('#rest-guide-btn').click();
    check('Rest guide marks equipped skill', await a.locator('#skill-guide-grid .equipped').count() === 1);
    await a.keyboard.press('Escape');
    check('Closing guide keeps rest paused', solo.pausedBy.size === 1 && await a.locator('#game-menu-modal').isVisible());
    await a.locator('#resume-run').click();
    await until(() => solo.pausedBy.size === 0, 'solo resumes');
    const resumeTime = solo.game.time;
    await until(() => solo.game.time > resumeTime + .15, 'clock resumes');
    check('Continue resumes solo simulation');
    completeRun(solo, false);
    await a.locator('#result-modal').waitFor({ state: 'visible' });
    check('Defeat offers retry and hides next stage', await a.locator('#result-retry').isVisible() && !await a.locator('#result-next').isVisible());
    await a.locator('#result-retry').click();
    await a.locator('#lobby-modal').waitFor({ state: 'visible' });
    check('Solo retry preserves room and resets readiness', service.rooms.get(solo.code) === solo && solo.stage === 0 && !solo.players[0].ready);
    await playFromLobby(a);
    completeRun(solo, true);
    await a.locator('#result-modal').waitFor({ state: 'visible' });
    await capture(a, 'solo-victory');
    check('Victory unlocks next stage', service.profiles[solo.players[0].id].unlockedStage === 1);
    await a.locator('#result-next').click();
    await a.locator('#lobby-modal').waitFor({ state: 'visible' });
    check('Solo next stage preserves room and advances selection', service.rooms.get(solo.code) === solo && solo.stage === 1 && (await a.locator('#lobby-stage').innerText()).includes('花雨幽庭'));
    await a.locator('#leave-lobby').click();
    await a.locator('#lobby-modal').waitFor({ state: 'hidden' });

    const companion = await browser.newContext({ viewport: { width: 1366, height: 900 } });
    const b = await companion.newPage();
    await ready(b, base);
    await a.locator('[data-stage="0"]').click();
    await a.locator('#create-btn').click();
    await a.locator('#lobby-modal').waitFor({ state: 'visible' });
    const code = (await a.locator('#lobby-code').innerText()).trim();
    await b.locator('[data-character="bloom"]').click();
    await b.locator('#room-code').fill(code); await b.locator('#join-btn').click();
    await b.locator('#lobby-modal').waitFor({ state: 'visible' });
    await playFromLobby(a, b);
    const coop = service.rooms.get(code), partyIds = coop.players.map(player => player.id);
    check('Two browser contexts share a two-player battle', coop.game.players.length === 2 && coop.game.players[1].character === 'bloom');
    await a.locator('#game-menu-btn').click();
    await until(() => coop.pausedBy.size === 1, 'first player pauses');
    await b.locator('#pause-banner').waitFor({ state: 'visible' });
    const coopTime = coop.game.time;
    await sleep(300);
    check('One player pauses both simulations', coop.game.time === coopTime);
    await b.locator('#game-menu-btn').click();
    await until(() => coop.pausedBy.size === 2, 'both players pause');
    await a.locator('#resume-run').click();
    await until(() => coop.pausedBy.size === 1, 'first player releases pause');
    await sleep(300);
    check('Battle waits until every resting player resumes', coop.game.time === coopTime);
    await capture(b, 'coop-rest');
    await b.locator('#resume-run').click();
    await until(() => coop.game.time > coopTime + .15, 'both players resume');
    check('Both players resume synchronously');
    await b.keyboard.press('q');await until(()=>coop.game.zones.some(z=>z.kind==='garden'),'bloom character ability');
    await a.keyboard.press('q');await until(()=>coop.game.zones.some(z=>z.kind==='corridor'),'shadow crossing bloom garden');
    check('Different characters cast distinct abilities and cooperate',coop.game.players.every(p=>p.abilityCd>0));
    await a.waitForFunction(()=>document.querySelector('#team-cue').textContent==='协作技 · 花影回廊');
    await capture(a,'character-cooperation');
    await a.keyboard.press('g');await until(()=>coop.game.effects.some(e=>e.kind==='signal'),'teammate marker');
    check('World signals synchronize to the companion',coop.game.effects.some(e=>e.kind==='signal'&&e.ownerId===partyIds[0]));
    await a.waitForFunction(()=>/\d+ FPS/.test(document.querySelector('#fps-label').textContent));
    check('Live render frame rate is displayed');


    const owner = coop.game.players[0];
    coop.game.pickups.push({ id: 'browser-qa-xp', kind: 'xp', x: owner.x, y: owner.y, value: owner.nextXp, age: 0 });
    await a.locator('#choice-modal').waitFor({ state: 'visible' });
    await b.locator('#choice-modal').waitFor({ state: 'visible' });
    await capture(a, 'skill-choice');
    check('Both players receive real level-up choices', coop.game.players.every(player => player.choices.length === 3));
    await a.locator('#choice-cards button').first().click();
    const choiceTime = coop.game.time;
    await sleep(250);
    check('Level-up selection waits for teammate', coop.game.time === choiceTime);
    await b.locator('#choice-cards button').first().click();
    await until(() => coop.game.time > choiceTime + .1, 'choices complete');
    await capture(a, 'coop-battle');
    await b.reload();
    await b.locator('#game-screen').waitFor({ state: 'visible' });
    await until(() => !coop.disconnectedAt, 'companion reconnects');
    check('Reload reconnects existing identity to active battle', coop.players.map(player => player.id).join() === partyIds.join());
    completeRun(coop, true);
    await Promise.all([a.locator('#result-modal').waitFor({ state: 'visible' }), b.locator('#result-modal').waitFor({ state: 'visible' })]);
    check('Only host sees next-stage control', await a.locator('#result-next').isVisible() && !await b.locator('#result-next').isVisible());
    await a.locator('#result-next').click();
    await Promise.all([a.locator('#lobby-modal').waitFor({ state: 'visible' }), b.locator('#lobby-modal').waitFor({ state: 'visible' })]);
    check('Coop next stage preserves room, party and character choices', service.rooms.get(code) === coop && coop.stage === 1 && coop.players.map(player => player.id).join() === partyIds.join() && coop.players.every(player => !player.ready) && coop.players[1].character === 'bloom');
    await capture(a, 'next-stage-lobby');
    await playFromLobby(a, b);
    completeRun(coop, false);
    await a.locator('#result-modal').waitFor({ state: 'visible' });
    await a.locator('#result-retry').click();
    await b.locator('#lobby-modal').waitFor({ state: 'visible' });
    check('Coop retry keeps both players on the same stage', coop.stage === 1 && coop.players.length === 2 && coop.status === 'lobby');

    await m.locator('#skill-guide-btn').click();
    await capture(m, 'mobile-skill-guide');
    check('Mobile guide fits viewport', await m.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1));
    await m.locator('#skill-guide-modal .close-button').click();
    await m.locator('#practice-btn').click();
    await m.locator('#game-screen').waitFor({ state: 'visible' });
    await m.locator('#game-menu-btn').click();
    await m.locator('#game-menu-modal').waitFor({ state: 'visible' });
    await capture(m, 'mobile-rest');
    check('Mobile rest fits viewport', await m.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1));
    await m.locator('#resume-run').click();
    await m.locator('#game-menu-modal').waitFor({ state: 'hidden' });
    check('Mobile continue button is reachable');
    await m.locator('#game-menu-btn').click();
    await m.locator('#quit-run').click();
    await m.locator('#result-modal').waitFor({ state: 'visible' });
    check('Ending a run presents a settlement');
    // Custom controls and BGM use a real audio context, not a UI-only mock.
    await a.locator('#leave-lobby').click();
    await a.locator('#controls-btn').click();
    await a.waitForFunction(()=>window.__musicQA.contexts.some(c=>c.state==='running')&&window.__musicQA.starts>10);
    check('BGM continuously schedules musical voices after a gesture');
    const audible=await a.evaluate(async()=>{
      for(let attempt=0;attempt<20;attempt++){
        for(const analyser of window.__musicQA.analysers){const samples=new Float32Array(analyser.fftSize);analyser.getFloatTimeDomainData(samples);if(samples.some(v=>Math.abs(v)>.00001))return true;}
        await new Promise(resolve=>setTimeout(resolve,50));
      }return false;
    });
    check('BGM produces non-silent audio samples',audible);
    await a.locator('#music-toggle').click();await sleep(450);
    const stopped=await a.evaluate(()=>window.__musicQA.starts);await sleep(700);
    check('Music off stops scheduling notes',stopped===await a.evaluate(()=>window.__musicQA.starts));
    await a.locator('#music-volume').focus();await a.keyboard.press('Home');for(let i=0;i<4;i++)await a.keyboard.press('ArrowRight');
    check('Music volume is persisted',await a.evaluate(()=>localStorage.getItem('seasons-music-volume')==='20'));
    await a.locator('#music-toggle').click();
    await a.locator('[data-bind="up"]').click();await a.keyboard.press('i');
    await a.locator('[data-bind="right"]').click();await a.keyboard.press('l');
    await a.locator('[data-bind="dash"]').click();await a.keyboard.press('j');
    await a.locator('[data-bind="pause"]').click();await a.keyboard.press('p');
    await a.locator('[data-bind="ability"]').click();await a.keyboard.press('u');await a.locator('[data-bind="signal"]').click();await a.keyboard.press('h');
    check('Six custom bindings persist',await a.evaluate(()=>{const keys=JSON.parse(localStorage.getItem('seasons-bindings'));return keys.up==='KeyI'&&keys.right==='KeyL'&&keys.dash==='KeyJ'&&keys.pause==='KeyP'&&keys.ability==='KeyU'&&keys.signal==='KeyH';}));
    await a.locator('[data-bind="down"]').click();await a.keyboard.press('i');
    check('Conflicting bindings are rejected',await a.evaluate(()=>JSON.parse(localStorage.getItem('seasons-bindings')).down==='KeyS'));
    await a.locator('#binding-cancel').click();
    await capture(a,'controls-settings');
    await a.reload();await a.waitForFunction(()=>!document.querySelector('#practice-btn').disabled);
    await a.locator('#controls-btn').click();
    check('Custom controls survive reload',(await a.locator('[data-bind="dash"]').textContent())==='J');
    check('Music preference survives reload',(await a.locator('#music-volume').inputValue())==='20');
    await a.locator('#controls-modal .close-button').click();await a.locator('#practice-btn').click();
    await a.locator('#game-screen').waitFor({state:'visible'});
    const customized=[...service.rooms.values()].find(r=>r.status==='playing');
    const traveler=customized.game.players[0],customStartX=traveler.x;
    await a.keyboard.down('l');await sleep(180);await a.keyboard.up('l');
    check('Custom movement reaches the server',traveler.x>customStartX+10);
    await a.keyboard.press('j');await until(()=>traveler.dashCd>0,'custom dash');check('Custom dash reaches the server');
    await a.keyboard.press('u');await until(()=>traveler.abilityCd>0,'custom ability');check('Custom character ability reaches the server');
    await a.keyboard.press('p');await a.locator('#game-menu-modal').waitFor({state:'visible'});
    await until(()=>customized.pausedBy.size===1,'custom pause');check('Custom pause reaches the server');
    await a.locator('#rest-controls-btn').click();
    await a.locator('[data-bind="up"]').click();await a.keyboard.press('k');
    check('Changing a key in battle leaves the room paused',customized.pausedBy.size===1);
    await a.locator('#binding-reset').click();
    check('Reset restores default controls',await a.evaluate(()=>JSON.parse(localStorage.getItem('seasons-bindings')).dash==='Space'));
    await a.locator('#controls-modal .close-button').click();await a.keyboard.press('Escape');
    await until(()=>customized.pausedBy.size===0,'reset pause binding');
    // Natural spawn pool supplies the new creatures; move only this isolated test room for visual QA.
    await a.keyboard.press('Escape');await until(()=>customized.pausedBy.size===1,'creature visual pause');
    const specimen=createGame({stage:0,difficulty:'normal',seed:504,players:[{id:'specimen'}]});
    specimen.time=240;specimen.players[0].skills=[];specimen.players[0].hp=100000;
    const discovered=new Map();
    for(let i=0;i<3000&&discovered.size<3;i++){specimen.stage=Math.floor(i/120)%16;if(i%120===0)specimen.enemies=[];tick(specimen,.05);for(const enemy of specimen.enemies)if(['charger','bomber','summoner'].includes(enemy.kind))discovered.set(enemy.kind,enemy);}
    check('Three new creature behaviors spawn naturally',discovered.size===3);
    customized.game.enemies=[...discovered.values()].map((enemy,i)=>({...enemy,id:`visual-${i}`,x:traveler.x+(i-1)*115,y:traveler.y-90,frozen:0,charge:null,fuse:undefined}));
    await a.locator('#resume-run').click();await sleep(150);await capture(a,'new-creatures');
    await m.locator('#result-back').click();await m.locator('#controls-btn').click();
    check('Mobile settings fit the viewport',await m.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
    await m.locator('#quality-mode').selectOption('performance');
    check('Performance quality preference persists',await m.evaluate(()=>localStorage.getItem('seasons-quality')==='performance'));
    await capture(m,'mobile-controls-settings');
    await m.locator('#controls-modal .close-button').click();await m.locator('#practice-btn').click();await m.locator('#game-screen').waitFor({state:'visible'});
    await m.locator('#touch-ability').click();await m.waitForFunction(()=>document.querySelector('#touch-ability').textContent.includes('s'));
    check('Mobile has an operational character ability button');
    const renderSample=await a.evaluate(()=>new Promise(resolve=>{const times=[];let previous=performance.now();function sample(now){times.push(now-previous);previous=now;if(times.length<90)requestAnimationFrame(sample);else{times.shift();const sorted=[...times].sort((a,b)=>a-b);resolve({frames:times.length,averageFPS:Math.round(1000/(times.reduce((a,b)=>a+b,0)/times.length)),p95FrameMs:Math.round(sorted[Math.floor(sorted.length*.95)]*10)/10});}}requestAnimationFrame(sample);}));
    report.renderSample=renderSample;check('Render timing sampled from real animation frames',renderSample.frames>=80&&renderSample.averageFPS>0);
    // Renderer stress fixture only: no production save or difficulty changes.
    customized.game.players.forEach(p=>{p.skills=[];p.invulnerable=10000;p.input={x:0,y:0,dash:false};});
    customized.game.enemies=Array.from({length:150},(_,i)=>({...discovered.values().next().value,id:`stress-${i}`,x:traveler.x-350+(i%15)*50,y:traveler.y-220+Math.floor(i/15)*45,hp:10000,maxHp:10000,speed:0,attackCd:100,charge:null,fuse:undefined,comboPartner:null,frozen:0}));
    customized.game.projectiles=Array.from({length:200},(_,i)=>({id:`stress-bullet-${i}`,x:traveler.x-400+(i%20)*40,y:traveler.y-250+Math.floor(i/20)*50,vx:10,vy:0,angle:0,radius:5,kind:'enemy',enemy:true,damage:1,ttl:15}));
    await sleep(300);
    report.stressSample=await a.evaluate(()=>new Promise(resolve=>{const times=[];let previous=performance.now();function sample(now){times.push(now-previous);previous=now;if(times.length<120)requestAnimationFrame(sample);else{times.shift();const sorted=[...times].sort((a,b)=>a-b);resolve({enemies:150,projectiles:200,frames:times.length,averageFPS:Math.round(1000/(times.reduce((a,b)=>a+b,0)/times.length)),p95FrameMs:Math.round(sorted[Math.floor(sorted.length*.95)]*10)/10});}}requestAnimationFrame(sample);}));
    check('Crowded scene stays renderable',report.stressSample.frames>=100);
    await capture(a,'crowded-render-check');


    completeRun(customized,true);await a.locator('#result-modal').waitFor({state:'visible'});
    check('Results display permanent experience gains',(await a.locator('#result-experience').innerText()).includes('旅途经验'));
    await a.locator('#result-back').click();await a.locator('#upgrade-btn').click();
    await a.locator('#shop-modal').waitFor({state:'visible'});const walletBefore=Number((await a.locator('#shop-coins').innerText()).match(/\d+/)[0]);
    await a.locator('[data-item="prism"]').click();await a.waitForFunction(()=>document.querySelector('[data-item="prism"]').dataset.shopAction==='equip');
    check('Shop charges the catalog price',Number((await a.locator('#shop-coins').innerText()).match(/\d+/)[0])===walletBefore-120);
    await a.locator('[data-item="prism"]').click();await a.waitForFunction(()=>document.querySelector('[data-item="prism"]').textContent.includes('卸下'));
    check('Purchased equipment can be worn',(await a.locator('#equipped-slots').innerText()).includes('穿星棱镜'));await capture(a,'equipment-shop');
    await a.reload();await a.waitForFunction(()=>!document.querySelector('#upgrade-btn').disabled);await a.locator('#upgrade-btn').click();
    check('Worn equipment persists after reload',(await a.locator('#equipped-slots').innerText()).includes('穿星棱镜'));
    await a.locator('#shop-modal .close-button').click();await a.locator('#practice-btn').click();await a.locator('#game-screen').waitFor({state:'visible'});
    check('New journey inherits worn equipment',[...service.rooms.values()].some(r=>r.game?.players.some(p=>p.equipment.includes('prism'))));
    await a.evaluate(async()=>{const{MotionWorld}=await import('/motion.js');const original=MotionWorld.prototype.sample;window.__motionTrace=[];MotionWorld.prototype.sample=function(entity,now,dt,options){const value=original.call(this,entity,now,dt,options);if(options.local&&window.__motionTrace.at(-1)?.time!==now)window.__motionTrace.push({time:now,x:value.x});return value;};});
    await a.keyboard.down('d');await sleep(650);await a.keyboard.up('d');
    const movement=await a.evaluate(()=>{const rows=window.__motionTrace.slice(4,-3),deltas=rows.slice(1).map((row,i)=>row.x-rows[i].x);return{frames:deltas.length,forwardFrames:deltas.filter(d=>d>.05).length};});
    check('Movement advances smoothly across render frames',movement.frames>=15&&movement.forwardFrames/movement.frames>.9);report.movementSample=movement;

    check('No failed resource responses', report.failedResources.length === 0);
    check('No browser console errors', report.consoleErrors.length === 0);
  }
  check('No browser exceptions', report.errors.length === 0);
} catch (error) {
  report.failure = error.stack;
  process.exitCode = 1;
} finally {
  if (browser) await browser.close();
  await service.close();
  fs.rmSync(temporary, { recursive: true, force: true });
  fs.writeFileSync(path.join(output, `${initialOnly ? 'initial' : 'continued'}-browser-check.json`), JSON.stringify(report, null, 2));
  console.log(JSON.stringify(report, null, 2));
}
