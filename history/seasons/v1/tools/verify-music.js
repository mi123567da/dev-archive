import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {createRequire} from 'node:module';
import {createService} from '../server.js';
const require=createRequire(import.meta.url);
const {chromium}=require(path.join(os.homedir(),'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright'));
const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'seasons-music-'));
const service=createService({dataFile:path.join(tmp,'profiles.json')});
let browser;
try{
 const address=await service.listen(0);
 browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe',args:['--autoplay-policy=no-user-gesture-required']});
 const page=await browser.newPage(),errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.goto(`http://127.0.0.1:${address.port}`);
 const report=await page.evaluate(async()=>{
  const {createMusic}=await import('/music.js'),{musicTracks}=await import('/music-score.js');
  const rendered=[];
  for(const track of musicTracks){
   const ctx=new OfflineAudioContext(1,44100*2,44100);
   const adapter={currentTime:0,state:'running',destination:ctx.destination,createGain:()=>ctx.createGain(),createBiquadFilter:()=>ctx.createBiquadFilter(),createOscillator:()=>ctx.createOscillator()};
   const music=createMusic(adapter,()=>({season:track.season,stage:track.stage,boss:track.boss?{kind:track.kind}:null,playing:true,enabled:true,volume:.35}));
   const buffer=await ctx.startRendering(),data=buffer.getChannelData(0);
   let energy=0,peak=0;for(const n of data){if(!Number.isFinite(n))throw Error('nonfinite audio');energy+=n*n;peak=Math.max(peak,Math.abs(n));}
   const rms=Math.sqrt(energy/data.length);if(rms<.00001||peak>=1)throw Error(`invalid output ${track.id}: ${rms}, ${peak}`);
   if(music.trackId!==track.id)throw Error('wrong score');music.destroy();
   rendered.push({id:track.id,rms,peak});
  }
  const ctx=new AudioContext();await ctx.resume();let mood={season:'spring',playing:true,enabled:true,volume:.35};
  const music=createMusic(ctx,()=>mood),transitions=[];
  for(const update of [{stage:0,boss:{kind:'mini'}},{boss:{kind:'boss'}},{rest:true},{enabled:false},{enabled:true,rest:false,boss:null},{season:'winter'}]){Object.assign(mood,update);music.update();transitions.push(music.trackId);}
  music.destroy();await ctx.close();return {rendered,transitions};
 });
 if(errors.length)throw Error(errors.join('\n'));
 fs.mkdirSync('artifacts',{recursive:true});fs.writeFileSync('artifacts/music-check.json',JSON.stringify(report,null,2));
 console.log(`Rendered ${report.rendered.length} scores: audible, finite, no clipping. Transitions: ${report.transitions.join(', ')}`);
}finally{await browser?.close();await service.close();fs.rmSync(tmp,{recursive:true,force:true});}
