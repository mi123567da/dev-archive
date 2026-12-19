// Offline regression entry, no npm install and no dependency downloads.
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
const cwd=fileURLToPath(new URL('../',import.meta.url));
const node=process.execPath;
const env={...process.env,PYTHONDONTWRITEBYTECODE:'1',PYTHONUTF8:'1'};
let failed=0;
function run(name,cmd,args,json=false){
  const result=spawnSync(cmd,args,{cwd,env,encoding:'utf8',windowsHide:true,maxBuffer:4*1024*1024});
  let summary='';
  if(json&&result.stdout){
    try{
      const data=JSON.parse(result.stdout);summary=JSON.stringify(data.summary||data);
    }catch{summary='无法解析测试输出';}
  }
  const ok=result.status===0;
  if(!ok)failed++;
  console.log(ok?'PASS':'FAIL',name,summary);
  if(!ok)console.log('请复核',cmd===node?'node':'python',args.join(' '),'退出码',result.status??result.error?.code);
}
run('本机入口',node,['demo.mjs','--check']);
run('启动端口',node,['--test','tests/loopback-port.mjs']);
run('原编码 8 项',node,['--test','tests/codec.mjs']);
run('S02 席位与结算',node,['tests/seats.mjs'],true);
run('S03 异常帧',node,['tests/faults.mjs'],true);
run('原版协议 6 项',node,['--test','tests/contract.mjs']);
run('原版玩法',node,['tests/gameplay.mjs']);
if(process.argv.includes('--ui')){
  run('双人基础流程','python',['-B','tests/coop.py']);
  run('S10 延迟与断线','python',['-B','tests/recovery.py'],true);
  run('S10 战斗区','python',['-B','tests/field.py'],true);
}
if(process.argv.includes('--clock'))run('S02 自然 90 秒',node,['tests/wall-clock.mjs'],true);
if(failed)process.exitCode=1;
