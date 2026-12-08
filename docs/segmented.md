# v0.6.0 — 8086 分段内存与扩展指令

## 1. 逻辑地址与物理地址

真实内存模型不再仅有 64 KiB。`v_memory` 静态分配 1,048,576 字节，每次复位清零，并重新加载最初的客体镜像。宿主指针从不由客体直接控制；所有逻辑地址经 `physical_address` 计算：

```
physical = ((segment << 4) + offset) & 0xFFFFF
```

所有段与偏移都是 16 位。相邻段的基址只差 16 字节，因此同一物理位置可以有多个逻辑地址。例如 `2000:0100` 与 `2001:00F0` 均映射为 `20100h`。`FFFF:0010` 映射为 `00000h`；这是本模型的 20 位地址回绕。word 的两个 byte 分别按 16 位偏移递增和 20 位物理地址映射进行访问，采用小端序。

| 寄存器 | 普通模式初始值 | `--segmented` 初始值 | 默认用途 |
| --- | --- | --- | --- |
| CS | 0000h | 1000h | CS:IP 指令取指 |
| DS | 0000h | 2000h | 普通数据、字符串源 |
| ES | 0000h | 3000h | 字符串目标 |
| SS | 0000h | 4000h | 栈、BP 基址数据 |

`--segmented` 是本教学项目定义的初始化布局，而非真实 8086 复位向量或 DOS 程序加载规范。两种模式都分配完整 1 MiB，并允许客体使用 MOV/POP 修改 DS/ES/SS。CS 在启动及复位时设置，运行时固定。代码加载长度仍限制为 1–32768 字节，取指必须在该段的已加载范围内；所有数据段访问范围由地址掩码限定。未实现远跳转/调用、远返回、INT/IRET 或动态 CS 切换。

```mermaid
flowchart LR
  A[16-bit segment] --> C[Shift left four bits]
  B[16-bit effective offset] --> D[Add]
  C --> D
  D --> E[Mask 20 bits]
  E --> F[1 MiB virtual memory]
```

## 2. 指令与寻址实现

- `decode_modrm` 对直接地址与 BX/SI/DI 等默认选择 DS，包含 BP 的有效地址默认选择 SS。26h、2Eh、36h、3Eh 前缀可覆盖该段选择。每条新指令开始前清空前缀状态；重复前缀最多允许 7 个，作为教学译码的容量限制。
- `mem_read8/16` 与 `mem_write8/16` 共享地址计算，读写仅发生于 `v_memory`。PUSH/POP 与 CALL/RET 使用 SS:SP，不受数据段覆盖影响。`v_code_ptr` 在复位时设置为初始 CS 的基址；取指、反汇编、历史及 NEXT 共用该代码基址。
- `m` 查看 DS:offset（TUI 连续监视 32 字节），`w` 查看物理地址起始的 16 字节。`w` 使用五位十六进制输入，例如 `20100`；不修改客体内存。断点和 `u` 仍使用 CS 内 16 位偏移。
- 执行历史新增 48–55、56–63 两个区域，保存四个段寄存器前后值；不扩大原 64 字节记录。`h` 输出段寄存器变化；TUI 顶部显示段状态。

## 3. 新增指令语义

| 类别 | 指令 | 教学实现 |
| --- | --- | --- |
| 段寄存器 | MOV r/m16,Sreg；MOV Sreg,r/m16；PUSH/POP Sreg | 8C/8E 与专用栈 opcode，拒绝写入 CS 的 MOV 与 POP CS |
| 有符号运算 | IMUL、IDIV | F6/F7 /5、/7，隐式 AL/AX/DX；商超范围或除零时报告 FAULT，不让宿主除法异常终止模拟器 |
| 符号扩展 | CBW、CWD | AL→AX、AX→DX:AX |
| 移位 | SHL(SAL)、SHR、SAR | D0–D3，8/16 位 r/m，次数为 1 或 CL |
| 控制标志 | PUSHF、POPF、CLC、STC、CMC、CLD、STD | CF 和 DF 操作；栈读写 FLAGS；TF/IF 只存储，不产生中断 |
| 字符串 | MOVSB/W、CMPSB/W、STOSB/W、LODSB/W、SCASB/W | 源 DS:SI（可覆盖），目的 ES:DI；DF=1 向低地址，DF=0 向高地址 |
| 重复 | REP、REPE、REPNE | CX 为循环计数，CX=0 不访问内存；比较与扫描指令按 ZF 提前结束 |

IMUL 检查完整乘积是否等于低半部分的符号扩展，据此设 CF/OF，其余未定义标志保留。IDIV 将被除数和除数扩展至宿主 64 位再相除，检查商范围（byte -128..127，word -32768..32767）才写回客体寄存器。DIV/IDIV 的未定义标志保留。

SHL/SHR/SAR 按单步位移循环，使用完整 8 位 CL，不采用现代 x86 的 5 位次数掩码。次数 0 不改变操作数和标志；次数非零更新 CF/PF/ZF/SF；次数 1 更新 OF；次数大于 1 时保留原 OF，AF 保留，超位宽 CF 使用逐位循环得到的确定值。未定义标志的具体值是本项目约定，不保证与所有真实处理器一致。

REP 完整重复在一次 `cpu_step` 内完成，最多 65535 次，COUNT 增加 1，调试器记录整条指令前后值。尚不提供重复中间的断点或中断，也不模拟精确硬件时序。PUSHF/POPF 保留模型支持的标志位，未实现真实 8086 的全部保留位细节。

## 4. 自研汇编器示例

```asm
bits 16
mov ax,0x1234
mov [0x0100],ax
mov ax,0x2001
mov es,ax
mov dx,[es:0x00f0]
hlt
```

`--segmented` 下，DS:0100 与 ES:00F0 是同一个物理地址，DX 得到 1234h。

```asm
bits 16
mov word [0x0100],0x4241
mov word [0x0102],0x4443
mov si,0x0100
mov di,0x0200
mov cx,4
cld
rep movsb
hlt
```

默认 DS=2000h、ES=3000h（分段启动）时，将 ABCD 从物理 20100h 复制至 30200h。可用 `es rep movsw` 对隐式源段覆盖；字符串目标仍为 ES:DI。`repe cmpsb` 在不相等或 CX 为零时结束，`repne scasb` 在相等或 CX 为零时结束。

## 5. 答辩运行方式

```bash
make clean && make test
./build/x86asm examples/segments.asm build/segments.bin
./build/x86studio --tui --segmented build/segments.bin
```

输入 `r`，预期 AX=CDAB、DX=1234、BX=BEEF、DS=FFFF。用 `w` 查询 `20100`、`41000`、`FFFFF`（每项回车），预期分别见 `34 12`、`EF BE`、`AB CD`。`h` 查看 DS/ES 变化，`t` 返回仪表盘。

字符串实验：`./build/x86studio --tui --segmented build/self/strings.bin`，输入 `r` 后检查 CX=0001、DI=0203、ZF=1；`w` 查询 `30200` 见 `41 42 43 44`。

栈实验：`./build/x86studio --segmented build/self/segstack.bin`，运行后 AX=000E、BX=0007、SP=FFFE；SS:FFFC（物理 4FFFCh）可看到压入的 7。

有符号运算实验：`./build/x86studio build/self/signed.bin`，运行后 SI=FFFE（-2 的余数）、DX=FF88（-120）、BX=4000、AX=0000。

## 6. 验证与下一阶段

`tests/segmented.sh` 共 41 组；覆盖独立汇编与自研汇编的四个示例、固定机器码、段别名和地址边界、段前缀、栈与重置、非法指令、符号算术、移位、字符串和 TUI。既有冒烟、23 组扩展、37 组汇编器、13 组调试器及 10 组 TUI 测试继续执行。

当前交付环境通过临时 GNU assembler Intel 语法等价转换完成六套测试；请在 WSL 使用 NASM 原生构建复验。运行时代码均为 NASM 汇编，不依赖转换脚本。未来 v0.7.0 将增加教学型中断服务和虚拟设备；本版本没有实现真实 BIOS/DOS 服务。

参考：[Intel 指令集手册](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html)、[NASM 文档](https://www.nasm.us/doc/)。
