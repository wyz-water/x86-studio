/* UI-only helpers. Never execute or assemble guest code. */
'use strict';
(function (root) {
  const instructions = [
    ['MOV','数据传送','mov ax, 5','复制源操作数到目的操作数；不改变算术标志。'],
    ['ADD / ADC','加法','add ax, bx','ADD 加法；ADC 额外加上 CF。'],
    ['SUB / SBB / CMP','减法与比较','cmp ax, bx','CMP 设置减法标志但不保存结果；SBB 包含借位。'],
    ['INC / DEC / NEG','整数运算','dec cx','INC/DEC 保留 CF；NEG 计算二进制补码。'],
    ['MUL / DIV / IMUL / IDIV','乘除法','mul cx','字乘法结果在 DX:AX；字除法商 AX、余数 DX。'],
    ['AND / OR / XOR / TEST / NOT','逻辑运算','xor ax, ax','TEST 不写回；NOT 按位取反且不修改 FLAGS。'],
    ['SHL / SHR / SAR','移位','shl si, 1','8086 支持立即数 1 或 CL 计数。'],
    ['CBW / CWD','符号扩展','cwd','CBW 从 AL 扩展到 AX；CWD 从 AX 扩展到 DX:AX。'],
    ['JMP / Jcc / LOOP','控制流','jne again','Jcc 判断 FLAGS；LOOP 减少 CX 并按非零跳转。'],
    ['PUSH / POP / PUSHF / POPF','堆栈','push ax','16 位栈使用 SS:SP；PUSH 减 SP，POP 增 SP。'],
    ['CALL / RET','子程序','call task','近 CALL 保存返回 IP，RET 恢复返回 IP。'],
    ['STC / CLC / CMC / CLD / STD','标志位','cld','设置、清除或反转 CF；CLD/STD 控制字符串方向。'],
    ['REP / REPE / REPNE','重复前缀','rep movsb','按 CX 重复字符串指令，比较类还可检查 ZF。'],
    ['MOVSB / MOVSW / CMPSB / CMPSW','字符串','rep movsw','通过 DS:SI 和 ES:DI 访问；DF 控制方向。'],
    ['LODSB / LODSW / STOSB / STOSW / SCASB / SCASW','字符串','lodsb','累加器与字符串内存间传送或比较。'],
    ['INT','软件中断','int 0x21','教学型 BIOS/DOS 服务；例如 AH=01h 输入，02h 输出，4Ch 退出。'],
    ['NOP / HLT','处理器控制','hlt','NOP 不执行有效操作；HLT 停止客体执行。'],
    ['BITS / ORG / DB / DW','伪指令','db 1, 2, 3','支持 bits 16、org 0、字节与字数据；非完整 NASM。']
  ];
  const labs = [
    ['sum.asm','循环求和','入门','AX=000F','观察 CX 递减、条件跳转和栈。',''],
    ['factorial.asm','阶乘与子程序','基础','AX=0078','运行 5!，检查数据段结果。','2100'],
    ['bubble_sort.asm','冒泡排序','综合','01 00 02 00 03 00 04 00 05 00','监视数组首地址，观察相邻元素交换。','0200'],
    ['binary_search.asm','二分查找','综合','AX=0005','在 8 个有序元素中找 21；索引从 0 开始。','0220'],
    ['fibonacci.asm','斐波那契数列','综合','AX=0037','在内存写入前十项，AX 保存下一项 55。','0200'],
    ['gcd.asm','最大公约数','综合','AX=0015','使用 DIV 和余数迭代，计算 gcd(252,105)。','0200'],
    ['reverse_string.asm','字符串反转','综合','EDCBA','交换五个字符并通过 INT 10h 输出。','0200'],
    ['calculator.asm','交互式加法','综合','=15','运行后注入 7+8，再运行；支持 0~9 单位数加法。',''],
    ['dos_greet.asm','虚拟键盘与屏幕','外设','Hello, Student','运行至 WAIT_INPUT，注入 Student，再运行。',''],
    ['segments.asm','分段内存','体系结构','34 12','检查 DS、ES 别名和地址回绕。','0100'],
    ['reverse_demo.asm','逆向执行','调试','34 12 → 00 00','在 20200h 设置监视点，运行再回退。','0200'],
    ['nested_calls.asm','调用栈','调试','AX=0007','单步进入子程序，查看调用栈、步出。','']
  ];
  const mnemonic = new Set(('mov add adc sub sbb cmp inc dec neg mul div imul idiv and or xor test not shl sal shr sar cbw cwd jmp loop call ret push pop pushf popf stc clc cmc cld std rep repe repz repne repnz movsb movsw cmpsb cmpsw lodsb lodsw stosb stosw scasb scasw int nop hlt jo jno jb jc jnae jnb jnc jae je jz jne jnz jbe jna ja jnbe js jns jp jpe jnp jpo jl jnge jge jnl jle jng jg jnle').split(' '));
  const register = /^(?:[abcd][xhl]|[sb]p|[sd]i|[cdes]s|ip|flags)$/i;
  function tokenize(source) {
    const result=[];const pattern= /;[^\n]*|'[^'\n]*'|\b(?:0x[0-9a-f]+|[0-9][0-9a-f]*h|\d+)\b|\b[a-z_][a-z_0-9]*(?=:)|\b[a-z_][a-z_0-9]*\b/gi;
    let end=0;for(const match of source.matchAll(pattern)){
      if(match.index>end)result.push(['',source.slice(end,match.index)]);
      const s=match[0],v=s.toLowerCase();let cls='';
      if(s.startsWith(';'))cls='comment';else if(s.startsWith("'"))cls='number';else if(/^\d/.test(s))cls='number';else if(source[match.index+s.length]===':')cls='label';else if(register.test(v))cls='register';else if(mnemonic.has(v))cls='opcode';else if(['bits','org','db','dw','byte','word','short','near'].includes(v))cls='directive';
      result.push([cls,s]);end=match.index+s.length;
    }if(end<source.length)result.push(['',source.slice(end)]);return result;
  }
  function physicalAddress(segment,offset){
    if(!/^[\da-f]{1,4}$/i.test(segment)||!/^([\da-f]{1,4})$/i.test(offset))return null;
    const sum=parseInt(segment,16)*16+parseInt(offset,16);return {hex:(sum&0xfffff).toString(16).toUpperCase().padStart(5,'0'),wrap:sum>=0x100000};
  }
  function historyStats(history){const counts={};let total=0;for(const m of String(history).matchAll(/^TRACE COUNT=[0-9A-F]+ IP=[0-9A-F]+ OP=([0-9A-F]{2})\b/gm)){counts[m[1]]=(counts[m[1]]||0)+1;total++;}return {total,rows:Object.entries(counts).sort((a,b)=>b[1]-a[1]||a[0].localeCompare(b[0]))};}
  function errorLine(message,source){const m=String(message).match(/Error at line (\d+)/i);const n=Number(m?.[1]);return Number.isInteger(n)&&n>0&&n<=source.split('\n').length?n:null;}
  const helpers={instructions,labs,tokenize,physicalAddress,historyStats,errorLine};
  if(typeof module==='object'&&module.exports)module.exports=helpers;else root.StudioPresentation=helpers;
})(typeof window==='object'?window:globalThis);
