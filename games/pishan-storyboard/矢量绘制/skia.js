const {loadImage, createCanvas,Image} = require('./.runtime/node_modules/@napi-rs/canvas')
const reader=require('node:readline').createInterface({input:process.stdin,crlfDelay:Infinity})
const {once}=require('node:events')
const fs=require('node:fs')
async function go(){
  let t=Date.now(),n=0,w=Number(process.argv[2]||1920),h=w*9/16,output=createCanvas(w,h),ctx=output.getContext('2d')
  for await(const s of reader){
   if(!s.trim())continue
   let data=s.replace('width="1600" height="900"','width="'+w+'" height="'+h+'"')
   let img=await loadImage(Buffer.from(data))
   ctx.drawImage(img,0,0,w,h)
   if(process.argv[3]==='bench'){ if(n===0)fs.writeFileSync('skia_first.jpg',output.toBuffer('image/jpeg',93));let px=output.data()}
   else if(!process.stdout.write(output.data()))await once(process.stdout,'drain')
   n++
  }
  console.error(n,(Date.now()-t)/1000)
}
go().catch(e=>{console.error(e);process.exit(1)})
