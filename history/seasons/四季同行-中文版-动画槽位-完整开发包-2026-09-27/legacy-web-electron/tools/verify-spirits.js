import fs from 'node:fs';import os from 'node:os';import path from 'node:path';import assert from 'node:assert/strict';import {createRequire} from 'node:module';
import {createService} from '../server.js';import {hurtPet} from '../pets.js';
const require=createRequire(import.meta.url),{chromium}=require(path.join(os.homedir(),'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright'));
const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-spirits-')),service=createService({dataFile:path.join(tmp,'profiles.json')});let browser;const errors=[];
try{
 const address=await service.listen(0);browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe'});
 for(const mobile of [false,true]){
  const page=await browser.newPage({viewport:mobile?{width:390,height:844}:{width:1440,height:1000},isMobile:mobile,hasTouch:mobile});page.on('pageerror',e=>errors.push(e.message));
  await page.goto(`http://127.0.0.1:${address.port}`);await page.waitForFunction(()=>!document.querySelector('#practice-btn').disabled);await page.locator('[data-character=gale]').click();await page.locator('#practice-btn').click();await page.locator('#game-screen').waitFor({state:'visible'});
  const g=[...service.rooms.values()].at(-1).game,p=g.players[0];g.spawnBudget=-10000;p.x=1000;p.y=650;p.skills=[];
  const button=page.locator(mobile?'#touch-utility':'#ability-bar [data-ability=utility]');
  for(let i=1;i<=12;i++){p.abilityCooldowns.utility=0;await button.click();await page.waitForFunction(n=>document.querySelector('#pet-hud').textContent.includes(`风灵 ×${n} ·`),i);assert.equal(g.pets.length,i);assert.ok(await button.isDisabled());}
  hurtPet(g,g.pets[0],999999);await page.waitForFunction(()=>document.querySelector('#pet-hud').textContent.includes('复活中 1'));
  p.abilityCooldowns.utility=0;await button.click();await page.waitForFunction(()=>document.querySelector('#pet-hud').textContent.includes('风灵 ×13'));assert.equal(g.pets[0].hp,0);
  await page.locator(mobile?'#touch-secondary':'#ability-bar [data-ability=secondary]').click();await page.waitForFunction(()=>document.querySelector('#pet-hud').textContent.includes('存活 13'));
  assert.ok(g.pets.every(pet=>pet.hp>0&&pet.boosted));assert.equal(await page.locator('#pet-hud .pet-chip').count(),1);
  if(mobile)assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  await page.screenshot({path:`artifacts/spirits-${mobile?'mobile':'desktop'}-1.7.1.png`});await page.close();
 }
 assert.deepEqual(errors,[]);console.log('Desktop and touch: summon 13 spirits, respect cooldown, preserve dead spirit, E revives all, compact counter, no mobile overflow or browser exceptions.');
}finally{await browser?.close();await service.close();fs.rmSync(tmp,{recursive:true,force:true});}
