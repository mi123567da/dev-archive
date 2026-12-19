'use strict';
const {BrowserWindow}=require('electron');
const {durable}=require('../core/persistence.cjs');
module.exports=async function reportImage(htmlFile,imageFile){
 const view=new BrowserWindow({show:false,width:1080,height:1440,useContentSize:true,enableLargerThanScreen:true,webPreferences:{sandbox:true,nodeIntegration:false,contextIsolation:true,backgroundThrottling:false}});
 view.webContents.setWindowOpenHandler(()=>({action:'deny'}));
 try{
  await view.loadFile(htmlFile);await view.webContents.executeJavaScript('document.fonts.ready');
  const height=await view.webContents.executeJavaScript('Math.max(1440,document.documentElement.scrollHeight,document.body.scrollHeight)');
  if(!Number.isFinite(height)||height>5000)throw Error('客户报告图片尺寸异常');
  view.setContentSize(1080,Math.ceil(height));
  await view.webContents.executeJavaScript('new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)))');
  const image=await view.webContents.capturePage({x:0,y:0,width:1080,height:Math.ceil(height)},{stayHidden:true,stayAwake:true});
  if(image.isEmpty())throw Error('客户报告图片为空');const final=image.resize({width:1080});durable(imageFile,final.toPNG());return imageFile;
 }finally{view.destroy();}
};
