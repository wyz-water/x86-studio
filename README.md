# x86 Studio

**基于 x86 汇编语言的虚拟处理器与可视化调试系统**

> 汇编语言课程设计 · v0.5.0 — 彩色可视化调试仪表盘

x86 Studio 使用纯 NASM x86-64 汇编实现一个教学用的 8086 指令级模拟器和独立的两遍扫描汇编器 `x86asm`，并提供机器码反汇编、客体断点、执行历史及彩色 ANSI 终端仪表盘。宿主为 x86-64 Linux（或 Windows WSL2）。客体机器码由模拟器逐条取指、译码和执行，不作为宿主本机代码运行。

## 快速开始

```bash
sudo apt update
sudo apt install nasm binutils make gdb git util-linux
make
./build/x86studio --tui
```

VS Code 可安装微软 WSL 扩展，在 WSL 环境打开本项目并使用内置终端运行这些命令。`make` 会构建 `build/x86studio`（虚拟 CPU）和 `build/x86asm`（自研汇编器）两个 ELF64 宿主程序，并保留用 NASM 构建的 `build/examples/` 客体示例作为独立对照。`make self-examples` 则用自研汇编器生成 `build/self/` 下的示例机器码。项目不依赖 C、Python 或 JavaScript 运行库；Makefile、Shell 测试和 CI 只参与构建验证。

## 彩色仪表盘（v0.5.0）

```bash
./build/x86studio --tui
./build/x86studio --tui build/examples/memory.bin
```

建议将 VS Code 终端面板拉大到至少 **80 列 × 24 行**。仪表盘使用 ANSI 控制序列分区绘制，显示当前 IP 反汇编、断点标记、16/8 位寄存器、FLAGS、32 字节内存监视、栈顶和最新两条执行记录。黄色 `*` 标识最近一次执行尝试改变的寄存器或 FLAGS；`>` 为下一条指令，红色 `*` 为断点。

启动后输入 `b`、`0006`、`r`、`s`（每项回车）体验断点和寄存器高亮。`m` 后输入地址可切换内存监视区域。`d/u/h/l` 打开详细文本视图，`t` 回到仪表盘，`p` 返回普通模式；窗口过小时自动回退。所有命令仍需按 Enter，无 raw 模式或功能键依赖。详见 [彩色终端界面设计](docs/tui.md)。

## 普通模式使用方法

执行 `./build/x86studio` 可进入原有纯文本模式。无客体程序参数时加载内置循环求和程序（1 到 5，结果 15）。也可传入非空、最大 32768 字节的裸机器码文件：

```bash
./build/x86studio build/examples/memory.bin
```

| 命令 | 功能 |
| --- | --- |
| `s` | 单步执行一条客体指令 |
| `r` | 连续运行（直至断点、HLT、故障或达到 10000 条指令预算） |
| `x` | 恢复原始程序镜像、复位 CPU、清空历史（保留断点） |
| `m` | 输入 1–4 位十六进制地址，查看从该地址开始的 16 字节虚拟内存 |
| `d` | 从当前 IP 反汇编最多 8 条指令 |
| `u` | 输入起始地址，反汇编最多 8 条 |
| `b` | 输入地址，切换断点 |
| `l` | 列出断点 |
| `c` | 清除所有断点 |
| `h` | 查看最近 32 次执行尝试的历史 |
| `t` | 请求/刷新彩色仪表盘 |
| `p` | 返回普通文本模式 |
| `q` | 退出 |

每条命令按 Enter 确认。`m` 后另起一行输入地址，例如 `2000`，不加 `0x`。地址及内存数据均为十六进制。查看跨越 FFFFh 的内存时按 16 位地址回绕。内存查看不会改变客体状态。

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

代码从偏移 0000h 运行；未支持 ELF/EXE/COM 装载语义、操作系统启动或客体系统调用。

## 已实现功能

- [x] 8 个 16 位通用寄存器与 8 个高低字节别名、IP、算术 FLAGS
- [x] 64 KiB 平坦虚拟内存、小端序读写和 16 位地址回绕
- [x] 8086 ModR/M 四种 mod 模式，直接、基址、变址、组合及带位移寻址
- [x] 8/16 位数据传送、立即数和寄存器/内存算术逻辑操作
- [x] 无符号 MUL/DIV、除零和商溢出故障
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
- [ ] 分段内存、中断、移位和有符号乘除法等可选扩展

### 指令支持范围

`r/m8`、`r/m16` 指寄存器或支持的内存操作数。具体编码和限制参见 [架构设计](docs/architecture.md)。

| 类别 | 指令 | 已支持形式 |
| --- | --- | --- |
| 数据传送 | MOV | r8/r16 立即数；r/m 与寄存器双向；r/m 立即数；AL/AX 与直接内存地址 |
| 算术/比较 | ADD, ADC, SUB, SBB, CMP | 8/16 位 r/m 与寄存器；r/m 立即数（含 sign-extended imm8） |
| 逻辑 | AND, OR, XOR, TEST | 8/16 位寄存器、内存和立即数的受支持形式 |
| 单操作数 | INC, DEC, NEG, NOT | r/m8、r/m16 |
| 无符号乘除 | MUL, DIV | r/m8、r/m16，隐式 AL/AX/DX 操作数 |
| 堆栈 | PUSH, POP | r16（原始 8086 的 PUSH SP 语义） |
| 转移 | JMP, 16 种 Jcc, LOOP | JMP rel8/rel16；Jcc/LOOP rel8 |
| 子程序 | CALL, RET | 近 CALL rel16；无立即数近 RET |
| 控制 | NOP, HLT | 无操作数 |

当前不是完整 8086：不支持段寄存器与段前缀、外设、中断、字符串指令、移位、有符号乘除法、远跳转或现代 x86 模式。算术标志仅建模 CF/PF/AF/ZF/SF/OF；逻辑指令未定义的 AF 约定清零，MUL 未定义标志保留，DIV 保留标志。取指限于最初加载区域，数据写入可覆盖代码（自修改代码）。不模拟真实 CPU 的时钟或流水线。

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
```

空文件和超大文件会被测试脚本故意传入，测试现在捕获并检查预期错误信息。扩展测试覆盖高低字节别名、溢出和进位、全部有效地址组合、正负位移、小端序跨界写入、立即数、逻辑和乘除法、除法故障、子程序、循环、跳转、截断指令、内存查看及新增示例。

新增 `tests/assembler.sh` 覆盖精确机器码、所有寄存器编码、有效地址、16 种 Jcc、标签前后向跳转、原五个示例及新增阶乘示例、语法诊断、文件与容量边界。测试同时保留外部汇编器生成的示例和自研汇编器生成的示例，避免只验证自身输出。

`tests/debugger.sh` 新增 13 组调试器用例，覆盖反汇编、断点恢复、历史回绕、故障、越界、内存寻址、16 种 Jcc 和自修改代码。

新增 `tests/tui.sh`，使用 util-linux 的 `script` 与标准 Linux `stty`、`timeout` 验证伪终端中的真实 ANSI 输出、断点、单步、寄存器及标志位高亮、内存监视、回绕、故障、运行预算、模式切换和小窗口/非终端回退。

**验证说明：** 本版本基于 v0.4.0 发布包，CPU、汇编器、反汇编器及原四套测试源码保持不变。当前生成环境缺少 NASM，使用临时 GNU assembler Intel 语法等价构建验证五套测试均通过。已检查 80×24 伪终端中的断点、单步与结束布局；原始 NASM 源码仍需在 WSL 执行 `make clean && make test` 验证，尚未查看用户实际 VS Code 主题。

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
│   └── tui.md
├── examples/
│   ├── branch.asm
│   ├── flags.asm
│   ├── factorial.asm
│   ├── memory.asm
│   ├── muldiv.asm
│   └── sum.asm
├── src/
│   ├── assembler.asm
│   ├── constants.inc
│   ├── cpu.asm
│   ├── debugger.asm
│   ├── disasm.asm
│   ├── io.asm
│   ├── main.asm
│   └── tui.asm
└── tests/
    ├── smoke.sh
    ├── extended.sh
    ├── assembler.sh
    ├── debugger.sh
    └── tui.sh
```

## 版本路线

v0.1.0：基础 CPU；v0.2.0：扩展指令、寻址与内存检查；v0.3.0：自研汇编器；v0.4.0：反汇编和断点；v0.5.0：彩色 TUI；v1.0.0：课设交付。

## 参考资料

- [Intel Software Developer Manuals](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html)
- [NASM Documentation](https://www.nasm.us/doc/)
