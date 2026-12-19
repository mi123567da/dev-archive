const {app,BrowserWindow,ipcMain,clipboard,shell,dialog,session}=require('electron');
const fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {pathToFileURL}=require('node:url');
const {spawn}=require('node:child_process');
const root=path.resolve(__dirname,'..');
const metadata=require('../package.json'),edition=metadata.seasonsEdition||'online',internetAvailable=edition!=='solo';
const editionLabel=internetAvailable?'联机完整版':'单机精简版';
const zipName=`四季同行-${metadata.version}-${editionLabel}-Windows-x64.zip`;
const qaDir=process.env.SEASONS_QA_DATA;
app.setName('四季同行');
app.setPath('userData',qaDir?path.resolve(qaDir):path.join(app.getPath('appData'),'seasons-together'));
let launcher,gameWindow,service,tunnel,localUrl='',publicUrl='',tunnelStatus='尚未开启互联网联机',closing=false,ready=false;
const dataDir=()=>path.join(app.getPath('userData'),'data');
const runtimeFile=()=>path.join(dataDir(),'runtime.json');
function packageFile(){return [path.join(path.dirname(process.execPath),'..',zipName),path.join(path.dirname(process.execPath),zipName),path.join(root,'dist',zipName)].find(p=>fs.existsSync(p));}
function state(){const lan=[];if(internetAvailable)for(const entries of Object.values(os.networkInterfaces()))for(const n of entries||[])if(n.family==='IPv4'&&!n.internal)lan.push(`http://${n.address}:${new URL(localUrl||'http://localhost:3210').port}`);return {ready,localUrl,publicUrl,internetAvailable,edition,tunnelStatus:internetAvailable?tunnelStatus:'单机精简版 · 公网与局域网入口已关闭',downloadUrl:publicUrl&&packageFile()?publicUrl+'/download':'',lan:[...new Set(lan)],dataDir:dataDir(),version:app.getVersion()};}
function publish(){if(launcher&&!launcher.isDestroyed())launcher.webContents.send('desktop:state',state());}
function allowSender(event){if(event.sender!==launcher?.webContents||event.senderFrame?.url!==pathToFileURL(path.join(__dirname,'index.html')).href)throw new Error('Invalid launcher sender');}
function blockLauncherNavigation(event){event.preventDefault();}
function returnToLauncher(){
  if(!launcher||launcher.isDestroyed())return;
  gameWindow=null;
  launcher.webContents.removeListener('will-navigate',blockGameNavigation);
  launcher.setTitle('四季同行 · 出发营地');
  launcher.loadFile(path.join(__dirname,'index.html')).then(()=>launcher?.webContents.on('will-navigate',blockLauncherNavigation)).catch(()=>{});
}
let blockGameNavigation;
async function openGame(raw){
  const target=new URL(raw);if(!['http:','https:'].includes(target.protocol)||target.username||target.password)throw new Error('请输入 http:// 或 https:// 开头的游戏地址');
  target.hash='';target.search='';target.pathname='/';
  const health=await fetch(new URL('/api/health',target),{signal:AbortSignal.timeout(10000)}).then(r=>r.json());
  if(health.game!=='seasons-together')throw new Error('这个地址不是四季同行服务器，请核对朋友发来的链接');
  if(gameWindow&&!gameWindow.isDestroyed()){launcher.focus();if(new URL(launcher.webContents.getURL()||target.href).origin!==target.origin)throw new Error('请先返回出发营地，再连接另一座营地');return;}
  gameWindow=launcher;
  launcher.webContents.removeListener('will-navigate',blockLauncherNavigation);
  launcher.setTitle('四季同行 · 双人冒险');
  blockGameNavigation=(event,url)=>{try{if(new URL(url).origin!==target.origin)event.preventDefault();}catch{event.preventDefault();}};
  launcher.webContents.on('will-navigate',blockGameNavigation);
  await launcher.loadURL(target.href);
}
function startTunnel(){
  if(!internetAvailable)throw new Error('这是单机精简版；如需双人联机，请使用联机完整版');
  if(tunnel)return state();
  const binary=app.isPackaged?path.join(process.resourcesPath,'cloudflared.exe'):path.join(root,'tools','cloudflared.exe');
  if(!fs.existsSync(binary))throw new Error('缺少联机组件，请重新解压完整应用包');
  publicUrl='';tunnelStatus='正在建立互联网连接，通常需要 10–40 秒…';publish();
  const log=fs.createWriteStream(path.join(dataDir(),'tunnel.log'),{flags:'w'});let buffer='',registered=false;
  tunnel=spawn(binary,['tunnel','--no-autoupdate','--protocol','auto','--url',localUrl],{windowsHide:true,stdio:['ignore','pipe','pipe']});
  const ingest=chunk=>{const text=chunk.toString();log.write(text);buffer=(buffer+text).slice(-20000);const match=buffer.match(/https:\/\/[a-z0-9-]+\.trycloudflare\.com/);if(match&&!publicUrl){publicUrl=match[0];fs.writeFileSync(runtimeFile(),JSON.stringify({pid:process.pid,publicUrl,updatedAt:Date.now()}));publish();}if(!registered&&buffer.includes('Registered tunnel connection')){registered=true;tunnelStatus='互联网通道已连接，房主请打开本机营地创建房间';publish();}};
  tunnel.stdout.on('data',ingest);tunnel.stderr.on('data',ingest);
  tunnel.on('error',e=>{tunnelStatus='连接失败：'+e.message;publish();});
  tunnel.on('exit',()=>{tunnel=null;publicUrl='';log.end();try{fs.unlinkSync(runtimeFile());}catch{}if(!closing){tunnelStatus='互联网通道已关闭，可再次点击开启';publish();}});
  setTimeout(()=>{if(tunnel&&!registered){tunnelStatus='通道仍在连接，请检查网络；同一局域网可直接使用下方地址';publish();}},45000).unref();return state();
}
if(!app.requestSingleInstanceLock()){try{fs.mkdirSync(app.getPath('userData'),{recursive:true});fs.writeFileSync(path.join(app.getPath('userData'),'startup-error.log'),`${new Date().toISOString()}\nAnother instance owns the application lock.\n`);}catch{}app.quit();}else{
app.on('second-instance',()=>{if(launcher){if(launcher.isMinimized())launcher.restore();launcher.show();launcher.focus();}});
app.whenReady().then(async()=>{
  fs.mkdirSync(dataDir(),{recursive:true});
  session.defaultSession.setPermissionRequestHandler((_webContents,_permission,callback)=>callback(false));
  const {createService}=await import(pathToFileURL(path.join(root,'server.js')).href);
  service=createService({dataFile:path.join(dataDir(),'profiles.json'),runtimeFile:runtimeFile(),downloadFile:packageFile()});
  let address;
  for(const port of [3210,3211,3212,0]){try{address=await service.listen(port,internetAvailable?'0.0.0.0':'127.0.0.1');break;}catch(e){if(e.code!=='EADDRINUSE')throw e;}}
  localUrl=`http://127.0.0.1:${address.port}`;ready=true;
  launcher=new BrowserWindow({title:'四季同行 · 出发营地',width:1280,height:850,minWidth:780,minHeight:620,backgroundColor:'#172720',autoHideMenuBar:true,webPreferences:{preload:path.join(__dirname,'preload.cjs'),nodeIntegration:false,contextIsolation:true,sandbox:true}});
  launcher.webContents.setWindowOpenHandler(()=>({action:'deny'}));launcher.webContents.on('will-navigate',blockLauncherNavigation);
  launcher.on('closed',()=>{launcher=null;gameWindow=null;});
  launcher.on('close',e=>{if(!closing&&gameWindow){const selected=dialog.showMessageBoxSync(launcher,{type:'question',buttons:['继续游玩','返回出发营地','退出并关闭房间'],defaultId:0,cancelId:0,message:'返回出发营地会结束当前页面；退出会关闭正在进行的房间和互联网连接。'});if(selected===0){e.preventDefault();return;}if(selected===1){e.preventDefault();returnToLauncher();return;}}else if(!closing&&tunnel){const selected=dialog.showMessageBoxSync(launcher,{type:'question',buttons:['继续使用','退出并关闭房间'],defaultId:0,cancelId:0,message:'退出后，互联网连接会关闭。'});if(selected===0){e.preventDefault();return;}}app.quit();});
  ipcMain.handle('desktop:action',async(event,action,value)=>{allowSender(event);try{
    if(action==='state')return state();
    if(action==='play'){await openGame(localUrl);return state();}
    if(action==='join'){if(!internetAvailable)throw new Error('单机精简版不提供加入房间功能');await openGame(String(value||'').trim());return state();}
    if(action==='internet')return startTunnel();
    if(action==='copy'){const values={play:publicUrl,download:state().downloadUrl,local:localUrl,lan:state().lan[0]};if(!values[value])throw new Error('地址尚未就绪');clipboard.writeText(values[value]);return state();}
    if(action==='saves'){await shell.openPath(dataDir());return state();}
    throw new Error('未知操作');
  }catch(e){return {...state(),error:e.message};}});
  await launcher.loadFile(path.join(__dirname,'index.html'));
}).catch(e=>{try{fs.mkdirSync(app.getPath('userData'),{recursive:true});fs.writeFileSync(path.join(app.getPath('userData'),'startup-error.log'),`${new Date().toISOString()}\n${e.stack||e.message}\n`);}catch{}console.error(e);dialog.showErrorBox('四季同行启动失败',e.message);app.quit();});
app.on('before-quit',()=>{closing=true;tunnel?.kill();try{fs.unlinkSync(runtimeFile());}catch{}service?.close();});
app.on('window-all-closed',()=>app.quit());
}
