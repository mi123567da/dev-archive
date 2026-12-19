'use strict';
const {BrowserWindow}=require('electron');
const fs=require('node:fs'),path=require('node:path');

module.exports=async function customerPreview(file,parent){
 const png=fs.readFileSync(file);
 const view=new BrowserWindow({parent,show:false,width:660,height:940,minWidth:360,minHeight:500,autoHideMenuBar:true,title:'客户报告预览',icon:path.join(__dirname,'..','assets','laptopcheck.png'),backgroundColor:'#e9eef1',webPreferences:{sandbox:true,nodeIntegration:false,contextIsolation:true}});
 view.webContents.setWindowOpenHandler(()=>({action:'deny'}));
 try{
  const html=`<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:"><title>客户报告预览</title><style>html,body{margin:0;background:#e9eef1}main{max-width:1080px;margin:0 auto}img{display:block;width:100%;height:auto;background:white}</style></head><body><main><img alt="客户维护报告" src="data:image/png;base64,${png.toString('base64')}"></main></body></html>`;
  await view.loadURL('data:text/html;charset=utf-8,'+encodeURIComponent(html));
  await view.webContents.executeJavaScript("document.querySelector('img').decode()");
  view.webContents.on('will-navigate',event=>event.preventDefault());
  view.show();return view;
 }catch(error){view.destroy();throw error;}
};
