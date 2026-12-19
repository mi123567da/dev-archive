import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import crypto from 'node:crypto';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {createRequire} from 'node:module';
import {spawnSync} from 'node:child_process';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..'),require=createRequire(import.meta.url);
const {version}=JSON.parse(fs.readFileSync(path.join(root,'package.json'),'utf8'));
const edition=process.env.SEASONS_EDITION==='solo'?'solo':'online',editionLabel=edition==='solo'?'单机精简版':'联机完整版';
const {createPackage}=process.env.SEASONS_ASAR_MODULE?await import(pathToFileURL(process.env.SEASONS_ASAR_MODULE)):await import('@electron/asar');
const runtime=path.resolve(process.env.SEASONS_RUNTIME_DIR||path.dirname(require('electron')));
const output=path.resolve(process.env.SEASONS_OUTPUT_DIR||path.join(root,'dist')),name='四季同行-'+version+'-'+editionLabel+'-Windows-x64',destination=path.join(output,name);
if(!fs.existsSync(path.join(runtime,'icudtl.dat')))throw Error('Electron runtime missing');
if(path.dirname(destination)!==output||destination===runtime)throw Error('Unsafe destination');
const marker=path.join(destination,'.seasons-generated');
if(fs.existsSync(destination)){
 if(!fs.existsSync(marker))throw Error('Refusing to overwrite an unowned folder');
 fs.rmSync(destination,{recursive:true});
}
fs.mkdirSync(destination,{recursive:true});fs.writeFileSync(marker,version);
// Copy only runtime files, never adjacent user source or save data.
for(const entry of fs.readdirSync(runtime,{withFileTypes:true})){
 if(entry.isFile()&&!['四季同行.exe','electron.exe','先读我.txt','游戏数值总表.xlsx','.seasons-generated'].includes(entry.name))fs.copyFileSync(path.join(runtime,entry.name),path.join(destination,entry.name));
}
for(const folder of ['locales','resources']){
 fs.mkdirSync(path.join(destination,folder),{recursive:true});
 for(const entry of fs.readdirSync(path.join(runtime,folder),{withFileTypes:true})){
  if(!entry.isFile()||['app.asar','default_app.asar','组件说明.txt','ASSETS.md','cloudflared.exe','cloudflared-source.json'].includes(entry.name))continue;
  if(folder==='locales'&&!['zh-CN.pak','en-US.pak'].includes(entry.name))continue;
  fs.copyFileSync(path.join(runtime,folder,entry.name),path.join(destination,folder,entry.name));
 }
}
fs.copyFileSync(path.join(runtime,fs.existsSync(path.join(runtime,'electron.exe'))?'electron.exe':'四季同行.exe'),path.join(destination,'四季同行.exe'));
const staging=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-build-'));
try{
 fs.mkdirSync(path.join(staging,'node_modules'),{recursive:true});
 for(const item of ['server.js','game.js','pets.js','campaign.js','content.js','public','desktop']){
  const source=path.join(root,item),destination=path.join(staging,item);
  const unregisteredArt=path.join(root,'public/assets/animations/hero-redraw-v2');
  const copyOptions={recursive:true};
  if(item==='public')copyOptions.filter=entry=>{
   const absolute=path.resolve(entry);
   return absolute!==unregisteredArt&&!absolute.startsWith(unregisteredArt+path.sep);
  };
  fs.cpSync(source,destination,copyOptions);
 }
 fs.cpSync(path.join(root,'node_modules/ws'),path.join(staging,'node_modules/ws'),{recursive:true});
 fs.writeFileSync(path.join(staging,'package.json'),JSON.stringify({name:'seasons-together',productName:'四季同行',version,type:'module',main:'desktop/main.cjs',seasonsEdition:edition}));
 await createPackage(staging,path.join(destination,'resources/app.asar'));
}finally{if(path.dirname(path.resolve(staging))===path.resolve(os.tmpdir())&&path.basename(staging).startsWith('seasons-build-'))fs.rmSync(staging,{recursive:true});}
if(edition==='online'){
 const provenance=JSON.parse(fs.readFileSync(path.join(root,'tools/cloudflared-source.json'),'utf8')),tunnel=path.join(root,'tools/cloudflared.exe');
 const hash=crypto.createHash('sha256').update(fs.readFileSync(tunnel)).digest('hex');if(hash.toLowerCase()!==provenance.SHA256.toLowerCase())throw Error('cloudflared checksum mismatch');
 fs.copyFileSync(tunnel,path.join(destination,'resources/cloudflared.exe'));fs.copyFileSync(path.join(root,'tools/cloudflared-source.json'),path.join(destination,'resources/cloudflared-source.json'));
}
fs.copyFileSync(path.join(root,'BGM-LICENSES.md'),path.join(destination,'resources','BGM-LICENSES.md'));
console.log('Built '+destination);
if(!process.argv.includes('--no-zip')){
 const zip=destination+'.zip';
 if(fs.existsSync(zip))fs.rmSync(zip);
 if(fs.existsSync(zip+'.sha256'))fs.rmSync(zip+'.sha256');
 const quote=v=>"'"+v.replaceAll("'","''")+"'";
 const result=spawnSync('powershell.exe',['-NoProfile','-NonInteractive','-WindowStyle','Hidden','-Command','Add-Type -AssemblyName System.IO.Compression.FileSystem; [System.IO.Compression.ZipFile]::CreateFromDirectory('+quote(destination)+','+quote(zip)+',[System.IO.Compression.CompressionLevel]::Optimal,$true)'],{windowsHide:true,stdio:'inherit'});
 if(result.status!==0)throw Error('ZIP creation failed');
 fs.writeFileSync(zip+'.sha256',crypto.createHash('sha256').update(fs.readFileSync(zip)).digest('hex')+'  '+path.basename(zip)+'\n');
}
