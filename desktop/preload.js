'use strict';
const {contextBridge,ipcRenderer}=require('electron');
contextBridge.exposeInMainWorld('studio',{
  init:()=>ipcRenderer.invoke('studio:init'),example:n=>ipcRenderer.invoke('studio:example',n),open:()=>ipcRenderer.invoke('studio:open'),save:(s,n)=>ipcRenderer.invoke('studio:save',s,n),
  build:(s,m,d)=>ipcRenderer.invoke('studio:build',s,m,d),action:(n,a)=>ipcRenderer.invoke('studio:action',n,a),exportTrace:()=>ipcRenderer.invoke('studio:export')
});
