'use strict';
const {app,BrowserWindow,ipcMain,dialog,Menu} = require('electron');
const fs=require('node:fs/promises');const path=require('node:path');const {Engine}=require('./bridge.cjs');
// The portable bundle keeps a writable engine directory next to its executable.
const root=app.isPackaged?path.resolve(process.resourcesPath,'..','engine'):path.resolve(__dirname,'..');
let win,engine=new Engine(root),busy=false,closing=false,closeRequested=false;
function handle(channel,fn){ipcMain.handle(channel,async(event,...args)=>{if(!win||event.sender!==win.webContents||event.senderFrame?.frameTreeNodeId!==win.webContents.mainFrame.frameTreeNodeId)throw new Error('Invalid IPC sender');if(busy)throw new Error('正在处理上一项操作。');busy=true;try{return await fn(...args);}finally{busy=false;if(closeRequested&&!closing)win.close();}});}
async function readSource(file){const data=await fs.readFile(file);if(data.length>262144||! /^[\x09\x0a\x0d\x20-\x7e]*$/.test(data.toString('latin1')))throw new Error('仅支持 256 KiB 内的 ASCII 汇编源码。');return {name:path.basename(file),source:data.toString('ascii')};}
app.whenReady().then(()=>{
  Menu.setApplicationMenu(null);
  win=new BrowserWindow({width:1440,height:950,minWidth:980,minHeight:680,backgroundColor:'#10161e',title:'x86 Studio 1.0.0 · Assembly Workbench',icon:path.join(__dirname,'assets','icon.png'),webPreferences:{preload:path.join(__dirname,'preload.js'),nodeIntegration:false,contextIsolation:true,sandbox:true,webSecurity:true}});
  win.webContents.setWindowOpenHandler(()=>({action:'deny'}));win.webContents.on('will-navigate',e=>e.preventDefault());
  handle('studio:init',async()=>({examples:(await fs.readdir(path.join(root,'examples'))).filter(n=>/^[a-zA-Z0-9_-]+\.asm$/.test(n)).sort(),platform:process.platform}));
  handle('studio:example',async name=>{if(typeof name!=='string'||! /^[a-zA-Z0-9_-]+\.asm$/.test(name))throw new Error('无效示例名');return readSource(path.join(root,'examples',name));});
  handle('studio:open',async()=>{const d=await dialog.showOpenDialog(win,{properties:['openFile'],filters:[{name:'Assembly',extensions:['asm','s','txt']}]});return d.canceled?null:readSource(d.filePaths[0]);});
  handle('studio:save',async(source,name)=>{if(typeof source!=='string'||source.length>262144)throw new Error('源码过长');const d=await dialog.showSaveDialog(win,{defaultPath:path.basename(String(name||'program.asm')),filters:[{name:'Assembly',extensions:['asm']}]});if(d.canceled)return null;await fs.writeFile(d.filePath,source,'utf8');return path.basename(d.filePath);});
  handle('studio:build',async(source,segmented,distro)=>{if(typeof distro!=='string'||! /^[a-zA-Z0-9_.-]{1,80}$/.test(distro))throw new Error('无效 WSL 发行版名称');if(engine.distro!==distro){await engine.close();engine=new Engine(root,distro);}return engine.build(source,segmented===true);});
  handle('studio:action',async(name,args)=>engine.action(name,args));
  handle('studio:export',async()=>{const text=await engine.query(['h']);const d=await dialog.showSaveDialog(win,{defaultPath:'x86-trace.txt',filters:[{name:'Trace',extensions:['txt']}]});if(d.canceled)return false;await fs.writeFile(d.filePath,text,'utf8');return true;});
  win.on('close',e=>{if(closing)return;e.preventDefault();if(busy){closeRequested=true;return;}closing=true;engine.close().catch(console.error).finally(()=>win.destroy());});
  win.loadFile(path.join(__dirname,'index.html'));
});
app.on('window-all-closed',()=>app.quit());
