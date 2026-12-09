'use strict';
// Build a portable Windows directory from the installed Electron runtime.
// It bundles source, not a fake precompiled Windows-native assembly engine.
const fs=require('node:fs');const path=require('node:path');
const app=__dirname, root=path.resolve(app,'..');
function packageLayout(runtime, dest, sourceRoot=root){
  const desktop=path.join(sourceRoot,'desktop');
  if(!fs.existsSync(path.join(runtime,'electron.exe')))throw new Error('Electron Windows runtime not found.');
  if(fs.existsSync(dest))throw new Error('Destination already exists; move or rename it first: '+dest);
  fs.cpSync(runtime,dest,{recursive:true});
  fs.renameSync(path.join(dest,'electron.exe'),path.join(dest,'x86 Studio.exe'));
  const resources=path.join(dest,'resources');fs.mkdirSync(resources,{recursive:true});
  fs.rmSync(path.join(resources,'default_app.asar'),{force:true});
  const bundle=path.join(resources,'app');fs.mkdirSync(bundle,{recursive:true});
  for(const name of ['main.js','preload.js','bridge.cjs','index.html','style.css','renderer.js','presentation.js','package.json','assets'])fs.cpSync(path.join(desktop,name),path.join(bundle,name),{recursive:true});
  const engine=path.join(dest,'engine');fs.mkdirSync(engine,{recursive:true});
  for(const name of ['src','examples','Makefile','tests','docs','README.md','CHANGELOG.md'])fs.cpSync(path.join(sourceRoot,name),path.join(engine,name),{recursive:true});
  fs.writeFileSync(path.join(dest,'START-HERE.txt'),'x86 Studio 1.0.0\r\nRun x86 Studio.exe from this writable folder. Keep the entire folder together.\r\nRequires Windows x64, WSL2 Ubuntu-22.04 (or enter your distribution), NASM, binutils and make. First launch compiles the included engine. No HTTP server or Node.js installation is needed to run this packaged folder.\r\nDo not extract to Program Files: the engine builds inside this folder. See engine/docs/desktop.md.\r\n');
}
if(require.main===module){try{
  if(process.platform!=='win32'||process.arch!=='x64')throw new Error('请在 Windows x64 的 CMD 中执行 npm run pack:win。');
  const exe=require('electron');const runtime=path.dirname(exe);const dest=path.join(app,'dist','x86-studio-win-x64');
  fs.mkdirSync(path.dirname(dest),{recursive:true});if(fs.existsSync(dest))throw new Error('已有打包结果，请先移走 '+dest);
  const stage=fs.mkdtempSync(path.join(path.dirname(dest),'.pack-'));try{const child=path.join(stage,'output');packageLayout(runtime,child);fs.renameSync(child,dest);}finally{fs.rmSync(stage,{recursive:true,force:true});}
  console.log('Portable package: '+dest+'\\x86 Studio.exe');
}catch(error){console.error(error.message);process.exitCode=1;}}
module.exports={packageLayout};
