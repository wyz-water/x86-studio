'use strict';
const $=id=>document.getElementById(id);
const api=window.studio;
const order=['AX','BX','CX','DX','SP','BP','SI','DI','CS','DS','SS','ES','IP','FLAGS'];
const flagBits={CF:0,PF:2,AF:4,ZF:6,SF:7,DF:10,OF:11};
let state=null,busy=false,segmented=true,dirty=true,modified=false,file='untitled.asm',selected='',activeTab='log',lines=[];
const text=(id,value)=>{$(id).textContent=value;};
const fmt=(n,w)=>n.toString(16).toUpperCase().padStart(w,'0');
function el(tag,cls,value){const e=document.createElement(tag);if(cls)e.className=cls;if(value!==undefined)e.textContent=value;return e;}
function log(message){if(!message)return;lines.push(message);let all=lines.join('\n');if(all.length>50000){lines=[all.slice(-40000)];all=lines[0];}text('log',all);$('log').scrollTop=$('log').scrollHeight;}
function switchTab(tab){activeTab=tab;for(const id of ['log','history','frames'])$(id).hidden=id!==tab;document.querySelectorAll('[data-tab]').forEach(e=>e.classList.toggle('selected',e.dataset.tab===tab));}
function syncControls(){
  const ready=!!state&&!dirty;
  document.querySelectorAll('button').forEach(b=>{
    if(b.closest('dialog')||b.dataset.tab)return;
    const edit=b.dataset.action||b.dataset.reg||b.dataset.mem||b.dataset.bp||['watch','prevMem','nextMem','export'].includes(b.id)||b.closest('#commandForm,#memoryForm,#keyForm');
    b.disabled=busy||(!!edit&&!ready)||(b.dataset.reg==='CS');
  });
  for(const id of ['source','distro','command','address','keyText'])$(id).disabled=busy;
  text('dirty',dirty?'源码未加载':modified?'已加载 · 未保存':'已加载');
  $('dirty').classList.toggle('stale',dirty);
  $('connectionDot').classList.toggle('online',!!state);$('footerDot').classList.toggle('online',!!state);
  text('connection',busy?'处理中…':state?'本地核心已连接':'未连接');
  text('footerStatus',busy?'正在处理本地进程…':dirty?'请先汇编加载':state?'核心就绪 · '+state.status:'等待连接');
}
function updateLines(){const n=$('source').value.split('\n').length;text('numbers',Array.from({length:n},(_,i)=>i+1).join('\n'));text('linecount',`${n} 行`);$('numbers').scrollTop=$('source').scrollTop;}
function setSource(source,name){$('source').value=source;file=name;text('filename',name);selected=name;dirty=true;modified=false;updateLines();document.querySelectorAll('[data-example]').forEach(b=>b.classList.toggle('active',b.dataset.example===name));syncControls();}
function confirmDiscard(){return !modified||window.confirm('当前源码尚未保存，确定放弃编辑内容？');}
function render(next){
  const before=state;state=next;const r=next.registers;
  text('status',next.pause?(next.pause.startsWith('WATCHPOINT')?'WATCHPOINT':next.pause.startsWith('BREAKPOINT')?'BREAKPOINT':next.status):next.status);$('status').className='status'+(next.status==='FAULT'?' error':next.status==='WAIT_INPUT'||next.pause?' warn':'');
  text('csip',`${r.CS||'0000'}:${r.IP}`);text('count',parseInt(r.COUNT,16).toLocaleString('en-US'));text('flagValue',r.FLAGS);$('pause').hidden=!(next.pause||next.status==='FAULT'||next.status==='WAIT_INPUT'||next.exitCode!==null);text('pause',next.pause||next.detail||(next.exitCode!==null?'GUEST EXIT CODE='+next.exitCode:''));
  $('registers').replaceChildren();for(const reg of order){const button=el('button','reg'+(before&&before.registers[reg]!==r[reg]?' changed':''));button.dataset.reg=reg;button.title=reg==='CS'?'CS 只读':`编辑 ${reg}`;button.append(el('span','',reg),el('strong','',r[reg]||'----'));button.addEventListener('click',()=>edit({register:reg,value:r[reg]},'editRegister'));$('registers').append(button);}
  const flags=parseInt(r.FLAGS,16);$('flags').replaceChildren(...Object.entries(flagBits).map(([name,bit])=>{const on=(flags>>bit)&1;const d=el('div','flag'+(on?' on':''),name);d.append(el('strong','',String(on)));return d;}));
  const table=$('instructions');table.replaceChildren();for(const ins of next.customDisassembly||next.instructions){const tr=el('tr',ins.address===r.IP&&next.status!=='HALTED'?'current':'');const td=el('td');const set=next.breakpoints.includes(ins.address);const b=el('button','bp'+(set?' set':''),set?'●':'○');b.dataset.bp=ins.address;b.title=`切换 ${ins.address} 断点`;b.addEventListener('click',()=>action('breakpoint',{address:ins.address}));td.append(b);tr.append(td,el('td','',ins.address),el('td','',ins.bytes),el('td','',ins.instruction));table.append(tr);}
  const current=table.querySelector('.current');if(current){const scroller=table.closest('.disasm-scroll');const r=current.getBoundingClientRect(),v=scroller.getBoundingClientRect();if(r.bottom>v.bottom)scroller.scrollTop+=r.bottom-v.bottom+4;else if(r.top<v.top+24)scroller.scrollTop-=v.top+24-r.top;}
  if(!table.children.length){const td=el('td','empty','当前地址无可反汇编的指令');td.colSpan=4;const tr=el('tr');tr.append(td);table.append(tr);}
  if(next.assembly!==undefined){text('machine',next.assembly);text('bytecount',next.byteCount+' BYTES');}
  $('address').value=next.memory.address;const start=parseInt(next.memory.address,16);$('memory').replaceChildren();next.memory.bytes.forEach((byte,i)=>{const address=fmt((start+i)&0xfffff,5);const b=el('button','mem'+(byte==='00'?' zero':'')+(address===next.watch?' watch':''),byte);b.dataset.mem=address;b.title=`${address}h · 点击编辑`;b.addEventListener('click',()=>edit({address,value:byte},'editMemory'));$('memory').append(b);});text('watchState',next.watch?`监视 ${next.watch}h`:'未设监视点');
  text('screen',next.video.text||'（空白屏幕）');text('cursor','光标 '+next.video.cursor);text('keys','FIFO '+next.video.keys);text('history',next.history);text('frames',next.frames);
  syncControls();
}
async function perform(fn){if(busy)return;busy=true;syncControls();try{await fn();}catch(e){log('[错误] '+String(e.message||e));switchTab('log');if(/未连接|核心已退出|超时|完整状态/.test(String(e))) {state=null;dirty=true;}}finally{busy=false;syncControls();}}
async function build(){return perform(async()=>{switchTab('log');log(`[BUILD] ${file} → 自研 x86asm → 虚拟 CPU`);const old=state;try{const next=await api.build($('source').value,segmented,$('distro').value);state=null;dirty=false;render(next);log(`[OK] ${next.message}\n[LOAD] ${next.byteCount} 字节，${next.registers.CS}:${next.registers.IP}`);}catch(e){dirty=true;state=old;throw e;}});}
async function action(name,args={}){if(!state||dirty){log('[提示] 请先汇编加载当前源码。');return;}return perform(async()=>{const next=await api.action(name,args);render(next);log(`x86> ${name}${Object.values(args).length?' '+Object.values(args).join(' '):''}\n${next.message}`);if(name==='history')switchTab('history');else if(name==='frames')switchTab('frames');else if(name==='teach'||name==='help')switchTab('log');});}
async function edit(info,name){if(busy||dirty||!state)return;const dlg=$('editDialog');text('editTitle',info.register?`编辑 ${info.register}`:`编辑物理地址 ${info.address}h`);$('editValue').value=info.value;$('editValue').maxLength=info.register?4:2;dlg.returnValue='cancel';dlg.showModal();const result=await new Promise(resolve=>dlg.addEventListener('close',()=>resolve(dlg.returnValue),{once:true}));if(result==='ok')action(name,{...info,value:$('editValue').value});}
function parseCommand(command){const [c,...rest]=command.trim().split(/\s+/);const tail=command.trimStart().slice(c?.length||0).replace(/^ /,'');const simple={s:'step',r:'run',z:'reverse',x:'reset',n:'over',g:'out','?':'teach','!':'help',l:'breakpoints',c:'clearBreakpoints',a:'clearWatch',h:'history',j:'frames',v:'video',p:'refresh'};if(Object.hasOwn(simple,c)&&!rest.length)return [simple[c],{}];if(c==='k')return ['key',{text:tail}];if(['b','y','w','m','u'].includes(c)&&rest.length===1)return [{b:'breakpoint',y:'watch',w:'readMemory',m:'readSegment',u:'disassemble'}[c],{address:rest[0]}];if(c==='d'&&!rest.length)return ['disassemble',{address:state?.registers.IP||'0000'}];if(c==='e'&&rest.length===2){const names={0:'AX',1:'CX',2:'DX',3:'BX',4:'SP',5:'BP',6:'SI',7:'DI',8:'ES',9:'SS',A:'DS',B:'IP',C:'FLAGS'};return ['editRegister',{register:names[rest[0].toUpperCase()]||rest[0].toUpperCase(),value:rest[1]}];}if(c==='f'&&rest.length===2)return ['editMemory',{address:rest[0],value:rest[1]}];throw new Error('命令格式：s/r/z/x/n/g/?/!，b 0006，w 20200，m 0200，y 20200，e AX 1234，f 20200 FF，k Student，h/j/v/l/c/a/u 0000。');}
$('source').addEventListener('input',()=>{dirty=true;modified=true;updateLines();syncControls();});$('source').addEventListener('scroll',()=>{$('numbers').scrollTop=$('source').scrollTop;});$('distro').addEventListener('input',()=>{dirty=true;syncControls();});
$('new').addEventListener('click',()=>{if(confirmDiscard())setSource('bits 16\n\nmov ax, 5\nmov bx, 3\nadd ax, bx\nhlt\n','untitled.asm');});
$('open').addEventListener('click',()=>{if(confirmDiscard())perform(async()=>{const data=await api.open();if(data)setSource(data.source,data.name);});});
$('save').addEventListener('click',()=>perform(async()=>{const name=await api.save($('source').value,file);if(name){file=name;modified=false;text('filename',name);log('[FILE] 已保存 '+name);}}));
$('mode').addEventListener('click',()=>{segmented=!segmented;dirty=true;text('mode',segmented?'分段模式':'兼容模式');$('mode').setAttribute('aria-pressed',String(segmented));syncControls();});
$('build').addEventListener('click',build);document.querySelectorAll('[data-action]').forEach(b=>b.addEventListener('click',()=>action(b.dataset.action)));document.querySelectorAll('[data-tab]').forEach(b=>b.addEventListener('click',()=>switchTab(b.dataset.tab)));
$('memoryForm').addEventListener('submit',e=>{e.preventDefault();action('readMemory',{address:$('address').value});});$('watch').addEventListener('click',()=>action('watch',{address:$('address').value}));for(const [id,delta] of [['prevMem',-16],['nextMem',16]])$(id).addEventListener('click',()=>action('readMemory',{address:fmt((parseInt(state.memory.address,16)+delta)&0xfffff,5)}));
$('keyForm').addEventListener('submit',e=>{e.preventDefault();const key=$('keyText').value;action('key',{text:key});$('keyText').value='';});$('commandForm').addEventListener('submit',e=>{e.preventDefault();try{const [name,args]=parseCommand($('command').value);$('command').value='';action(name,args);}catch(e){log('[提示] '+e.message);switchTab('log');}});$('export').addEventListener('click',()=>perform(async()=>{if(await api.exportTrace())log('[FILE] 历史导出成功');}));
window.addEventListener('keydown',e=>{if($('editDialog').open||busy)return;const key=e.key;if((e.ctrlKey||e.metaKey)&&key.toLowerCase()==='b'){e.preventDefault();build();}else if(['F5','F7','F8'].includes(key)){e.preventDefault();action({F5:'run',F7:'step',F8:'reverse'}[key]);}});
(async()=>{if(!api){text('log','此页面必须通过 Electron 启动（npm start），普通浏览器无法连接本地汇编进程。');syncControls();return;}await perform(async()=>{const info=await api.init();if(info.platform==='linux')$('distro').title='Linux 原生模式，不使用 WSL';for(const name of info.examples){const b=el('button','',name);b.dataset.example=name;b.addEventListener('click',()=>{if(confirmDiscard())perform(async()=>{const data=await api.example(name);setSource(data.source,data.name);});});$('examples').append(b);}const first=await api.example('sum.asm');setSource(first.source,first.name);});if($('source').value)await build();})();
