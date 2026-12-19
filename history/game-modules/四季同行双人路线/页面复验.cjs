const fs=require('node:fs'),path=require('node:path'),url=require('node:url'),assert=require('node:assert/strict'),crypto=require('node:crypto');
const root=__dirname, out=path.join(root,'output','playwright'),work=path.join(out,'临时运行');fs.mkdirSync(work,{recursive:true});
process.env.TEMP=work;process.env.TMP=work;process.env.TMPDIR=work;
const {chromium}=require('playwright-core'),file=path.join(root,'双人路线.html');
const exec=path.join(process.env.LOCALAPPDATA,'ms-playwright','chromium_headless_shell-1259','chrome-headless-shell-win64','chrome-headless-shell.exe');
(async()=>{
let browser=await chromium.launch({executablePath:exec,headless:true,args:['--disable-background-networking','--disable-component-update','--disable-sync','--no-first-run','--disable-breakpad','--host-resolver-rules=MAP * ~NOTFOUND']});
try{
 let ctx=await browser.newContext({offline:true,viewport:{width:1400,height:940},locale:'zh-CN'}),p=await ctx.newPage(),issues=[],http=[],visits=[];
 p.on('pageerror',x=>issues.push(x.message));p.on('request',r=>{if(!r.url().startsWith('file:'))http.push(r.url())});
 p.setDefaultTimeout(3500);await p.goto(url.pathToFileURL(file).href);
 let click=id=>p.locator('#'+id).click(),txt=id=>p.locator('#'+id).innerText(),shot=async name=>p.screenshot({path:path.join(out,name+'.png'),fullPage:true});
 await p.locator('#marks button').first().waitFor();await click('ring');await shot('01-普通环形');
 for(let kind of ['ring','branch'])for(let mode of ['standard','stage'])for(let down of [0,1]){
 await click('reset');await click(kind);await click(mode);await p.locator('#who').selectOption(''+down);
 let states=[],escapes=0;
 for(let i=0;i<12;i++){
   let a=await p.evaluate(()=>({title:document.querySelector('#name').textContent,active:[...document.querySelectorAll('#marks button')].findIndex(x=>x.ariaPressed==='true'),route:document.querySelector('#route').textContent,mode:document.querySelector('#spawn').textContent,disabled:[...document.querySelectorAll('#crew button')].map(x=>x.disabled),badges:[...document.querySelectorAll('.badge')].map(x=>x.textContent),width:document.documentElement.scrollWidth,tip:document.querySelector('#hint').textContent}));
   assert.equal(a.active,i);assert.equal(a.width,1400);assert(a.route.includes(kind==='ring'?'环':'分支')||a.route.startsWith(kind==='ring'?'A':'B'));assert(a.mode.includes(mode==='stage'?'210':'720'));assert(a.badges.length===2);
   let downed=i>=2&&i<=4;assert.equal(a.badges[down],downed?'+':String(down+1));
   if(i===4)assert(a.tip.includes('100 / 200'));if(i===5)assert(a.tip.includes('55%'));if(i===10)assert(a.tip.includes('暂停'));if(i===11&&mode==='stage')assert(a.tip.includes('不会存档'));
   for(let k=0;k<2;k++){assert.equal(a.disabled[k],downed||i===11||i===0&&mode==='standard'||i===10&&k===0);if(!a.disabled[k]&&i!==0){
    await click('exit'+k);assert((await txt('tip')).includes('P'+(k+1)));assert((await txt('navline')).includes(k?'2445, 1600':'2355, 1600'));escapes++;
    if(kind==='branch'&&i===10&&mode==='stage'&&down===1)await shot('03-舞台落单返程');
    await click('exit'+k)
   }}
   if(kind==='ring'&&mode==='standard'&&down===0&&i===3)await shot('02-普通救援');
   states.push(a.title);if(i<11)await click('next');
 }
 assert.equal(new Set(states).size,12);visits.push({kind,mode,down:down+1,states,escapes});console.log(kind,mode,down,'12 steps',escapes,'returns')
 }
 await click('prev');assert.equal(await txt('name'),'先行回营');await p.keyboard.press('ArrowLeft');assert.equal(await txt('name'),'首领前沿');
 await p.setViewportSize({width:390,height:844});await p.getByRole('button',{name:'再分流',exact:true}).click();assert.equal(await txt('name'),'再分流');await shot('04-手机分支');
 for(let w of [320,375,390,768,1024,1280]){
 await p.setViewportSize({width:w,height:800});assert(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'overflow '+w)}
 await p.locator('details').nth(1).locator('summary').click();assert.equal(await p.locator('#motion tr').count(),9);assert((await txt('late')).includes('180'));
 await p.locator('details').nth(2).locator('summary').click();assert.equal(await p.locator('#samples tr').count(),7);
 assert.deepEqual(issues,[]);assert.deepEqual(http,[]);
 let report={file,sha256:crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex'),time:new Date().toISOString(),browser:browser.version(),offline:true,scenarioCount:visits.length,steps:visits.flatMap(x=>x.states).length,returns:visits.reduce((n,x)=>n+x.escapes,0),issues,http,visits,viewportWidths:[320,375,390,768,1024,1280,1400]};
 fs.writeFileSync(path.join(out,'页面复验.json'),JSON.stringify(report,null,2));console.log('OK',report.steps,report.returns)
}finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1})
