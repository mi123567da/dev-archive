'use strict';
const fs=require('node:fs'),path=require('node:path');
async function snapshotFile(source,destination){await fs.promises.mkdir(path.dirname(destination),{recursive:true});const temp=destination+'.mirror.tmp';const bytes=await fs.promises.readFile(source);await fs.promises.writeFile(temp,bytes);const h=await fs.promises.open(temp,'r+');try{await h.sync();}finally{await h.close();}await fs.promises.rename(temp,destination);}
async function mirrorLogs(source,destination){for(const e of await fs.promises.readdir(source,{withFileTypes:true})){if(e.isSymbolicLink())continue;const from=path.join(source,e.name),to=path.join(destination,e.name);if(e.isDirectory())await mirrorLogs(from,to);else if(e.isFile()&&/\.(?:csv|txt|json|jsonl|ini|xml|stop)$/i.test(e.name))await snapshotFile(from,to);}}
module.exports={snapshotFile,mirrorLogs};
