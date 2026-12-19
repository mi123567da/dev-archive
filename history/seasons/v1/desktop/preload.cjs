const {contextBridge,ipcRenderer}=require('electron');
contextBridge.exposeInMainWorld('seasonsDesktop',{action:(action,value)=>ipcRenderer.invoke('desktop:action',action,value),onState:callback=>ipcRenderer.on('desktop:state',(_event,value)=>callback(value))});
