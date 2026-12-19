// 仅用于自动录制。与 demo.mjs 共用正版服务入口，stdin 关闭即结束。
import {createService} from '../演示版/source/app/server.js';
import {mkdtempSync, rmdirSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
const host='127.0.0.1';
const dir=mkdtempSync(fileURLToPath(new URL('../临时/A25-',import.meta.url)));
const srv=createService({buildMode:'demo',host,port:0,dataFile:join(dir,'empty.json'),runtimeFile:join(dir,'runtime.json')});
const {address,port}=await srv.listen(0,host);
if(address!==host||!port||Object.keys(srv.profiles).length||srv.rooms.size) throw Error('Invalid state');
let done=false;
async function stop(){
 if(done) return;
 done=true;
 await srv.close();
 rmdirSync(dir);
}
process.once('SIGINT',stop);
process.once('SIGTERM',stop);
process.stdin.once('end',stop).resume();
process.stdout.write(port+'\n');
