// Independent, memory-only candidate. No saved address, profile or director credentials.
import {execFile} from 'node:child_process';
import {createService} from './source/app/server.js';
import {mkdtempSync,rmdirSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import assert from 'node:assert/strict';
const host='127.0.0.1';
const work=mkdtempSync(fileURLToPath(new URL('./.demo-',import.meta.url)));
const service=createService({buildMode:'demo',host,port:0,dataFile:join(work,'empty.json')});
let closing=false;
async function stop(){
  if(closing)return;
  closing=true;
  await service.close();
  rmdirSync(work);
}
try{
  const {address,port}=await service.listen(0,host);
  assert.equal(address,host);
  const url='http://'+host+':'+port+'/';
  if(process.argv.includes('--check')){
    try{
      const info=await (await fetch(url+'api/health',{redirect:'error',headers:{connection:'close'},signal:AbortSignal.timeout(8000)})).json();
      assert.ok(info.ok&&info.buildMode==='demo');
      for(const [file,text] of [['','game-canvas'],['app.js','requestFullState'],['state-codec.js','readDelta']]){
        const response=await fetch(url+file,{redirect:'error',headers:{connection:'close'},signal:AbortSignal.timeout(8000)});
        assert.equal(response.status,200);
        assert.ok((await response.text()).includes(text));
      }
      assert.equal(service.rooms.size,0);
      assert.equal(Object.keys(service.profiles).length,0);
      console.log('PASS 本机演示入口、内存模式、首页、客户端与解码器，0 个既有玩家或房间');
    }finally{await stop();}
  }else{
    console.log('四季同行 14  |  本机演示 · 临时身份');
    console.log('本机地址    '+url);
    console.log('单人请选择「单人挑战」。双人请用两个标签页打开同一地址。');
    if(process.platform==='win32' && process.argv.includes('--open') && !process.argv.includes('--pipe')){
      execFile('explorer.exe',[url],{windowsHide:true},()=>{});
    }
    console.log('双方选择双人模式，第一位创建房间，第二位输入房间码加入。');
    console.log('临时断线请保留标签页。关闭标签页会失去演示身份。按 Ctrl+C 停止服务。');
    if(process.argv.includes('--pipe')){process.stdin.once('end',stop);process.stdin.resume();}
    process.once('SIGINT',stop);
    process.once('SIGTERM',stop);
  }
}catch(error){
  await stop();
  console.error('启动或检查失败',error.cause?.code||error.code||error.name,error.message);
  process.exitCode=1;
}
