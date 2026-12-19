const fs=require('node:fs'),path=require('node:path'),os=require('node:os'),assert=require('node:assert/strict');
const {_electron:electron}=require(process.env.PLAYWRIGHT_MODULE||'playwright');
const root=path.resolve(__dirname,'..'),output=path.join(root,'artifacts'),expectedVersion=JSON.parse(fs.readFileSync(path.join(root,'package.json'),'utf8')).version;fs.mkdirSync(output,{recursive:true});
const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-desktop-'));
const executablePath=process.argv[2]||path.join(root,'dist','四季同行-1.9.0-Windows-x64','四季同行.exe');
const report={checks:[],errors:[]};let app;
function check(name,value){assert.ok(value,name);report.checks.push(name);}
(async()=>{try{
  app=await electron.launch({executablePath,args:[],env:{...process.env,SEASONS_QA_DATA:tmp},timeout:30000});
  const launcher=await app.firstWindow();launcher.on('pageerror',e=>report.errors.push(e.message));
  await launcher.locator('#play').waitFor({state:'visible'});await launcher.waitForFunction(()=>!document.querySelector('#play').disabled);
  const info=await launcher.evaluate(()=>window.seasonsDesktop.action('state'));
  check('Native packaged launcher starts without external Node',info.ready&&info.localUrl);
  const health=await fetch(info.localUrl+'/api/health').then(response=>response.json());
  check('Packaged health version matches the release',health.version===expectedVersion&&info.version===expectedVersion);
  report.version=health.version;
  check('Packaged data uses isolated writable user directory',info.dataDir.startsWith(tmp));
  await launcher.screenshot({path:path.join(output,'desktop-launcher.png')});
  report.edition=info.edition;
  if(info.internetAvailable){await launcher.locator('#friend-url').fill('file:///C:/Windows');await launcher.locator('#join').click();await launcher.waitForFunction(()=>document.querySelector('#message').textContent.includes('http'));check('Join refuses non-HTTP schemes',true);}
  else{check('Solo edition hides all joining and sharing controls',await launcher.locator('#join-card').isHidden()&&await launcher.locator('#sharing').isHidden()&&await launcher.locator('#internet').isHidden());check('Solo edition binds no LAN invitation addresses',info.lan.length===0);}
  const game=launcher;await game.locator('#play').click();
  await game.waitForURL(url=>url.origin===info.localUrl&&url.pathname==='/');
  await game.waitForFunction(()=>document.querySelector('#practice-btn')&&!document.querySelector('#practice-btn').disabled);
  check('Packaged game assets load',await game.evaluate(()=>[...document.querySelectorAll('.portrait-wrap img')].every(i=>i.complete&&i.naturalWidth>0)));
  check('Remote game page has no Node globals',await game.evaluate(()=>typeof window.require==='undefined'&&typeof window.process==='undefined'));
  await game.locator('#practice-btn').click();await game.locator('#game-screen').waitFor({state:'visible'});
  await game.keyboard.press('KeyE');await game.waitForTimeout(100);await game.keyboard.press('KeyR');
  await game.waitForTimeout(300);await game.screenshot({path:path.join(output,'desktop-battle.png')});
  check('Packaged app enters a real battle',await game.locator('#run-clock').isVisible());
  await game.close();
  const response=await fetch(info.localUrl+'/download',{method:'HEAD'});
  check('App serves adjacent distribution ZIP',response.ok&&Number(response.headers.get('content-length'))>100000000);
  check('Download is an attachment',/attachment/.test(response.headers.get('content-disposition')));
  report.packageBytes=Number(response.headers.get('content-length'));
  check('No renderer errors',report.errors.length===0);
  console.log(JSON.stringify(report,null,2));
  fs.writeFileSync(path.join(output,'desktop-check.json'),JSON.stringify(report,null,2));
}finally{if(app)await app.close();}})().catch(e=>{console.error(e);process.exitCode=1;});
