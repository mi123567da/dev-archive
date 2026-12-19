'use strict';
const MB=1024*1024,docLimit=60000;
let files=[],preparing=false,fileBatch=0;
const formatBytes=n=>n<MB?Math.max(1,Math.round(n/1024))+' KB':(n/MB).toFixed(1)+' MB';
function resetFiles(){files=[];fileBatch++;preparing=false;drawFiles()}
function drawFiles(){
 const tray=$('tray');tray.replaceChildren();
 for(const f of files){
  const card=node('div',null,'upload');
  const preview=button('',()=>previewFile(f),'inspect');
  if(f.kind==='image'){
   const img=node('img');img.src='data:image/jpeg;base64,'+f.data;img.alt='';preview.append(img)
  }else preview.append(node('b',f.ext.toUpperCase(),'fileType'));
  const desc=node('span');desc.append(node('b',f.name),node('small',f.info));preview.append(desc);
  const remove=button('×',()=>{files=files.filter(x=>x!==f);drawFiles()},'removeFile');
  preview.type=remove.type='button';remove.ariaLabel='移除 '+f.name;remove.disabled=!!ctl||preparing;
  card.append(preview,remove);tray.append(card)
 }
 if(preparing)tray.append(node('small','正在本机处理附件…'));
 $('fileHint').hidden=!files.length;
 $('attach').disabled=preparing||!!ctl||isPaused();
 sync()
}
function previewFile(f){
 const preview=node(f.kind==='image'?'img':'pre',null,'preview');
 if(f.kind==='image'){preview.src='data:image/jpeg;base64,'+f.data;preview.alt='预览'}else preview.textContent=f.data;
 modal('发送前预览',node('b',f.name,'fileTitle'),node('p',f.info),preview)
}
async function shrink(f){
 let bmp;
 try{bmp=await createImageBitmap(f,{imageOrientation:'from-image'})}
 catch{throw Error('这张图片无法解码，请换成 JPG、PNG 或 WebP')}
 try{
  if(bmp.width*bmp.height>80000000)throw Error('图片像素过高，请先裁剪至 8000 万像素以内');
  const c=document.createElement('canvas'),ctx=c.getContext('2d',{alpha:false});
  let ratio=Math.min(1,2048/Math.max(bmp.width,bmp.height));
  for(let q of [.90,.80,.70,.69,.68,.65]){
   c.width=Math.max(1,Math.round(bmp.width*ratio));c.height=Math.max(1,Math.round(bmp.height*ratio));
   ctx.fillStyle='white';ctx.fillRect(0,0,c.width,c.height);ctx.imageSmoothingQuality='high';
   ctx.drawImage(bmp,0,0,c.width,c.height);
   const blob=await new Promise(r=>c.toBlob(r,'image/jpeg',q));
   if(blob?.size<=1.5*MB){
    const url=await new Promise((ok,no)=>{let r=new FileReader();r.onload=()=>ok(r.result);r.onerror=no;r.readAsDataURL(blob)});
    return {kind:'image',data:url.split(',')[1],info:formatBytes(f.size)+' → '+formatBytes(blob.size)+' · '+c.width+'×'+c.height}
   }
   if(q<=.70)ratio*=.78
  }
  throw Error('无法压缩到 1.5 MB，请裁剪图片')
 }finally{bmp.close()}
}
async function pdfText(buffer){
 const lib=await import('/vendor/pdf.min.mjs');
 lib.GlobalWorkerOptions.workerSrc='/vendor/pdf.worker.min.mjs';
 const job=lib.getDocument({data:buffer,isEvalSupported:false,useWasm:false,disableFontFace:true,cMapUrl:location.origin+'/vendor/cmaps/',cMapPacked:true,stopAtErrors:true});
 job.onPassword=()=>job.destroy();
 let text='';
 try{
  const pdf=await job.promise;
  for(let p=1;p<=pdf.numPages;p++){
   if(p>300)throw Error('PDF 超过 300 页，请拆分后再上传');
   const page=await pdf.getPage(p),content=await page.getTextContent();
   text+=content.items.map(v=>(v.str||'')+(v.hasEOL?'\n':' ')).join('')+'\n';page.cleanup();
   if(text.length>docLimit)break
  }
  return text
 }finally{await job.destroy()}
}
function officeText(buffer,ext){
 const wanted={docx:/^word\/document\.xml$/,pptx:/^ppt\/slides\/slide\d+\.xml$/,xlsx:/^xl\/(sharedStrings|worksheets\/sheet\d+)\.xml$/}[ext];
 let size=0;
 const entries=fflate.unzipSync(new Uint8Array(buffer),{filter(entry){
  if(!wanted.test(entry.name))return false;
  size+=entry.originalSize;
  if(size>24*MB)throw Error('文档展开超过 24 MB，请拆分');
  return true
 }});
 const decoder=new TextDecoder(),parser=new DOMParser();
 function parse(data){
  const src=decoder.decode(data);
  if(/<!DOCTYPE|<!ENTITY/i.test(src))throw Error('文档包含不支持的 XML 声明');
  const xml=parser.parseFromString(src,'application/xml');
  if(xml.querySelector('parsererror'))throw Error('文档结构异常');
  return xml
 }
 const tags=(el,name)=>Array.from(el.getElementsByTagNameNS('*',name));
 const runs=el=>tags(el,'t').map(t=>t.textContent).join('');
 let s='',strings=[];
 for(const key of Object.keys(entries).sort((a,b)=>a.localeCompare(b,'en',{numeric:true}))){
  const xml=parse(entries[key]);
  if(key==='xl/sharedStrings.xml'){strings=tags(xml,'si').map(runs);continue}
  if(ext==='xlsx'){
   for(const row of tags(xml,'row')){
    for(const c of tags(row,'c')){
     const v=tags(c,'v')[0]?.textContent||'';
     s+=(c.getAttribute('t')==='s'?(strings[Number(v)]||''):v||runs(c))+'\t';
     if(s.length>docLimit)return s
    }
    s+='\n'
   }
  }else s+=tags(xml,'p').map(runs).join('\n')+'\n';
  if(s.length>docLimit)break
 }
 return s
}
async function documentFile(f,ext){
 const batch=fileBatch;
 const buffer=await f.arrayBuffer();
 if(batch!==fileBatch)return null;
 let text='';
 if(ext==='pdf')text=await pdfText(buffer);
 else if(['docx','xlsx','pptx'].includes(ext)){
  if(!window.fflate)await new Promise((ok,no)=>{
   const script=document.createElement('script');script.src='/vendor/index.js';
   script.onload=ok;script.onerror=()=>no(Error('文档组件加载失败，请检查网络再试'));document.head.append(script)
  });
  text=officeText(buffer,ext)
 }
 else{
  const bytes=new Uint8Array(buffer);
  try{text=new TextDecoder(bytes[0]===255&&bytes[1]===254?'utf-16le':'utf-8',{fatal:true}).decode(buffer)}
  catch{text=new TextDecoder('gb18030',{fatal:true}).decode(buffer)}
  if(text.includes('\0'))throw Error('请使用纯文本文件')
 }
 if(batch!==fileBatch)return null;
 text=text.trim();
 if(!text)throw Error('没有提取到文字，扫描件请作为图片发送');
 const left=docLimit-files.reduce((n,f)=>n+(f.kind==='text'?f.data.length:0),0);
 if(!left)throw Error('本次附件已达到 6 万字，请分开发送');
 let partial=text.length>left;
 if(partial&&!confirm('附件文字超出本次容量。仅发送前 '+left+' 字？取消可先拆分文件。'))return null;
 text=text.slice(0,left);
 if(/[\uD800-\uDBFF]$/.test(text))text=text.slice(0,-1);
 return {kind:'text',data:text,info:formatBytes(f.size)+' · '+(partial?'仅前 ':'')+text.length+' 字'}
}
async function addFiles(input){
 if(!input.length||preparing||ctl||!me||me.state!=='active')return;
 if(isPaused())return toast('服务已暂停，恢复聊天后可添加附件');
 if(input.length+files.length>4)return toast('一次最多选 4 个附件');
 if(input.concat(files).reduce((n,f)=>n+f.size,0)>60*MB)return toast('附件合计不能超过 60 MB');
 const seq=++fileBatch;preparing=true;drawFiles();
 const ready=[];
 try{
  for(const f of input){
   if(!f.size)throw Error('无法添加空文件');
   let ext=f.name.split('.').pop().toLowerCase();
   let img=/^(jpg|jpeg|png|webp|avif|bmp|heic|heif)$/.test(ext);
   if(!img&&!/^(txt|csv|md|json|log|pdf|docx|xlsx|pptx|tsv)$/.test(ext))throw Error('仅支持静态图片、PDF、Office 新格式和文本');
   if(f.size>(img?30:20)*MB)throw Error(img?'原图最大 30 MB':'单个文档最大 20 MB');
   const item=img?await shrink(f):await documentFile(f,ext);
   if(fileBatch!==seq)return;
   if(item){Object.assign(item,{name:f.name,size:f.size,ext});files.push(item);ready.push(item)}
  }
 }catch(e){if(seq===fileBatch)toast(e.message&&/[\u4e00-\u9fff]/.test(e.message)?e.message:'无法读取文件，请检查文件格式或移除文档密码')}
 finally{
  if(seq===fileBatch){
   preparing=false;
   if(ready.length&&!temporary){
    if(current&&!confirm('添加附件将新建临时对话，不会携带当前历史。继续吗？'))files=[];
    if(files.length){
     const draft=$('input').value,items=files;fresh();files=items;temporary=true;paintModel();$('input').value=draft
    }
   }
   drawFiles()
  }
 }
}
$('attach').onclick=()=>{
 modal('添加附件',node('p','图片每张最多 30 MB，自动转成 1.5 MB 以内的 JPEG。文档每个最多 20 MB。'),
 node('p','支持 JPG、PNG、WebP、PDF、DOCX、XLSX、PPTX 和纯文本。文档只提取文字，合计最多 6 万字。'),
 node('small','最多 4 个，共 60 MB。只在发送时上传处理后的内容。附件使用临时对话，新一批会替换上一批。'),
 button('选择图片或文件',()=>{$('modal').close();$('file').click()},'solid'))
};
$('file').onchange=()=>{const picked=Array.from($('file').files);$('file').value='';addFiles(picked)};
document.addEventListener('paste',e=>{if(e.clipboardData.files.length&&!$('modal').open){e.preventDefault();addFiles(Array.from(e.clipboardData.files))}});
for(const type of ['dragover','drop'])document.addEventListener(type,e=>{
 if(!e.dataTransfer.types.includes('Files'))return;
 e.preventDefault();if(type==='drop'&&!$('modal').open)addFiles(Array.from(e.dataTransfer.files))
});

boot();
