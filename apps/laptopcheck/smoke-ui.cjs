const fs=require('node:fs'),path=require('node:path');
const {_electron}=require('playwright');
(async()=>{
 const env={...process.env,LAPTOPCHECK_PORTABLE_ROOT:'./LaptopCheck',LAPTOPCHECK_TEST_DATA:'./LaptopCheck/Development/ui-smoke-data'};delete env.ELECTRON_RUN_AS_NODE;
 const app=await _electron.launch({executablePath:path.join(process.env.NODE_PATH,'electron','dist','electron.exe'),args:[__dirname],env,timeout:40000});
 const page=await app.firstWindow();const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.getByRole('button',{name:'清灰前测试',exact:true}).waitFor({timeout:40000});
 await page.waitForFunction(()=>document.getElementById('hardware').textContent.includes('Ryzen'),null,{timeout:120000});
 await page.evaluate(()=>document.fonts.ready);
 await page.screenshot({path:'./LaptopCheck/Development/ui-preview.png'});
 const info=await page.evaluate(()=>window.laptop.call('init'));
 await page.getByRole('button',{name:'设置',exact:true}).click();
 await page.locator('#settings').waitFor({state:'visible'});
 await page.locator('#settingsClose').click();
 const result={at:new Date().toISOString(),errors,hardware:info.hardware.cpu.model,deviceId:info.deviceId,shortcutRegistered:info.shortcutRegistered,tools:Object.keys(info.tools||{}),columnCount:await page.locator('.column').count(),screenshots:['ui-preview.png'],pid:app.process().pid};
 fs.writeFileSync('./LaptopCheck/Development/ui-smoke.json',JSON.stringify(result,null,2));
 await new Promise(resolve=>app.process().once('exit',resolve));
})().catch(e=>{fs.writeFileSync('./LaptopCheck/Development/ui-smoke-error.txt',e.stack);process.exitCode=1;});
