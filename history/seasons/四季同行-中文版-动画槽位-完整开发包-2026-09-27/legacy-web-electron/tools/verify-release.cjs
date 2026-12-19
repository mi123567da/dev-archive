const fs=require('node:fs'),path=require('node:path'),os=require('node:os'),{spawn}=require('node:child_process');
const {chromium}=require(path.join(os.homedir(),'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright'));
const root=path.resolve(__dirname,'..'),version=JSON.parse(fs.readFileSync(path.join(root,'package.json'),'utf8')).version;
const defaultExe=path.join(root,'dist',`四季同行-${version}-联机完整版-Windows-x64`,'四季同行.exe');
const exe=path.resolve(process.argv[2]||defaultExe),tmp=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-release-'));
let child,browser,game;
const screenshot=(name)=>path.join(root,'artifacts',`release-${version}-${name}.png`);
function waitForDebugEndpoint(process){return new Promise((resolve,reject)=>{let log='';const timer=setTimeout(()=>reject(Error('CDP timeout waiting for Electron')),20000);process.stderr.on('data',data=>{log=(log+data).slice(-12000);const match=log.match(/DevTools listening on (ws:\/\/\S+)/);if(match){clearTimeout(timer);resolve(match[1]);}});process.once('error',error=>{clearTimeout(timer);reject(error);});process.once('exit',(code,signal)=>{clearTimeout(timer);reject(Error(`Electron exited before DevTools was ready (${code??signal})`));});});}
async function waitForPageReady(page,selector){await page.waitForFunction(selector=>{const el=document.querySelector(selector);return el&&!el.disabled;},selector,{timeout:20000});}
(async()=>{try{
 if(!fs.existsSync(exe))throw Error(`找不到游戏程序：${exe}`);
 child=spawn(exe,['--remote-debugging-port=0','--disable-gpu'],{windowsHide:true,env:{...process.env,SEASONS_QA_DATA:tmp},stdio:['ignore','ignore','pipe']});
 const endpoint=await waitForDebugEndpoint(child);
 browser=await chromium.connectOverCDP(endpoint);const context=browser.contexts()[0];
 game=context.pages()[0];if(!game)game=await context.waitForEvent('page',{timeout:10000});
 await waitForPageReady(game,'#play');
 const launcherUrl=game.url();
 const info=await game.evaluate(()=>window.seasonsDesktop.action('state'));
 if(!info.ready)throw Error('启动器服务尚未准备好');
 await game.locator('#play').click();
 await game.waitForURL(url=>url.origin===info.localUrl&&url.pathname==='/');
 await game.waitForLoadState('load');
 await waitForPageReady(game,'#practice-btn');
 if(context.pages().length!==1)throw Error(`启动器进入选人界面时产生了额外 Electron 页面：${context.pages().length}`);
 const menuState=await game.evaluate(()=>({
  url:location.href,title:document.title,
  names:[...document.querySelectorAll('.character-option')].map(el=>el.textContent.trim()),
  seasons:[...document.querySelectorAll('.map-region')].map(el=>el.textContent.trim()),
  overflow:document.documentElement.scrollHeight>innerHeight+2,
  width:innerWidth,height:innerHeight
 }));
 if(menuState.names.length!==4)throw Error(`选人页面未展示完整的4位角色：${menuState.names.length}`);
 await game.setViewportSize({width:1024,height:760});
 await game.waitForFunction(()=>innerWidth<=1050&&innerWidth>=780&&innerHeight>0,{},{timeout:10000});
 const resizedState=await game.evaluate(()=>({width:innerWidth,height:innerHeight,scrollHeight:document.documentElement.scrollHeight,menu:!!document.querySelector('#menu:not(.hidden)')}));
 if(!resizedState.menu||resizedState.scrollHeight>resizedState.height+2)throw Error(`选人页面缩放后无法完整显示：${JSON.stringify(resizedState)}`);
 await game.setViewportSize({width:1280,height:850});
 await game.waitForFunction(()=>innerWidth>=1100,{},{timeout:10000});
 await game.locator('.character-option[data-character="gale"]').click();
 await game.waitForFunction(()=>document.querySelector('.character-option[data-character="gale"]')?.getAttribute('aria-pressed')==='true');
 await game.locator('#practice-btn').click();
 await game.locator('#game-screen').waitFor({state:'visible',timeout:20000});
 await game.locator('#skill-bar [data-skill=bat]').waitFor({timeout:20000});
 const clock=await game.locator('#run-clock').innerText();if(!clock.includes('/ 12:00'))throw Error(`开局后流程时钟未显示12分钟上限：${clock}`);
 const result=await game.evaluate(async()=>{const health=await (await fetch('/api/health',{cache:'no-store'})).json();const music=await import('/music-score.js');return {tracks:music.musicTracks.length,version:health.version,game:health.game};});
 if(result.game!=='seasons-together'||result.version!==version)throw Error(`服务健康检查失败：${JSON.stringify(result)}`);
 if(result.tracks!==36)throw Error(`音乐资源检查失败：${JSON.stringify(result)}`);
 if(context.pages().length!==1)throw Error(`开始游戏后 Electron 页面数量异常：${context.pages().length}`);
 await game.screenshot({path:screenshot('battle')});
 console.log(JSON.stringify({version,exe,launcherUrl,menu:menuState,resized:resizedState,clock,...result,sameElectronPage:true,started:true,mode:'software GPU test'},null,2));
}catch(error){if(game){console.log(await game.evaluate(()=>({url:location.href,screen:document.querySelector('#game-screen')?.className,practiceDisabled:document.querySelector('#practice-btn')?.disabled,skillBar:document.querySelector('#skill-bar')?.innerHTML,clock:document.querySelector('#run-clock')?.textContent})).catch(()=>null));await game.screenshot({path:screenshot('failure')}).catch(()=>{});}throw error;}finally{
 await browser?.close();
 if(child&&child.exitCode===null){child.kill();await Promise.race([new Promise(resolve=>child.once('exit',resolve)),new Promise(resolve=>setTimeout(resolve,2000))]);}
 for(let attempt=0;attempt<4;attempt++){
  try{fs.rmSync(tmp,{recursive:true,force:true});break;}
  catch(error){if(error.code!=='EPERM'||attempt===3)console.warn(`临时测试目录未清理：${tmp}（${error.code}）`);else await new Promise(resolve=>setTimeout(resolve,250));}
 }
}})().catch(error=>{console.error(error);process.exitCode=1;});
