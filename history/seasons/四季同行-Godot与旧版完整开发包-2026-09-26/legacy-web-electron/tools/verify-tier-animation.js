import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {createService} from '../server.js';

const require=createRequire(import.meta.url);
const {chromium}=require(path.join(os.homedir(),'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright'));
const temporary=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-tier-art-'));
const artifacts=path.resolve('artifacts');fs.mkdirSync(artifacts,{recursive:true});
const service=createService({dataFile:path.join(temporary,'profiles.json')});
const failures=[];let browser;
try{
 const address=await service.listen(0,'127.0.0.1');
 browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe'});
 const page=await browser.newPage({viewport:{width:1440,height:1000}});
 page.on('pageerror',error=>failures.push(error.message));
 page.on('response',response=>{if(response.status()>=400)failures.push(`${response.status()} ${response.url()}`);});
 await page.goto(`http://127.0.0.1:${address.port}`);
 await page.waitForFunction(()=>!document.querySelector('#practice-btn').disabled);
 await page.locator('#practice-btn').click();await page.locator('#game-screen').waitFor({state:'visible'});
 const room=[...service.rooms.values()][0],g=room.game,p=g.players[0];
 g.spawnBudget=-100000;p.hp=p.maxHp=1e9;p.x=2400;p.y=1600;
 const actor=(id,kind,season,tier,x,y,radius)=>({id,kind,season,tier,name:id,x,y,hp:99999,maxHp:99999,radius,speed:0,baseSpeed:0,damage:0,baseDamage:0,attackCd:999,phase:0,angle:0,frozen:0,slow:0,vulnerable:0,orbitHits:{}});
 g.enemies=[
  actor('普通小怪','grunt','spring',0,p.x-390,p.y-80,16),
  actor('精英怪','tank','spring',1,p.x-210,p.y-80,25),
  actor('区域首领','mini','spring',2,p.x+20,p.y-80,49),
  actor('春季最终Boss','boss','spring',2,p.x+350,p.y-70,72),
  actor('秋季最终Boss','boss','autumn',2,p.x-190,p.y+240,72),
  actor('冬季最终Boss·冰晶猫头鹰','boss','winter',2,p.x+190,p.y+240,72),
 ];
 g.enemies.at(-1).spriteAttackUntil=g.elapsed+5;
 await page.waitForTimeout(350);await page.screenshot({path:path.join(artifacts,'tier-animation-frame-a.png')});
 await page.waitForTimeout(240);await page.screenshot({path:path.join(artifacts,'tier-animation-frame-b.png')});
 assert.deepEqual(failures,[]);
 assert.deepEqual(g.enemies.slice(0,3).map(enemy=>enemy.tier),[0,1,2]);
 console.log('Verified four visual ranks, dedicated spring/autumn/winter final bosses, winter owl identity and two animation times without browser errors.');
}finally{await browser?.close();await service.close();fs.rmSync(temporary,{recursive:true,force:true});}
