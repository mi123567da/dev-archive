const {chromium}=require(process.env.PLAYWRIGHT_MODULE||'playwright');
const fs=require('node:fs');
const path=require('node:path');
const root=path.resolve(__dirname,'..');
const output=path.join(root,'artifacts');fs.mkdirSync(output,{recursive:true});
const base=process.env.GAME_URL||'http://localhost:3210';
(async()=>{
  const browser=await chromium.launch({executablePath:process.env.BROWSER_PATH||'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',headless:true});
  const errors=[];
  try{
    const ca=await browser.newContext({viewport:{width:1440,height:1080}});
    const cb=await browser.newContext({viewport:{width:1366,height:900}});
    const a=await ca.newPage(),b=await cb.newPage();
    for(const page of [a,b])page.on('pageerror',e=>errors.push(e.message));
    await Promise.all([a.goto(base),b.goto(base)]);
    await a.waitForFunction(()=>!document.querySelector('#create-btn').disabled&&document.querySelector('.world-overview'));
    if(await a.locator('.world-overview button,.world-overview [data-season]').count())throw new Error('The static four-season world overview must not expose fake region choices.');
    await a.screenshot({path:path.join(output,'01-camp.png'),fullPage:true});
    await a.screenshot({path:path.join(output,'02-four-season-world-overview.png'),fullPage:true});
    await a.locator('#create-btn').click();
    await a.locator('#lobby-modal').waitFor({state:'visible'});
    const code=(await a.locator('#lobby-code').textContent()).trim();
    await b.locator('[data-character="bloom"]').click();
    await b.locator('#room-code').fill(code);await b.locator('#join-btn').click();
    await b.locator('#lobby-modal').waitFor({state:'visible'});
    await a.locator('#ready-btn').click();await b.locator('#ready-btn').click();
    await a.waitForFunction(()=>!document.querySelector('#start-btn').disabled);
    await a.screenshot({path:path.join(output,'03-party.png'),fullPage:true});
    await a.locator('#start-btn').click();
    await a.locator('#game-screen').waitFor({state:'visible'});await b.locator('#game-screen').waitFor({state:'visible'});
    await a.keyboard.down('KeyD');await b.keyboard.down('KeyS');
    await a.waitForTimeout(1000);await a.keyboard.up('KeyD');await b.keyboard.up('KeyS');
    let sawChoice=false;
    const until=Date.now()+25000;
    while(Date.now()<until){
      for(const page of [a,b]){
        if(await page.locator('#choice-modal').isVisible()){
          if(!sawChoice){await page.screenshot({path:path.join(output,'05-skill-choice.png'),fullPage:true});sawChoice=true;}
          await page.locator('#choice-cards button').first().click();
        }
      }
      await a.waitForTimeout(500);
    }
    await a.screenshot({path:path.join(output,'04-coop-battle.png'),fullPage:true});
    await b.reload();await b.locator('#game-screen').waitFor({state:'visible'});
    const result={twoBrowserContexts:true,players:await a.locator('#player-hud').innerText(),timer:await a.locator('#run-clock').innerText(),sawChoice,reconnect:true,errors};
    await a.locator('#game-menu-btn').click();
    a.on('dialog',dialog=>dialog.accept());
    await a.locator('#quit-run').click();
    const mobile=await browser.newContext({viewport:{width:390,height:844},isMobile:true,hasTouch:true});
    const mp=await mobile.newPage();mp.on('pageerror',e=>errors.push(e.message));await mp.goto(base);await mp.waitForTimeout(1000);
    await mp.screenshot({path:path.join(output,'06-mobile-camp.png'),fullPage:true});
    result.mobileHorizontalOverflow=await mp.evaluate(()=>document.documentElement.scrollWidth>innerWidth+1);
    console.log(JSON.stringify(result,null,2));
    fs.writeFileSync(path.join(output,'browser-check.json'),JSON.stringify(result,null,2));
    if(errors.length||result.mobileHorizontalOverflow||!sawChoice)process.exitCode=1;
  }finally{await browser.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
