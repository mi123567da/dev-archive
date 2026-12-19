// Local S30 package. Never start Electron, an external relay, or a browser.
import assert from 'node:assert/strict';
import {readFileSync,mkdtempSync,rmdirSync,existsSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {resolve} from 'node:path';
import {createService} from './app/server.js';
const root=fileURLToPath(new URL('.',import.meta.url));
const buildMode=JSON.parse(readFileSync(resolve(root,'app/package.json'),'utf8')).seasonsBuild;
assert.ok(['dev','demo'].includes(buildMode));
const check=process.argv.includes('--check');
const scratch=check || buildMode==='demo' ? mkdtempSync(resolve(root,'.check-')) : null;
const dir=scratch||resolve(root,'local-dev');
const host='127.0.0.1';
const service=createService({host,port:0,buildMode,dataFile:resolve(dir,'profiles.json'),runtimeFile:resolve(dir,'runtime.json')});
let stopping=false;
async function stop(){
  if(stopping)return;
  stopping=true;
  await service.close();
  if(scratch)rmdirSync(scratch);
}
try {
  const address=await service.listen(0,host);
  assert.equal(address.address,host);
  const url='http://127.0.0.1:'+address.port+'/';
  if(check){
    try {
      const health=await (await fetch(url+'api/health',{redirect:'error'})).json();
      assert.ok(health.ok&&health.buildMode===buildMode&&health.game==='seasons-together');
      for(const file of ['','app.js','state-codec.js','ui.css']){
        const res=await fetch(url+file,{redirect:'error'});
        assert.equal(res.status,200);
        assert.ok((await res.text()).length>100);
      }
      assert.equal(Object.keys(service.profiles).length,0);
      assert.equal(existsSync(resolve(dir,'profiles.json')),false);
      console.log(JSON.stringify({buildMode,version:health.version,host,check:true}));
    }finally{await stop();}
  }else{
    console.log('四季同行 '+(buildMode==='dev'?'开发版':'演示版')+' | 仅本机 '+url);
    console.log('分别用两个独立浏览器会话打开同一地址，选择双人，创建或加入房间。Ctrl+C 退出。');
    process.once('SIGINT',stop);
    process.once('SIGTERM',stop);
  }
}catch(error){await stop(); console.error('启动检查失败',error.name);process.exitCode=1}
