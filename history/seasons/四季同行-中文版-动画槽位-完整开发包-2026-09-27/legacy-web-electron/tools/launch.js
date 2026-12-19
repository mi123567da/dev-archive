import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawn} from 'node:child_process';
import os from 'node:os';
import {createService} from '../server.js';

const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const port=Number(process.env.PORT)||3210;
const local=`http://localhost:${port}`;
const internet=process.argv.includes('--internet');
const direct=process.argv.includes('--direct');
const runtime=path.join(root,'data','runtime.json');
fs.mkdirSync(path.dirname(runtime),{recursive:true});
let service,tunnel,closing=false;
function openBrowser(url){if(process.argv.includes('--no-open'))return;const child=process.platform==='win32'?spawn('cmd.exe',['/c','start','',url],{windowsHide:true,stdio:'ignore'}):spawn(process.platform==='darwin'?'open':'xdg-open',[url],{stdio:'ignore'});child.on('error',()=>{});child.unref();}
function localAddresses(){const addrs=[];for(const list of Object.values(os.networkInterfaces()))for(const it of list||[])if(it.family==='IPv4'&&!it.internal)addrs.push(it.address);return [...new Set(addrs)];}
async function stop(){if(closing)return;closing=true;tunnel?.kill();try{const info=JSON.parse(fs.readFileSync(runtime));if(info.pid===process.pid)fs.unlinkSync(runtime);}catch{}if(service)await service.close();process.exit(0);}
process.on('SIGINT',stop);process.on('SIGTERM',stop);
process.on('exit',()=>{tunnel?.kill();});
try{
  let existing=false;
  try {const r=await fetch(`${local}/api/health`,{signal:AbortSignal.timeout(1000)});existing=(await r.json()).game==='seasons-together';}catch{}
  if(existing){
    if(direct){
      console.log(`\n  端口 ${port} 已经有游戏服务器在运行（多半是之前打开的“开始游戏”或“互联网联机”黑色窗口）。`);
      console.log('  直连模式需要重新绑定所有网卡，请先关闭所有旧的黑色窗口，再重新双击“直连联机.cmd”。');
      process.exit(0);
    }
    console.log('\n  检测到已有游戏服务器在运行，直接打开现有游戏。');
  } else {
    const packageFile=path.join(root,'dist',`四季同行-${JSON.parse(fs.readFileSync(path.join(root,'package.json'),'utf8')).version}-Windows-x64.zip`);service=createService({downloadFile:fs.existsSync(packageFile)?packageFile:undefined});await service.listen(port,direct?'0.0.0.0':undefined);
  }
  console.log('\n  四季同行 · 双人肉鸽\n');
  console.log(`  本机游玩：${local}`);
  console.log('  WASD / 方向键移动，空格闪避，技能自动攻击。');
  openBrowser(local);
  if(direct){
    console.log('\n  直连模式已开启：服务器已绑定所有网卡，朋友可直接通过你的 IP 访问，无需互联网隧道。');
    console.log('  请把下面任一地址发给朋友（用 Radmin VPN 时发 26.x 开头的地址）：');
    for(const ip of localAddresses())console.log(`    http://${ip}:${port}`);
    console.log(`  若朋友无法访问，请确认双方连入同一 Radmin VPN 网络，并检查本机 Windows 防火墙未拦截端口 ${port}。`);
  }
  if(internet){
    const binary=path.join(root,'tools','cloudflared.exe');
    if(!fs.existsSync(binary))throw new Error('缺少 tools/cloudflared.exe。请按照 README 的官方下载地址放入文件，然后重新启动。');
    const previous=(()=>{try{return JSON.parse(fs.readFileSync(runtime));}catch{return null;}})();
    if(previous?.pid&&previous.publicUrl){try{process.kill(previous.pid,0);console.log(`\n  公网连接已在另一个窗口运行：${previous.publicUrl}`);console.log('  可以将该链接发给朋友。');}catch{startTunnel(binary);}}
    else startTunnel(binary);
  }else if(!direct)console.log('\n  与远方朋友联机：关闭本窗口后双击“互联网联机.cmd”（走隧道），或双击“直连联机.cmd”（走 IP 直连）。');
  console.log('\n  请保持本窗口和电脑运行；按 Ctrl+C 关闭。\n');
}catch(error){console.error(`\n  启动失败：${error.message}\n`);if(service)await service.close();process.exitCode=1;}

function startTunnel(binary){
  console.log('\n  正在建立互联网连接，通常需要 10—40 秒……');
  const log=fs.createWriteStream(path.join(root,'data','tunnel.log'),{flags:'w'});
  let publicUrl='',registered=false,buffer='';
  tunnel=spawn(binary,['tunnel','--no-autoupdate','--protocol','auto','--url',`http://127.0.0.1:${port}`],{cwd:root,windowsHide:true,stdio:['ignore','pipe','pipe']});
  function ingest(chunk){
    const text=chunk.toString();log.write(text);buffer=(buffer+text).slice(-16000);
    const found=buffer.match(/https:\/\/[a-z0-9-]+\.trycloudflare\.com/);
    if(found&&!publicUrl){publicUrl=found[0];console.log(`\n  朋友访问链接：${publicUrl}`);console.log('  在游戏中创建房间，再把链接与房间码发给朋友。');console.log('  临时链接在重新启动后会变化。请在营地备份存档码。\n');
      fs.writeFileSync(runtime,JSON.stringify({pid:process.pid,publicUrl,updatedAt:Date.now()}));
      fs.writeFileSync(path.join(root,'本次联机地址.txt'),`四季同行\r\n\r\n本机打开：${local}\r\n朋友打开：${publicUrl}\r\n\r\n进入游戏后创建房间，把房间码也告诉朋友。\r\n请保持互联网联机窗口运行。重新启动后地址会变化。\r\n`);
    }
    if(!registered&&buffer.includes('Registered tunnel connection')){registered=true;console.log('  互联网通道已连接。');}
  }
  tunnel.stdout.on('data',ingest);tunnel.stderr.on('data',ingest);
  tunnel.on('error',error=>console.error('  联机程序启动失败：'+error.message));
  tunnel.on('exit',code=>{log.end();if(!closing){console.error(`  互联网通道已关闭（${code}）。本地游戏仍可用；重新运行启动器可重连。`);try{const info=JSON.parse(fs.readFileSync(runtime));if(info.pid===process.pid)fs.unlinkSync(runtime);}catch{}}});
  setTimeout(()=>{if(!registered&&!closing)console.log('  连接仍未就绪，可查看 data/tunnel.log。某些网络可能无法访问临时公网通道。');},45000).unref();
}
