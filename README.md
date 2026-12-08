# x86 Studio

**基于 x86 汇编语言的虚拟处理器与可视化调试系统**

> 汇编语言课程设计 · v0.1.0 初始项目

x86 Studio 是使用纯 NASM x86-64 汇编编写的 16 位 x86 指令级模拟器。项目在 Linux x86-64 宿主系统中运行，通过软件模拟 8086 的部分指令、寄存器、内存、堆栈和算术标志。核心并不直接执行加载的客体机器码，而是逐条读取、译码并更新虚拟 CPU 状态。

初始版本实现可运行的 CPU 核心与交互式终端调试器。自研汇编器、完整反汇编器、断点及彩色分区 TUI 是后续目标，并非本版本已有功能。

## 快速开始

推荐使用 x86-64 Linux，或者在 x86-64 Windows 电脑上安装 WSL2 + Ubuntu。

```bash
sudo apt update
sudo apt install nasm binutils make gdb git
make
./build/x86studio
```

`make` 会构建宿主程序，并使用 NASM 把 `examples/` 中的 16 位示例程序汇编为裸二进制文件。

Windows 尚未安装 WSL 时，可以先在 PowerShell 中执行 `wsl --install -d Ubuntu`，按系统提示完成初始化，再在 Ubuntu 终端中执行以上命令。本项目不是原生 Windows PE 程序，也不直接支持 ARM64 宿主。

## 使用方法

不传入文件时，运行内置的 1 到 5 循环求和示例：

```bash
./build/x86studio
```

| 命令 | 功能 |
| --- | --- |
| `s` | 单步执行一条客体指令 |
| `r` | 连续执行，直至 HLT、故障或达到 10000 条指令的单次预算 |
| `x` | 恢复最初加载的程序，清空客体内存并复位寄存器 |
| `q` | 退出 |

输入命令后按 Enter。支持大写命令和标准输入重定向。

加载自己的 16 位汇编程序（必须使用本版本支持的指令形式）：

```bash
nasm -f bin examples/sum.asm -o build/sum.bin
./build/x86studio build/sum.bin
```

客体文件必须是非空的裸机器码，最大 32768 字节。不支持 ELF、EXE、COM 文件格式解析或自动加载操作系统。

### 示例结果

内置程序完成后，终端应显示：

```text
STATUS=HALTED
AX=000F  CX=0000  DX=0000  BX=000F
SP=FFFE  BP=0000  SI=0000  DI=0000
IP=000E  FLAGS=0046  COUNT=00000014
STACK[SP]=0000
NEXT:
```

`000F` 为十六进制的 15。`COUNT=00000014` 表示成功执行了 20 条指令（含 HLT）。显示的是客体 CPU 状态，不是宿主 CPU 寄存器的直接读数。

## 已实现功能

- [x] 8 个 16 位通用寄存器、IP 和算术 FLAGS
- [x] 64 KiB 平坦虚拟内存与小端序堆栈
- [x] 16 种指令助记符的受限编码形式
- [x] 机器码取指、Opcode 和寄存器形式 ModR/M 译码
- [x] 外部裸二进制程序加载
- [x] 单步、连续执行、复位与终端状态展示
- [x] 非法指令、未支持寻址方式及越界取指的故障处理
- [x] 回归测试脚本与 GitHub Actions 构建配置
- [ ] 自研汇编器（词法分析、两遍汇编与标签解析）
- [ ] 内存操作数及更多寻址方式
- [ ] 断点、反汇编与执行日志
- [ ] 彩色分区终端界面
- [ ] 可选：8086 分段内存与中断模拟

### 指令支持范围

| 类别 | 指令 | 已支持形式 |
| --- | --- | --- |
| 数据传送 | MOV | `r16, imm16`；`r16, r16` |
| 算术/比较 | ADD, SUB, CMP, INC, DEC | 16 位寄存器操作数 |
| 逻辑 | XOR | `r16, r16` |
| 堆栈 | PUSH, POP | 16 位寄存器 |
| 转移 | JMP, JE, JNE, JC, JNC | 短相对跳转（rel8） |
| 控制 | NOP, HLT | 无操作数 |

同义助记符 JZ/JNZ 生成与 JE/JNE 相同的机器码。除 MOV 外，本版本尚不支持立即数算术形式；尚不支持通用内存操作数、8 位寄存器、指令前缀、段寄存器、CALL/RET、真实中断或保护模式。更精确的编码表见 [架构设计](docs/architecture.md)。

## 测试

```bash
make test
```

测试覆盖循环求和、寄存器与栈传值、单步/复位、算术标志、条件跳转、非法或截断机器码、未支持的 ModR/M 形式、无限循环预算、文件加载限制、方向位及 8086 PUSH SP 行为。

GitHub Actions 配置会在 push 和 pull request 时尝试使用 NASM 构建并执行这些测试。其实际运行结果以 GitHub 上的 Actions 日志为准。

生成此初始模板时，环境中缺少 NASM；核心通过临时转换为 GNU assembler Intel 语法的等价代码完成了 Linux x86-64 本地回归测试。原始 NASM 文件的构建仍须通过 `make test` 或 GitHub Actions 确认。

调试宿主模拟器：

```bash
gdb ./build/x86studio
```

```gdb
break cpu_step
run
```

进入程序后输入 `s`，触发 CPU 核心断点。

## 目录结构

```text
x86-studio/
├── .github/workflows/ci.yml  # 自动构建与测试
├── .gitignore
├── Makefile                  # 构建、运行、测试和清理
├── README.md
├── docs/
│   └── architecture.md       # 设计说明、指令编码与开发计划
├── examples/
│   ├── sum.asm                # 循环求和
│   ├── flags.asm              # 算术标志验证
│   └── branch.asm             # 比较与条件跳转
├── src/
│   ├── constants.inc         # 架构常量和寄存器编码
│   ├── cpu.asm                # 虚拟 CPU、内存、译码与执行
│   ├── io.asm                 # Linux 系统调用与终端 I/O
│   └── main.asm               # 加载器、调试命令、状态显示
└── tests/
    └── smoke.sh               # 黑盒回归测试
```

所有软件运行时功能均使用汇编实现。Makefile、Shell 测试及 CI YAML 仅用于构建与验证，不参与模拟器运行。本项目不依赖 C/Python/JavaScript 运行库。

## 课程设计计划

1. 完善核心：扩展指令覆盖，验证寄存器与 FLAGS 的边界行为。
2. 开发自研汇编器：支持文本、操作数、标签与机器码输出。
3. 开发调试器：断点、内存检查、反汇编与执行轨迹。
4. 完善终端界面：分区布局、彩色高亮、交互帮助和答辩示例。

## 参考资料

- [Intel Software Developer Manuals](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html)
- [NASM Documentation](https://www.nasm.us/doc/)

本项目定位为课程教学用的 8086 指令子集模拟器，而非完整的 x86 虚拟机或周期精确硬件仿真器。
