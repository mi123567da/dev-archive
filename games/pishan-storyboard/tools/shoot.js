// Reads one independent SVG exposure per line, writes RGBAs. Rendered with resvg.
const {Resvg}=require('./.runtime/node_modules/@resvg/resvg-js')
const reader=require('node:readline').createInterface({input:process.stdin,crlfDelay:Infinity})
const {once}=require('node:events')
const fs=require('node:fs')
const opt={font:{loadSystemFonts:false},fitTo:{mode:'width',value:Number(process.argv[2]||1920)},logLevel:'error'}
async function run(){
 let t=Date.now(),cnt=0
 for await(const line of reader){
   if(!line.trim())continue
   let r=new Resvg(line,opt).render()
   if(process.argv[3]=='bench'){
    if(cnt===0)fs.writeFileSync('resvg_first.png',r.asPng())
    const px=r.pixels
   } else if(!process.stdout.write(r.pixels)){ await once(process.stdout,'drain') }
   cnt++
 }
 console.error(cnt, (Date.now()-t)/1000)
}
run().catch(e=>{console.error(e);process.exit(1)})
