// Windows development entry. The OS owns the single-writer lock for this directory.
import {execFile} from 'node:child_process';
import {createService} from './source/app/server.js';
import {mkdirSync,mkdtempSync,readFileSync,realpathSync,renameSync,rmdirSync,writeFileSync} from 'node:fs';
import {createServer,createConnection} from 'node:net';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import assert from 'node:assert/strict';
const host='127.0.0.1';
const checking=process.argv.includes('--check');
function showGame(url){
  if(process.platform==='win32' && process.argv.includes('--open') && !checking && !process.argv.includes('--pipe')){
    execFile('explorer.exe',[url],{windowsHide:true},()=>{});
  }
}
const folder=realpathSync(fileURLToPath(new URL('./',import.meta.url)));
const work=checking?mkdtempSync(join(folder,'.check-dev-')):join(folder,'local-09');
mkdirSync(work,{recursive:true});
const dir=realpathSync(work);
const hash=createHash('sha256').update(process.platform==='win32'?dir.toLowerCase():dir).digest('hex').slice(0,32);
const endpoint=process.platform==='win32'?'\\\\.\\pipe\\sjt-'+hash:join(dir,'.single-instance.sock');
const saved=join(work,'last-port.txt');
let service,server,closing=false,notify;
const ready=new Promise(resolve=>{notify=resolve});
function listenOnce(){
  return new Promise((resolve,reject)=>{
    const gate=createServer(client=>{
      client.on('error',()=>{});
      client.setTimeout(4000,()=>client.destroy());
      ready.then(port=>client.end(String(port)));
    });
    gate.once('error',e=>e.code==='EADDRINUSE'?resolve(false):reject(e));
    gate.listen({path:endpoint,exclusive:true},()=>{server=gate;resolve(true)});
  });
}
async function current(){
  const str=await new Promise((resolve,reject)=>{
    let value='';
    const c=createConnection(endpoint);
    c.setTimeout(5000,()=>c.destroy(new Error('instance not ready')));
    c.on('error',reject);
    c.on('data',chunk=>{value+=chunk;if(value.length>5)c.destroy(new Error('invalid port'));});
    c.on('end',()=>resolve(value));
  });
  const port=Number(str);
  assert.ok(/^[0-9]{1,5}$/.test(str) && port>=1 && port<=65535);
  const url='http://'+host+':'+port+'/';
  const health=await (await fetch(url+'api/health',{signal:AbortSignal.timeout(2000),redirect:'error'})).json();
  assert.ok(health.ok&&health.buildMode==='dev'&&health.game==='seasons-together');
  console.log('本目录的开发版已经在运行，直接打开 '+url);
  showGame(url);
}
async function stop(){
  if(closing)return;
  closing=true;
  notify(0);
  try{if(service)await service.close();}
  finally{
    if(server)await new Promise(resolve=>server.close(resolve));
    if(checking)rmdirSync(work);
  }
}
async function run(){
  if(!checking && !await listenOnce()){await current();return;}
  let preferred=0;
  if(!checking){
    try{
      const prior=readFileSync(saved,'utf8').trim();
      if(/^\d{4,5}$/.test(prior)&&+prior>=1024&&+prior<=65535)preferred=+prior;
    }catch(e){if(e.code!=='ENOENT')throw e;}
  }
  service=createService({buildMode:'dev',host,port:0,dataFile:join(work,'profiles.json')});
  let addr;
  try{addr=await service.listen(preferred,host);}
  catch(e){
    if(!preferred||!['EADDRINUSE','EACCES','EBROWSERPORT'].includes(e.code))throw e;
    addr=await service.listen(0,host);
    console.log('原端口不可用，已换端口。如需找回存档，请在游戏里使用自己的恢复口令。');
  }
  assert.equal(addr.address,host);
  const url='http://'+host+':'+addr.port+'/';
  if(checking){
    const info=await (await fetch(url+'api/health',{redirect:'error',headers:{connection:'close'},signal:AbortSignal.timeout(8000)})).json();
    assert.ok(info.ok&&info.buildMode==='dev');
    for(const [file,text] of [['','game-canvas'],['app.js','requestFullState'],['state-codec.js','readDelta']]){
      const response=await fetch(url+file,{redirect:'error',headers:{connection:'close'},signal:AbortSignal.timeout(8000)});
      assert.equal(response.status,200);
      assert.ok((await response.text()).includes(text));
    }
    assert.equal(service.rooms.size,0);
    assert.equal(Object.keys(service.profiles).length,0);
    console.log('PASS 开发入口、空白目录、首页、客户端与解码器');
    await stop();return;
  }
  const tmp=saved+'.'+process.pid+'.tmp';
  writeFileSync(tmp,String(addr.port),{flag:'wx'});
  renameSync(tmp,saved);
  notify(addr.port);
  console.log('四季同行 14  |  本机存档版 · 档案位于 local-09');
  console.log('打开 '+url+'　第二位玩家请使用另一个浏览器或无痕窗口。');
  showGame(url);
  console.log('请在游戏里保存自己的恢复口令。临时断线请保留标签页。按 Ctrl+C 停止服务。');
  if(process.argv.includes('--pipe')){process.stdin.once('end',stop);process.stdin.resume();}
  process.once('SIGINT',stop);
  process.once('SIGTERM',stop);
}
try{await run();}catch(error){
  await stop();
  console.error('启动失败。若开发版正在保存或退出，请待其结束后重试。',error.cause?.code||error.code||error.name,error.message);
  process.exitCode=1;
}
