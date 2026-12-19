'use strict';
const fs=require('node:fs'), path=require('node:path');
function durable(file,text){fs.mkdirSync(path.dirname(file),{recursive:true});const fd=fs.openSync(file,'w');try{fs.writeFileSync(fd,text);fs.fsyncSync(fd);}finally{fs.closeSync(fd);}}
function atomicJson(file,value){const tmp=file+'.tmp';durable(tmp,JSON.stringify(value,null,2));fs.renameSync(tmp,file);}
function appendLine(file,value){fs.mkdirSync(path.dirname(file),{recursive:true});const fd=fs.openSync(file,'a');try{fs.writeSync(fd,value+'\n');fs.fsyncSync(fd);}finally{fs.closeSync(fd);}}
function cell(v){if(v===null||v===undefined)return '';const t=String(v);return /[",\r\n]/.test(t)?'"'+t.replaceAll('"','""')+'"':t;}
function appendCsv(file,fields,row){if(!fs.existsSync(file))appendLine(file,'\ufeff'+fields.join(','));appendLine(file,fields.map(k=>cell(row[k])).join(','));}
function readJson(file){return JSON.parse(fs.readFileSync(file,'utf8').replace(/^\ufeff/,''));}
function listRecords(root){const records=[];function walk(dir,depth){if(depth>5||!fs.existsSync(dir))return;for(const e of fs.readdirSync(dir,{withFileTypes:true})){if(e.isSymbolicLink())continue;const p=path.join(dir,e.name);if(e.isDirectory()&&!['runtime','tools','raw','native'].includes(e.name))walk(p,depth+1);else if(e.isFile()&&/^record\.json$/.test(e.name)){try{records.push({...readJson(p),directory:dir});}catch(error){records.push({status:'corrupt',directory:dir,error:error.message});}}}}walk(root,0);return records.sort((a,b)=>String(b.startedAt).localeCompare(String(a.startedAt)));}
function recoverInterrupted(root){for(const r of listRecords(root)){if(r.status==='running'){r.status='incomplete';r.error='上次程序意外退出，原始数据已保留，未作完成结论';atomicJson(path.join(r.directory,'record.json'),r);}}}
module.exports={durable,atomicJson,appendLine,appendCsv,readJson,listRecords,recoverInterrupted};
