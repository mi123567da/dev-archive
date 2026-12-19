import fs from 'node:fs';import os from 'node:os';import path from 'node:path';import assert from 'node:assert/strict';import {createRequire} from 'node:module';
import {createService} from '../server.js';import {spawnEnemy} from '../game.js';import {REGIONS} from '../public/world.js';
const require=createRequire(import.meta.url),{chromium}=require(path.join(os.homedir(),'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright'));
const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-attacks-')),service=createService({dataFile:path.join(tmp,'profiles.json')});let browser;const errors=[],report=[];
try{
 const address=await service.listen(0);browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe'});
 for(const [character,skill,branch] of [['bloom','flower','garden'],['shade','shadowOrb','echo'],['gale','bat','enduring']]){
  const page=await browser.newPage({viewport:{width:1440,height:1000}});page.on('pageerror',e=>errors.push(e.message));await page.goto(`http://127.0.0.1:${address.port}`);await page.waitForFunction(()=>!document.querySelector('#practice-btn').disabled);
  await page.locator(`.character-options [data-character=${character}]`).click();await page.locator('#practice-btn').click();await page.locator('#game-screen').waitFor({state:'visible'});
  const g=[...service.rooms.values()].at(-1).game,p=g.players[0];g.spawnBudget=-10000;g.noticeUntil=0;p.x=900;p.y=900;p.hp=p.maxHp=10000;Object.assign(p.skills[0],{level:5,branch,cooldown:0});
  const e=spawnEnemy(g,'tank',{region:REGIONS[0]});Object.assign(e,{x:1170,y:900,hp:1000000,maxHp:1000000,speed:0,damage:0,attackCd:999});
  if(skill==='flower'){
   for(const [x,y] of [[1080,530],[1260,570],[1250,760],[1030,780]]){e.x=x;e.y=y;p.skills[0].cooldown=0;await page.waitForTimeout(150);}
   assert.equal(g.zones.filter(z=>z.kind==='flower').length,4);p.skills[0].cooldown=999;await page.waitForTimeout(200);
  }else await page.waitForTimeout(skill==='shadowOrb'?1400:3200);
  await page.locator(`#skill-bar [data-skill=${skill}]`).waitFor();await page.screenshot({path:`artifacts/attacks-${character}-1.7.png`});
  const damage=e.maxHp-e.hp;assert.ok(damage>0,`${character} ${skill} dealt no damage; p=(${p.x},${p.y}),skill=${JSON.stringify(p.skills[0])},attackSerial=${p.attackSerial},enemy=(${e.x},${e.y}),hp=${e.hp},projectiles=${JSON.stringify(g.projectiles.map(b=>({kind:b.kind,x:b.x,y:b.y,ttl:b.ttl,travel:b.travel,targetId:b.targetId})))}`);report.push({character,skill,branch,damage,flowers:g.zones.filter(z=>z.kind==='flower').length,projectiles:g.projectiles.length});
  await page.locator(`#skill-bar [data-skill=${skill}]`).click();await page.locator('#skill-guide-modal').waitFor({state:'visible'});assert.ok((await page.locator('#skill-guide-grid').textContent()).includes(character==='bloom'?'四重花庭':character==='shade'?'往返残影':'长夜蝠群'));await page.close();
 }
 assert.deepEqual(errors,[]);console.log(JSON.stringify({report,errors},null,2));
}finally{await browser?.close();await service.close();fs.rmSync(tmp,{recursive:true,force:true});}
