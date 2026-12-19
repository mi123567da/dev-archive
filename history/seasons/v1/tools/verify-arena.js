import fs from 'node:fs';import os from 'node:os';import path from 'node:path';import assert from 'node:assert/strict';import {createRequire} from 'node:module';
import {createService} from '../server.js';import {spawnEnemy} from '../game.js';import {REGIONS} from '../public/world.js';
const require=createRequire(import.meta.url),{chromium}=require(path.join(os.homedir(),'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright'));
const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-arena-')),service=createService({dataFile:path.join(tmp,'profiles.json')});let browser;const errors=[];
try{
 const addr=await service.listen(0);browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe'});
 const page=await browser.newPage({viewport:{width:1440,height:1000}});page.on('pageerror',e=>errors.push(e.message));
 await page.addInitScript(()=>{localStorage.setItem('seasons-music','off');window.drawn=[];const draw=CanvasRenderingContext2D.prototype.fillText;CanvasRenderingContext2D.prototype.fillText=function(s,...args){if(window.drawn.length<20000)window.drawn.push(String(s));return draw.call(this,s,...args);};});
 await page.goto(`http://127.0.0.1:${addr.port}`);await page.waitForFunction(()=>!document.querySelector('#practice-btn').disabled);await page.locator('#practice-btn').click();await page.locator('#game-screen').waitFor({state:'visible'});
 const g=[...service.rooms.values()][0].game,p=g.players[0];assert.equal(p.gold,420);g.spawnBudget=-1e6;g.time=1440;g.fieldBossCount=24;g.bossSpawnCount=8;
 Object.assign(p,{x:1280,y:1020,hp:1e6,maxHp:1e6,nextXp:1e9,skills:[]});
 const e=spawnEnemy(g,'boss',{region:REGIONS[0]});Object.assign(e,{x:1460,y:1080,phase:3,attackCd:0,baseSpeed:0,speed:0});
 await page.waitForFunction(()=>window.drawn.some(s=>s.includes('飞天下砸')));await page.screenshot({path:'artifacts/arena-slam-1.10.png'});
 await page.waitForTimeout(1600);e.phase=4;e.attackCd=0;g.bossSpecialReadyAt=0;
 await page.waitForFunction(()=>window.drawn.some(s=>s.includes('全屏波')));await page.waitForTimeout(1700);await page.screenshot({path:'artifacts/arena-wave-1.10.png'});
 await page.keyboard.down('a');await page.waitForTimeout(600);await page.keyboard.up('a');assert.ok(p.x>=1222);
 await page.setViewportSize({width:390,height:844});await page.waitForTimeout(250);await page.screenshot({path:'artifacts/arena-mobile-1.10.png'});assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
 assert.deepEqual(errors,[]);console.log(JSON.stringify({initialGold:p.gold,boundary:p.x>=1222,slamRendered:true,waveRendered:true,mobile:true,errors},null,2));
}finally{await browser?.close();await service.close();fs.rmSync(tmp,{recursive:true,force:true});}
