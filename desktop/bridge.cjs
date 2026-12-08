'use strict';
// No HTTP, shell interpolation, or guest CPU implementation. Only local process I/O.
const {spawn, execFile} = require('node:child_process');
const {promisify} = require('node:util');
const fs = require('node:fs/promises');
const path = require('node:path');
const runFile = promisify(execFile);
const MARK = '\x1eX86-READY\x1f';
const TIMEOUT = 120000;
const MAX_OUTPUT = 1024 * 1024;
const regs = ['AX','BX','CX','DX','SP','BP','SI','DI','CS','DS','SS','ES','IP','FLAGS','COUNT','AL','AH','BL','BH','CL','CH','DL','DH'];
const regIndex = {AX:'0',CX:'1',DX:'2',BX:'3',SP:'4',BP:'5',SI:'6',DI:'7',ES:'8',SS:'9',DS:'A',IP:'B',FLAGS:'C'};
function invocation(root, distro, program, args, platform=process.platform) {
  if (platform === 'win32') return ['wsl.exe', ['-d',distro,'--cd',root,'--exec',program,...args]];
  if (platform === 'linux') return [program,args];
  throw new Error('仅支持 Windows + WSL2 或 Linux x86-64。');
}
function hex(s,n) {
  if (typeof s !== 'string' || !new RegExp(`^[0-9a-fA-F]{1,${n}}$`).test(s.trim())) throw new Error(`请输入 1～${n} 位十六进制数（不带 0x）。`);
  return s.trim().toUpperCase().padStart(n,'0');
}
function parseState(text) {
  const status = text.match(/^STATUS=(READY|HALTED|FAULT|WAIT_INPUT)([^\n]*)/m);
  if (!status) throw new Error('未收到汇编核心的完整状态。请重新连接。');
  const values = {};
  for (const r of regs) {const m = text.match(new RegExp(`(?:^|\\s)${r}=([0-9A-F]{2,8})(?=\\s|$)`,'m')); if(m) values[r]=m[1];}
  if (!values.IP || !values.AX || !values.COUNT) throw new Error('寄存器输出格式不完整。');
  return {status:status[1],detail:status[2].trim(),registers:values,stack:text.match(/STACK\[SP\]=([0-9A-F]+)/)?.[1]||'',exitCode:text.match(/GUEST EXIT CODE=([0-9A-F]+)/)?.[1]??null};
}
function parseDisassembly(text) {
  return [...text.matchAll(/(?:^|: )([0-9A-F]{4}): ([0-9A-F ]+) \| ([^\r\n]+)/gm)].map(m=>({address:m[1],bytes:m[2].trim(),instruction:m[3].trim()}));
}
function parseVideo(text) {
  const match = text.match(/--- VIRTUAL DISPLAY \(80x25, page 0\) ---\n([\s\S]*?)\n--- END DISPLAY ---\nCURSOR row\/col\(hex\)=([0-9A-F]{2})\/([0-9A-F]{2})  KEY FIFO=([0-9A-F]{4})/);
  if (!match) return {text:'',cursor:'—',keys:'—'};
  return {text:match[1]==='(blank)'?'':match[1],cursor:`${match[2]}/${match[3]}`,keys:match[4]};
}
function commandLines(name,args={}) {
  switch(name) {
    case 'run':return ['r'];case 'step':return ['s'];case 'reverse':return ['z'];case 'reset':return ['x'];case 'over':return ['n'];case 'out':return ['g'];case 'teach':return ['?'];
    case 'breakpoint':return ['b',hex(args.address,4)];case 'clearBreakpoints':return ['c'];case 'watch':return ['y',hex(args.address,5)];case 'clearWatch':return ['a'];
    case 'key':if(typeof args.text!=='string'||! /^[\x20-\x7e]{0,254}$/.test(args.text)) throw new Error('虚拟键盘仅接受最多 254 个 ASCII 字符。');return ['k',args.text];
    case 'editRegister':if(!Object.hasOwn(regIndex,args.register)) throw new Error('该寄存器不可编辑。');return ['e',regIndex[args.register],hex(args.value,4)];
    case 'editMemory':return ['f',hex(args.address,5),hex(args.value,2)];
    case 'readMemory':return ['w',hex(args.address,5)];case 'readSegment':return ['m',hex(args.address,4)];case 'disassemble':return ['u',hex(args.address,4)];
    case 'history':return ['h'];case 'frames':return ['j'];case 'video':return ['v'];case 'breakpoints':return ['l'];case 'help':return ['!'];case 'refresh':return ['p'];
    default:throw new Error('不支持的命令。');
  }
}
class Session {
  constructor(root,distro,filename,segmented=true) {
    this.root=root;this.buffer='';this.pending=null;this.dead=false;this.stderr='';
    const [cmd,args]=invocation(root,distro,'./build/x86studio',['--desktop-bridge',...(segmented?['--segmented']:[]),filename]);
    this.child=spawn(cmd,args,{cwd:root,windowsHide:true,stdio:['pipe','pipe','pipe']});
    this.child.stdout.setEncoding('utf8');this.child.stderr.setEncoding('utf8');
    this.child.stdout.on('data',s=>{this.buffer+=s.replace(/\r/g,'');if(this.buffer.length>MAX_OUTPUT){this.fail(new Error('核心输出超过限制。'));this.child.kill();return;}this.drain();});
    this.child.stderr.on('data',s=>{this.stderr=(this.stderr+s).slice(-8192);});
    this.child.stdin.on('error',e=>this.fail(e));
    this.child.on('error',e=>this.fail(e));
    this.closed=new Promise(resolve=>this.child.on('close',(code)=>{this.dead=true;this.fail(new Error(`汇编核心已退出 (${code ?? 'signal'})。${this.stderr}`));resolve();}));
  }
  drain(){const i=this.buffer.indexOf(MARK);if(i<0||!this.pending)return;const p=this.pending;this.pending=null;clearTimeout(p.timer);const out=this.buffer.slice(0,i).replace(/x86> $/,'');this.buffer=this.buffer.slice(i+MARK.length);p.resolve(out);}
  fail(e){this.dead=true;if(this.pending){const p=this.pending;this.pending=null;clearTimeout(p.timer);p.reject(e);}}
  wait(lines){if(this.dead)return Promise.reject(new Error('汇编核心未连接。'+this.stderr));if(this.pending)return Promise.reject(new Error('上一条命令尚未结束。'));return new Promise((resolve,reject)=>{this.pending={resolve,reject,timer:setTimeout(()=>{this.fail(new Error('等待汇编核心超时；请重新连接（确认已重新 make）。'));this.child.kill();},TIMEOUT)};if(lines)this.child.stdin.write(lines.join('\n')+'\n','ascii');this.drain();});}
  async close(){if(!this.dead){this.child.stdin.end('q\n');const kill=setTimeout(()=>this.child.kill(),1500);await this.closed;clearTimeout(kill);}else if(this.child.exitCode===null){this.child.kill();await this.closed;}}
}
class Engine {
  constructor(root,distro='Ubuntu-22.04'){this.root=root;this.distro=distro;this.session=null;this.dir=null;this.watch=null;this.pause='';this.memory='20000';this.prepared=false;}
  async exec(program,args){const [cmd,a]=invocation(this.root,this.distro,program,args);try{return await runFile(cmd,a,{cwd:this.root,windowsHide:true,encoding:'utf8',timeout:TIMEOUT,maxBuffer:MAX_OUTPUT});}catch(e){throw new Error([e.stdout,e.stderr,e.message].filter(Boolean).join('\n').slice(0,12000));}}
  async prepare(){if(this.prepared)return;await this.exec('make',['build/x86studio','build/x86asm']);this.prepared=true;}
  async build(source,segmented=true){
    if(typeof source!=='string'||source.length>262144||! /^[\x09\x0a\x0d\x20-\x7e]*$/.test(source))throw new Error('源码必须是 ASCII 文本（最多 256 KiB）；中文注释暂不受核心支持。');
    await this.prepare();
    const dir=await fs.mkdtemp(path.join(this.root,'build','desktop-'));
    const rel='build/'+path.basename(dir);let bytes,output;
    try{await fs.writeFile(path.join(dir,'source.asm'),source.replace(/\r\n?/g,'\n'),'ascii');output=await this.exec('./build/x86asm',[rel+'/source.asm',rel+'/guest.bin']);bytes=await fs.readFile(path.join(dir,'guest.bin'));}catch(e){await fs.rm(dir,{recursive:true,force:true});throw e;}
    // Preserve the previous debugger on assembly failure. Replace only a valid guest.
    await this.close();this.dir=dir;this.watch=null;this.pause='';this.memory=segmented?'20000':'00000';
    try{this.session=new Session(this.root,this.distro,rel+'/guest.bin',segmented);await this.session.wait();const state=await this.snapshot();return {...state,assembly:bytes.toString('hex').match(/../g).join(' ').toUpperCase(),byteCount:bytes.length,message:output.stdout.trim()};}catch(e){await this.close();throw e;}
  }
  async query(lines){if(!this.session||this.session.dead)throw new Error('尚未连接汇编核心，请先汇编加载。');return this.session.wait(lines);}
  async snapshot(){
    const state=parseState(await this.query(['p']));
    let instructions=parseDisassembly(await this.query(['u','0000']));
    if(state.status!=='HALTED'&&!instructions.some(i=>i.address===state.registers.IP))instructions=parseDisassembly(await this.query(['d']));
    const memoryRaw=await this.query(['w',this.memory]);
    const mem=memoryRaw.match(/PHYS\[([0-9A-F]{5})\]: ([0-9A-F ]+)/);
    const history=(await this.query(['h'])).trim();const frames=(await this.query(['j'])).trim();const video=parseVideo(await this.query(['v']));
    const bp=(await this.query(['l'])).trim();
    return {...state,instructions,memory:{address:mem?.[1]||this.memory,bytes:mem?.[2].trim().split(/\s+/)||[]},history,frames,video,breakpoints:[...bp.matchAll(/^\s+([0-9A-F]{4})\s*$/gm)].map(m=>m[1]),watch:this.watch,pause:this.pause};
  }
  async action(name,args={}){
    const lines=commandLines(name,args);const raw=await this.query(lines);
    if(['run','step','over','out','reverse','reset','teach'].includes(name))this.pause=raw.match(/(?:BREAKPOINT HIT[^\n]*|WATCHPOINT HIT[^\n]*|Run budget reached[^\n]*)/)?.[0]||'';
    if(name==='readMemory')this.memory=lines[1];
    if(name==='watch'&&raw.includes('Watchpoint set at'))this.watch=lines[1];
    if(name==='clearWatch')this.watch=null;
    const state=await this.snapshot();return {...state,message:raw.trim(),customDisassembly:name==='disassemble'?parseDisassembly(raw):null};
  }
  async close(){if(this.session){await this.session.close();this.session=null;}if(this.dir){await fs.rm(this.dir,{recursive:true,force:true});this.dir=null;}}
}
module.exports={Engine,Session,commandLines,parseState,parseDisassembly,parseVideo,invocation};
