# x86 Studio

**基于 x86 汇编语言的虚拟处理器与可视化调试系统**

> 汇编语言课程设计 · v1.0.0 正式交付版（兼容核心 v0.9.0）

x86 Studio 使用纯 NASM x86-64 汇编实现一个教学用的 8086 指令级模拟器、共享的两遍扫描汇编器 `x86asm` 和一体化源码编辑/构建/调试环境，并提供机器码反汇编、客体断点、执行历史及彩色 ANSI 终端仪表盘、教学型 BIOS/DOS 中断与虚拟外设。宿主为 x86-64 Linux（或 Windows WSL2）。客体机器码由模拟器逐条取指、译码和执行，不作为宿主本机代码运行。

## v1.0.0 快速入口

**Windows 已有 v0.10.0 环境：** 覆盖新版文件后，退出旧程序并双击 `launch-desktop.vbs`（免命令行窗口）。双击 `create-desktop-shortcut.vbs` 创建带专属图标的桌面快捷方式。初次安装仍使用 `launch-desktop.cmd` 下载 Electron；不需要 HTTP 后端或数据库。

**便携 EXE：** 在 Windows x64 双击 `package-win.cmd`，生成 `desktop/dist/x86-studio-win-x64/x86 Studio.exe`。应保留整个目录，不可只复制 EXE。便携版包含 Electron 运行时和汇编源码；运行时仍需要已经配置好的 WSL2、NASM、binutils、make，首次启动自动构建核心。请放在可写的 Windows 磁盘目录，勿放 Program Files。本发布包只包含源码和打包脚本，不包含已构建的 Windows EXE。

**正式版新增：** 21 个外部示例（其中 12 个精选实验卡片，纯汇编 CLI 内置清单仍为 13 个）、语法高亮、自动缩进与错误行定位、指令手册、实时段寄存器内存地图、物理地址计算、最近 32 次历史的 opcode 统计、专属图标。所有客体执行和调试仍由原 NASM 核心完成。核心版本标识仍为 v0.9.0，产品版本为 v1.0.0。

- [完整桌面操作与打包说明](docs/desktop.md)
- [综合实验及预期结果](docs/labs.md)
- [最终验收与答辩演示流程](docs/defense.md)
- [底层架构说明](docs/architecture.md)

**最终验证命令（WSL）：**

```bash
make clean && make test
node --test desktop/bridge.test.cjs desktop/release.test.cjs
```

如果 WSL 没有 Node，可在 Windows 项目 `desktop` 目录用 `npm test` 验证桥接。当前交付环境用临时 GNU 汇编等价转换构建，原九套测试及 20 组新实验测试、12 组 Node 测试通过，Chromium 内存页面连接真实核心的交互测试通过。原始 NASM 以及 Windows Electron/EXE、VBScript 和原生文件对话框仍需在目标电脑验收。旧版本说明保留为开发历史。

## 快速开始

```bash
sudo apt update
sudo apt install nasm binutils make gdb git util-linux
make
./build/x86studio --ide --tui --segmented
```

VS Code 可安装微软 WSL 扩展，在 WSL 环境打开本项目并使用内置终端运行这些命令。`make` 会构建 `build/x86studio`（虚拟 CPU）和 `build/x86asm`（自研汇编器）两个 ELF64 宿主程序，并保留用 NASM 构建的 `build/examples/` 客体示例作为独立对照。`make self-examples` 则用自研汇编器生成 `build/self/` 下的示例机器码。纯汇编核心不依赖 C、Python 或 JavaScript 运行库；可选桌面客户端使用 Electron。Makefile、Shell 测试和 CI 只参与构建验证。

## v0.9.0：高级调试与逆向执行

新增 `advanced.asm`，在调试器中输入 `!` 查看全部高级命令。`z` 撤销最近一次执行尝试，32槽环形快照同时恢复 CPU、1 MiB 客体物理内存、虚拟屏幕、键盘队列、退出状态及调用栈。`y/a` 设置或清除一个物理字节值变化监视点，`e/f` 编辑寄存器及物理字节，`n/g` Step Over/Out，`j` 查看近调用栈，`o` 导出最多32条现存历史，`?` 展示真实指令级教学执行过程。

```bash
make clean && make test
./build/x86studio --tui --segmented build/self/reverse_demo.bin
```

输入 `y`、`20200`、`t`、`r`：监视点在内存写入后暂停，物理地址20200h从00变为34；按 `z` 恢复写入前状态，再 `r` 重放。`a` 清除监视点；`r` 运行至停止，`v` 查看虚拟屏幕。`examples/nested_calls.asm` 演示多层 CALL/RET。两个新文件是外部示例，IDE 内置清单仍为13项。IDE 测试已修复用户自建示例导致编号错位的问题。

逆向执行为有界完整状态快照（约32.25 MiB BSS），成功编辑、键盘注入、复位或加载新程序建立回滚边界；不回滚宿主文件或编辑器操作。监视点只检测执行前后净字节值变化。调用栈只跟踪受支持的近 CALL/RET（64帧）；教学过程不是硬件周期仿真。详见 [高级调试器设计与答辩演示](docs/advanced.md)。

## v0.8.0：一体化汇编 IDE

无需退出调试器或手动调用 `x86asm`，即可在纯汇编软件内部完成源码编辑、汇编、机器码预览与导出、加载、运行和调试。

```bash
./build/x86studio --ide --tui --segmented
```

输入 `a`，粘贴如下示例（`.end` 是编辑器结束命令）：

```text
bits 16
mov ax,5
mov bx,3
add ax,bx
hlt
.end
```

依次输入 `b`（汇编）、`m`（机器码）、`g`（加载并调试），进入仪表盘后输入 `r`，结果 AX=0008h。调试器输入 `i` 回到源代码工作区；输入 `f` 选择 13 个内置示例；`s` 保存源码，`z` 导出完整机器码。IDE 中 `q` 返回调试器，调试器中 `q` 退出（未保存源码需确认）。

共享的 `assemble_buffer` API 直接调用原来的两遍扫描编码器，汇编错误返回行号和诊断而非退出进程；成功加载新程序会重置 CPU、断点、历史、外设和内存监视。编辑与客体执行相互独立。编辑器为行式菜单，不是全屏编辑器；暂仅支持 ASCII、256 KiB 源码以及 32 KiB 客体输出。详见 [IDE 使用手册与技术设计](docs/ide.md)。

## 彩色仪表盘

```bash
./build/x86studio --tui
./build/x86studio --tui build/examples/memory.bin
```

建议将 VS Code 终端面板拉大到至少 **80 列 × 24 行**。仪表盘使用 ANSI 控制序列分区绘制，显示当前 IP 反汇编、断点标记、16/8 位寄存器、四个段寄存器、FLAGS、32 字节内存监视、栈顶和最新两条执行记录。黄色 `*` 标识最近一次执行尝试改变的寄存器或 FLAGS；`>` 为下一条指令，红色 `*` 为断点。

启动后输入 `b`、`0006`、`r`、`s`（每项回车）体验断点和寄存器高亮。`m` 后输入地址可切换内存监视区域。`d/u/h/l/w` 打开详细文本视图，`t` 回到仪表盘，`p` 返回普通模式；窗口过小时自动回退。所有命令仍需按 Enter，无 raw 模式或功能键依赖。详见 [彩色终端界面设计](docs/tui.md)。

## v0.7.0：虚拟中断与交互式客体程序

新模块 `src/devices.asm` 在纯汇编 CPU 上模拟部分 INT 10h（文本屏幕）、INT 16h（键盘）、INT 21h（字符/字符串 I/O、退出）以及 INT 20h（退出）。虚拟屏幕为 80×25 ASCII 字符缓冲区，键盘为 256 字节 FIFO。客体读取空队列时进入 `WAIT_INPUT`，保持 IP 和 COUNT 不变，返回调试器命令界面。

```bash
make
./build/x86asm examples/dos_greet.asm build/greet.bin
./build/x86studio --tui --segmented build/greet.bin
```

依次输入 `r`、`v`、`k`、`Student`、`r`、`v`（每项回车）。第一次运行在键盘输入处停下；`k` 将 ASCII 行及回车放入客体键盘队列，再 `r` 继续。`v` 显示：

```text
Name: Student
Hello, Student
```

客体退出码为 00h，宿主仍在调试界面，可用 `t` 回到仪表盘，`h` 查看执行记录，`x` 复位（清空屏幕和键盘），`q` 退出。仪表盘底部新增 `VGA>` 屏幕预览和队列字节数。另有 `bios_hello.asm`、`keyboard.asm` 两个示例。详细的服务号、寄存器、FIFO 和屏幕语义见 [虚拟中断与外设设计](docs/devices.md)。

这不是完整 BIOS/DOS：不支持实际中断向量表、IRQ、IRET、VGA 映射或操作系统装载；键盘仅支持 ASCII，屏幕不支持彩色属性/图形模式。未实现的服务会报告故障，不会调用真实宿主 BIOS/DOS。自研汇编器新增 `INT imm8` 和单 ASCII 字符字面量（如 `mov al,'H'`）。

## v0.6.0：分段内存实验

保留原有兼容启动方式（四个段寄存器均为 0000h），也可启用独立代码、数据、附加数据和栈段。两种模式均分配完整的 1 MiB 虚拟物理内存。

```bash
./build/x86studio --tui --segmented build/examples/segments.bin
```

`--segmented` 启动时 CS=1000h、DS=2000h、ES=3000h、SS=4000h，IP=0000h，SP=FFFEh。物理地址为 `((segment << 4) + offset) & 0xFFFFF`。普通数据寻址默认 DS，包含 BP 的有效地址默认 SS；栈操作使用 SS:SP；字符串目标使用 ES:DI，源使用 DS:SI（可段覆盖）。`m` 查看 DS:offset，`w` 查看 00000h–FFFFFh 物理地址。

例如输入 `r`、`w`、`20100`、`w`、`41000`、`w`、`FFFFF`（每项回车），观察同一物理地址别名、BP 默认栈段，以及 20 位地址回绕。预期 `AX=CDAB DX=1234 BX=BEEF`；对应物理数据为 `34 12`、`EF BE`、`AB CD`。

四个新增示例均可由 NASM 或自研 `x86asm` 生成。可用以下命令运行字符串复制、比较、扫描实验：

```bash
make self-examples
./build/x86studio --tui --segmented build/self/strings.bin
```

输入 `r`、`w`、`30200`，可见 `41 42 43 44`（ABCD），CX=0001，DI=0203。详见 [分段内存与扩展指令设计](docs/segmented.md)。

## 普通模式使用方法

执行 `./build/x86studio` 可进入原有纯文本模式。无客体程序参数时加载内置循环求和程序（1 到 5，结果 15）。也可传入非空、最大 32768 字节的裸机器码文件：

```bash
./build/x86studio build/examples/memory.bin
```

| 命令 | 功能 |
| --- | --- |
| `s` | 单步执行一条客体指令 |
| `r` | 连续运行（直至断点、等待键盘、HLT、故障或达到 10000 条指令预算） |
| `x` | 恢复原始程序镜像、复位 CPU、清空历史/屏幕/键盘（保留断点） |
| `m` | 输入 1–4 位十六进制偏移，查看 DS:offset 的 16 字节；仪表盘设置 32 字节监视 |
| `w` | 输入 1–5 位十六进制物理地址，查看 16 字节（物理地址按 20 位回绕） |
| `d` | 从当前 IP 反汇编最多 8 条指令 |
| `u` | 输入起始地址，反汇编最多 8 条 |
| `b` | 输入地址，切换断点 |
| `l` | 列出断点 |
| `c` | 清除所有断点 |
| `h` | 查看最近 32 次执行尝试的历史 |
| `t` | 请求/刷新彩色仪表盘 |
| `p` | 返回普通文本模式 |
| `k` | 输入一行 ASCII 到客体键盘 FIFO（末尾附 CR） |
| `v` | 查看完整虚拟文本屏幕、光标位置及队列长度 |
| `i` | 进入集成源码工作区 |
| `q` | 退出 |

每条命令按 Enter 确认。`m` 后另起一行输入地址，例如 `2000`，不加 `0x`。地址及内存数据均为十六进制。`m` 的偏移跨越 FFFFh 时按 16 位回绕，`w` 跨越 FFFFFh 时按 20 位回绕。内存查看不会改变客体状态。

### 新版调试演示（v0.4.0）

启动 `./build/x86studio`，依次输入 `d`、`b`、`0006`、`r`（每项按回车）。调试器将停在 ADD 指令执行前：

```text
BREAKPOINT HIT at IP=0006
STATUS=READY
AX=0000  CX=0005  DX=0000  BX=0000
IP=0006  FLAGS=0002  COUNT=00000002
0006: 01 C8 | ADD AX, CX
```

输入 `s` 执行 ADD，输入 `h` 可查看 AX 的前后值：

```text
TRACE COUNT=00000003 IP=0006 OP=01 -> IP=0008 CHANGES: AX=0000->0005 FLAGS=0002->0006
```

再次运行会在下一次到达该断点时停住；输入 `b` 和 `0006` 取消断点，再 `r` 运行至 HLT。详见 [调试器与反汇编设计](docs/debugger.md)。

### 示例一：内存数组与子程序

```bash
./build/x86studio build/examples/memory.bin
```

输入 `r`，再输入 `m` 和 `2000`，最后输入 `m` 和 `2010`。示例将 1–5 存入五个小端序 word，循环求和并调用子程序将结果乘 2。预期结束状态与内存前缀：

```text
STATUS=HALTED
AX=001E  CX=0000  DX=0000  BX=2000
SP=FFFE  BP=0000  SI=000A  DI=0000
AL=1E  AH=00  CL=00  CH=00  DL=00  DH=00  BL=00  BH=20
MEM[2000]: 01  00  02  00  03  00  04  00  05  00 ...
MEM[2010]: 1E  00 ...
```

001Eh = 30；SP 恢复 FFFEh，表示 CALL/RET 正确配对。可先单步，再观察内存写入、IP 跳转和栈顶变化。

### 示例二：8 位乘除法

```bash
./build/x86studio build/examples/muldiv.bin
```

输入 `r` 后，16×16÷17 的预期商为 AL=0Fh（15），余数为 AH=01h，AX=010Fh。AL/AH 与 AX 共享同一虚拟寄存器存储，不是独立变量。

### 自己编写并汇编客体程序（v0.3.0）

```bash
./build/x86asm examples/factorial.asm build/factorial.bin
od -An -v -tx1 build/factorial.bin
./build/x86studio build/factorial.bin
```

此处不调用外部 NASM 来汇编客体程序；`x86asm` 直接解析源代码并产生真实的 8086 指令字节。启动模拟器后，输入 `r` 运行，再输入 `m` 与 `2100` 查看结果。预期 `AX=0078`（120）、`CX=0000`、`SP=FFFE`，内存 `MEM[2100]: 78  00 ...`。

也可用 NASM 生成同一客体程序，比较机器码及执行结果：

```bash
nasm -f bin examples/factorial.asm -o build/factorial-nasm.bin
./build/x86studio build/factorial-nasm.bin
```

两种汇编器可能选择不同但等价的指令编码，因此机器码长度不一定相同。自研汇编器使用固定编码策略，不做跳转松弛或立即数缩短优化。详情见 [自研汇编器设计与语法](docs/assembler.md)。

代码从偏移 0000h 运行；未支持 ELF/EXE/COM 装载语义、操作系统启动或通用客体系统调用；仅实现文档列出的教学型 BIOS/DOS 服务。

## 已实现功能

- [x] 8 个 16 位通用寄存器与 8 个高低字节别名、IP、算术 FLAGS
- [x] 1 MiB 虚拟物理内存、CS/DS/SS/ES、段覆盖、20 位物理地址回绕及小端序读写
- [x] 8086 ModR/M 四种 mod 模式，直接、基址、变址、组合及带位移寻址
- [x] 8/16 位数据传送、立即数和寄存器/内存算术逻辑操作
- [x] 无符号及有符号 MUL/DIV/IMUL/IDIV、CBW/CWD、除零和商溢出故障
- [x] 堆栈、16 种短条件跳转、LOOP、近 CALL/RET、短/近 JMP
- [x] 单步、连续运行、复位、寄存器与内存查看
- [x] 裸机器码加载、运行预算、故障 IP 恢复
- [x] 原冒烟测试及 23 组扩展测试
- [x] 自研两遍扫描汇编器：8/16 位操作数、全局标签、相对跳转、指令编码、DB/DW、错误行号
- [x] 37 组自研汇编器测试（机器码、端到端运行、异常输入及容量限制）
- [x] 断点设置/取消/列表/清空、支持断点恢复与单步
- [x] 自研反汇编：地址、机器码、助记符、寄存器/内存/立即数操作数
- [x] 32 项环形执行历史，寄存器与 FLAGS 变化、故障记录
- [x] 13 组调试器回归测试
- [x] 彩色分区 TUI（--tui、t/p 切换、寄存器变化高亮、32 字节监视、最近两条执行记录）
- [x] 10 组伪终端及回退测试
- [x] SHL/SHR/SAR、方向标志、PUSHF/POPF、MOVS/CMPS/STOS/LODS/SCAS 和 REP/REPE/REPNE
- [x] 41 组分段内存与扩展指令集测试
- [x] INT 10h/16h/20h/21h 教学服务、80×25 屏幕、256 字节键盘 FIFO、WAIT_INPUT 与客体退出码
- [x] 单 ASCII 字符字面量及 INT 机器码生成/反汇编
- [x] 33 组虚拟设备专项测试
- [x] 内置源码编辑器、13 个内嵌示例、直接调用汇编器和一体化加载调试
- [x] 13 组 IDE 集成测试（内置示例固定清单）
- [x] 32 步 CPU/物理内存/虚拟外设/调用栈快照式逆向执行
- [x] 物理字节监视点、状态编辑、Step Over/Out、近调用栈、教学单步与历史导出
- [x] 25 组高级调试专项测试

### 指令支持范围

`r/m8`、`r/m16` 指寄存器或支持的内存操作数。具体编码和限制参见 [架构设计](docs/architecture.md)。

| 类别 | 指令 | 已支持形式 |
| --- | --- | --- |
| 数据传送 | MOV | r8/r16 立即数；r/m 与寄存器双向；r/m 立即数；AL/AX 与直接内存地址 |
| 算术/比较 | ADD, ADC, SUB, SBB, CMP | 8/16 位 r/m 与寄存器；r/m 立即数（含 sign-extended imm8） |
| 逻辑 | AND, OR, XOR, TEST | 8/16 位寄存器、内存和立即数的受支持形式 |
| 单操作数 | INC, DEC, NEG, NOT | r/m8、r/m16 |
| 无符号乘除 | MUL, DIV | r/m8、r/m16，隐式 AL/AX/DX 操作数 |
| 有符号乘除 | IMUL, IDIV, CBW, CWD | 单操作数 r/m8 或 r/m16；隐式累加器；符号扩展 |
| 段操作 | MOV, PUSH, POP | 段寄存器与 r/m16；PUSH 段寄存器；POP DS/ES/SS |
| 移位 | SHL (SAL), SHR, SAR | r/m8、r/m16；次数 1 或 CL |
| 字符串 | MOVSB/W, CMPSB/W, STOSB/W, LODSB/W, SCASB/W | 可加 REP/REPE/REPNE 前缀；隐式 SI、DI、CX |
| 堆栈 | PUSH, POP, PUSHF, POPF | r16、段寄存器及 FLAGS；原始 8086 的 PUSH SP 语义 |
| 转移 | JMP, 16 种 Jcc, LOOP | JMP rel8/rel16；Jcc/LOOP rel8 |
| 子程序 | CALL, RET | 近 CALL rel16；无立即数近 RET |
| 控制 | NOP, HLT, STC, CLC, CMC, STD, CLD | 无操作数 |
| 软件中断 | INT | CD imm8，受限虚拟 BIOS/DOS 服务 |

当前仍为教学型 8086 子集：不支持远跳转/远调用、修改 CS、完整硬件中断/真实外设或现代 x86 模式。软件 INT 仅支持文档规定的教学服务。CS 在启动时选择并保持固定，客体代码加载上限仍为 32768 字节；取指限于该 CS 的最初加载范围。数据写入可覆盖代码（自修改代码）。除算术标志外新增 DF；POPF 可保存 TF/IF 位但当前不触发硬件中断或陷阱。未定义标志采用文档中的确定性约定。REP 整条指令一次完成，COUNT 加一；不模拟硬件时钟、流水线或 REP 期间的中断。

## 测试与调试

```bash
make clean
make test
```

预期输出末尾：

```text
PASS: all smoke tests
PASS: all 23 extended instruction tests
PASS: all 37 assembler tests
PASS: all 13 debugger test groups
PASS: all 10 TUI test groups
PASS: all 41 segmented/extended ISA test groups
PASS: all 33 virtual device test groups
PASS: all 13 IDE test groups
PASS: all 25 advanced debugger test groups
```

空文件和超大文件会被测试脚本故意传入，测试现在捕获并检查预期错误信息。扩展测试覆盖高低字节别名、溢出和进位、全部有效地址组合、正负位移、小端序跨界写入、立即数、逻辑和乘除法、除法故障、子程序、循环、跳转、截断指令、内存查看及新增示例。

新增 `tests/assembler.sh` 覆盖精确机器码、所有寄存器编码、有效地址、16 种 Jcc、标签前后向跳转、原五个示例及新增阶乘示例、语法诊断、文件与容量边界。测试同时保留外部汇编器生成的示例和自研汇编器生成的示例，避免只验证自身输出。

`tests/debugger.sh` 新增 13 组调试器用例，覆盖反汇编、断点恢复、历史回绕、故障、越界、内存寻址、16 种 Jcc 和自修改代码。

新增 `tests/tui.sh`，使用 util-linux 的 `script` 与标准 Linux `stty`、`timeout` 验证伪终端中的真实 ANSI 输出、断点、单步、寄存器及标志位高亮、内存监视、回绕、故障、运行预算、模式切换和小窗口/非终端回退。

新增 `tests/segmented.sh` 的 41 组测试，覆盖分段初始化、物理地址别名、BP/SS、栈和物理边界、段覆盖、自修改代码、符号乘除、FLAGS、移位、字符串、异常编码、汇编器诊断和伪终端。原有四套非 TUI 测试保持，TUI 测试更新版本号、命令帮助与 DS 监视标题。

`tests/devices.sh` 增加 33 组测试，覆盖虚拟屏幕、键盘、等待与恢复、退出码、FIFO 边界和复位、字符字面量、分段字符串、服务异常及 TUI。

`tests/ide.sh` 增加 13 组端到端测试，验证内置与独立汇编器结果一致、语法错误恢复、文件与容量边界、嵌入示例、客体隔离、虚拟设备和 TUI 切换。

`tests/advanced.sh` 的25组测试覆盖32步回滚边界、跨段内存、REP、虚拟设备、错误状态、调用栈、监视点、状态编辑、教学单步、历史导出和 TUI。

**验证说明：** 本版基于 v0.8.0 发布包及 v0.8.1 的 IDE 测试修复，当前生成环境未安装 NASM。使用临时 GNU assembler Intel 语法转换后的等价宿主构建、独立 GNU 16 位客体汇编与自研汇编器执行一次干净构建，全部九套测试通过（195组专项测试，另有基础冒烟测试）。额外加入 `examples/hello.asm` 模拟用户自定义文件时也通过，验证 IDE 测试修复。临时验证工具、客体二进制及自建 hello.asm 不在交付包内。原始 NASM 源码尚需在 WSL/CI 执行 `make clean && make test` 原生验收。

宿主源码调试：

```bash
gdb ./build/x86studio
```

```gdb
break cpu_step
run
```

进入程序后输入 `s` 触发断点。

## 目录

```text
x86-studio/
├── .github/workflows/ci.yml
├── .gitignore
├── Makefile
├── README.md
├── CHANGELOG.md
├── docs/
│   ├── architecture.md
│   ├── assembler.md
│   ├── debugger.md
│   ├── tui.md
│   ├── segmented.md
│   ├── devices.md
│   ├── ide.md
│   └── advanced.md
├── examples/
│   ├── branch.asm
│   ├── flags.asm
│   ├── factorial.asm
│   ├── memory.asm
│   ├── muldiv.asm
│   ├── segments.asm
│   ├── strings.asm
│   ├── signed.asm
│   ├── segstack.asm
│   ├── sum.asm
│   ├── bios_hello.asm
│   ├── dos_greet.asm
│   ├── keyboard.asm
│   ├── reverse_demo.asm
│   └── nested_calls.asm
├── src/
│   ├── assembler.asm
│   ├── assembler_entry.asm
│   ├── ide.asm
│   ├── constants.inc
│   ├── cpu.asm
│   ├── debugger.asm
│   ├── devices.asm
│   ├── disasm.asm
│   ├── io.asm
│   ├── main.asm
│   ├── tui.asm
│   └── advanced.asm
└── tests/
    ├── smoke.sh
    ├── extended.sh
    ├── assembler.sh
    ├── debugger.sh
    ├── tui.sh
    ├── segmented.sh
    ├── devices.sh
    ├── ide.sh
    └── advanced.sh
```

## 版本路线

v0.1.0：基础 CPU；v0.2.0：扩展指令、寻址与内存检查；v0.3.0：自研汇编器；v0.4.0：反汇编和断点；v0.5.0：彩色 TUI；v0.6.0：分段内存与扩展指令；v0.7.0：虚拟中断与外设；v0.8.0：一体化汇编环境；v0.9.0：高级调试与教学可视化；v1.0.0：课设交付。

## 参考资料

- [Intel Software Developer Manuals](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html)
- [NASM Documentation](https://www.nasm.us/doc/)

## v0.10.0：桌面可视化工作台（新增）

不需要 HTTP 后端、数据库或服务器。Windows 安装 Node.js LTS 后，在项目根目录双击 `launch-desktop.cmd`（首次需要网络安装 Electron），或在 Windows CMD 执行 `cd desktop`、`npm install`、`npm start`。前端通过本地 stdin/stdout 调用 WSL 中原有汇编核心，支持源码编辑、自研汇编、真实运行、单步、回退、断点、内存与寄存器编辑、虚拟屏幕及键盘。原纯汇编命令行/TUI/IDE 保持不变。详见 [桌面前端使用手册](docs/desktop.md)。核心版本 v0.9.0，桌面客户端 v0.10.0。
