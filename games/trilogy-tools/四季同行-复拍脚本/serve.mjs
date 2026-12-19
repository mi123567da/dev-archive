import {createService} from './copy/app/server.js';
import {resolve} from 'node:path';
const host='127.0.0.1';
const service=createService({buildMode:'demo',port:0,host,dataFile:resolve('tmp/profiles.json'),runtimeFile:resolve('tmp/runtime.json')});
const address=await service.listen(0,host);
if(address.address!==host||!address.port)throw Error('not local');
console.log(address.port);
process.stdin.once('end',async()=>{await service.close();process.exit(0)}).resume();