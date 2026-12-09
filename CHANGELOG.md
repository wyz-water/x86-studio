# Changelog

## v1.0.0

- 保留已验证的纯汇编 CPU、汇编器、调试器、外设与本地通信机制；核心 banner 保持 v0.9.0。
- 桌面端新增实验中心、示例搜索、语法高亮、自动缩进、真实汇编诊断行定位、指令参考、分段地址辅助计算及最新历史 opcode 统计。
- 新增六个 NASM 客体示例及 20 组实验测试（两种汇编器各 10 组），原 IDE 内置 13 项不变。
- 新增窗口品牌图标、桌面快捷方式创建脚本、免 CMD 窗口启动脚本和 Windows x64 便携目录打包脚本。
- Node 测试增加 6 组辅助函数和打包目录布局测试；更新 CI、用户手册及答辩演示流程。
- 便携 EXE 尚需在 Windows 生成和验收，不含已打包运行时。


## v0.9.0

- 增加32槽完整客体状态快照，支持 CPU/内存/外设/调用栈的逆向单步，撤销 HLT、故障及输入等待。
- 增加物理字节变化监视点、寄存器和内存编辑，明确外部操作回滚边界。
- 跟踪最多64层近 CALL/RET；支持 Step Over、Step Out，保留断点、监视点及运行预算语义。
- 新增教学单步和历史文本导出，扩展 ANSI TUI 的监视点状态和高级命令帮助。
- 新增 `reverse_demo.asm`、`nested_calls.asm`、25组高级调试测试及中文设计文档。
- 保留 v0.8.1 的 IDE 固定内置示例列表修复；用户自建 `hello.asm` 等文件不再造成编号错位。

## v0.8.0

- 新增纯汇编行式源码 IDE（`--ide` / 调试器 `i`），可新建、打开、追加/粘贴、按行替换/删除、分页浏览及保存 ASCII 源码。
- 内嵌全部 13 个客体示例，支持内置汇编、错误行号、机器码预览和完整导出；`g` 加载调试，`r` 加载并运行。
- 独立 CLI 和 IDE 共用 `assembler.asm` 编码核心；库接口支持诊断恢复，不调用外部 NASM 或 Shell，不退出宿主。失败不覆盖当前客体，新客体加载后清除断点与历史。
- 源文件保存采用同目录独占临时文件及原子发布，覆盖现有普通文件须确认。
- 新增 13 组 IDE 测试及中文操作手册，临时 GNU assembler 等价构建通过八套测试（170 组专项测试及基础冒烟）；原 NASM 源码待 WSL/CI 原生验收。

## v0.7.0

- 新增 `devices.asm` 纯汇编虚拟外设模块：80×25 单页 ASCII 文本屏幕、滚屏及光标、256 字节键盘 FIFO。
- 支持 `INT imm8`（CD imm8）及 INT 10h/16h/20h/21h 的受限教学服务；等待键盘时 IP/COUNT 不变，`k` 注入一行，`r/s` 恢复；记录客体退出码与不支持服务故障 05h。
- 新增 `k`、`v` 命令、仪表盘 `VGA>` 预览和等待状态、历史等待记录；复位清空屏幕及队列。旧命令保持兼容。
- 自研汇编器支持单 ASCII 字符字面量与 INT 编码；反汇编同步扩展。新增 bios_hello、dos_greet、keyboard 三个示例及 `docs/devices.md`。
- 新增 33 组自动化测试，临时 GNU assembler 等价构建通过七套测试；原始 NASM 源码待 WSL/CI 验收。
- 这是高层软件中断服务模型，不是完整 BIOS/DOS/IRQ；不支持实际 IVT/IRET、B800 映射、真实扫描码或 Unicode。

## v0.6.0

- 虚拟物理内存扩展到 1 MiB，四个段寄存器、BP 默认 SS、段覆盖、SS:SP 栈及 20 位物理地址回绕。
- `--segmented` 独立代码/数据/附加/栈段，默认模式仍兼容全部旧示例；`w` 物理内存查看、`m` DS 逻辑查看。CS 启动后固定。
- 新增 IMUL/IDIV、CBW/CWD、SHL/SHR/SAR、PUSHF/POPF、STC/CLC/CMC/CLD/STD，以及 10 种字符串指令及 REP 前缀。
- 自研汇编器、反汇编器、执行历史和 TUI 同步支持扩展语义。新增 segments、strings、signed、segstack 四个示例与中文设计文档。
- 新增 41 组自动化测试；临时 GNU assembler 等价构建通过全部六套测试，原 NASM 源码待 WSL/CI 验收。

## v0.5.0

- 新增 `tui.asm` 纯汇编 ANSI 仪表盘，支持 `--tui [program.bin]`、`t` 刷新/进入与 `p` 返回普通模式。
- 分区反汇编、断点标记、最新执行尝试的寄存器和 FLAGS 高亮、32 字节可切换内存监视、栈顶及最近两条执行记录；详细视图保留完整输出。
- 增加有界 I/O 捕获及只读断点/历史查询。窗口至少 80×24，否则自动回退。所有命令仍为单字母加回车。
- 保持 CPU、汇编器、反汇编器和原四套测试源码不变；新增 10 组 TUI 测试与中文设计说明。
- 验证：临时 GNU assembler Intel 语法等价构建通过五套测试；原始 NASM 源码待 WSL/CI 验收。

## v0.4.0

- 新增纯汇编 `disasm.asm`，读取当前客体内存并反汇编当前支持的 8086 指令编码子集。`d` / `u` 查看最多八条指令，普通状态刷新显示下一条指令。
- 新增 `debugger.asm`，在客体执行前检查断点；`b` 切换、`l` 列表、`c` 清空，继续运行仅跳过当前命中断点一次。
- `h` 展示最近 32 次执行尝试：起止 IP、opcode、寄存器与 FLAGS 变化、HALTED 或故障。复位保留断点、清空历史。
- 保留 v0.3.0 CPU、汇编器、I/O 及原测试；新增 13 组调试测试与中文文档 `docs/debugger.md`。
- 验证：临时 GNU assembler Intel 语法等价构建通过原冒烟、23 组扩展、37 组汇编器、13 组调试器测试；原始 NASM 源码待 WSL/CI 验证。

## v0.3.0

- 新增纯 NASM x86-64 自研汇编器 `build/x86asm`，两遍扫描、大小写不敏感的词法扫描、全局标签与相对跳转、8/16 位操作数、ModR/M、DB/DW 及错误行号。
- 覆盖 v0.2.0 已支持指令族的常用编码形式，保留固定长度策略；不实现 NASM 全语法、宏或链接器。
- 保留模拟器二进制输入接口；原 CPU 核心和 I/O 实现不变。新增 `make self-examples`、阶乘演示及 37 组汇编器回归测试。
- 非法源文件不会覆盖已有输出；同文件（包括链接）保护及源文件/机器码容量限制。
- 验证：GNU assembler Intel 语法等价宿主构建通过原冒烟、23 组扩展与 37 组汇编器测试；原 NASM 构建待用户 WSL/CI 验证。

## v0.2.0

- 新增共享存储的 8 位寄存器及状态展示。
- 扩展 ModR/M 译码、8/16 位内存操作数、位移和 16 位地址回绕。
- 增加立即数算术、ADC/SBB、AND/OR/TEST/NOT/NEG、无符号 MUL/DIV 和除法故障。
- 增加全部 16 种短条件跳转、LOOP、近 JMP、近 CALL/RET。
- 增加 `m` 十六进制内存检查命令、两个新示例、23 组扩展测试。
- 调整原不支持内存寻址的测试，改为验证不支持的 ModR/M 扩展；捕获预期加载错误。
- 保持纯 NASM 运行时和现有 Makefile / GitHub Actions 工作流。
- 验证：GNU assembler Intel 语法等价构建通过原冒烟与新增测试；原始 NASM 构建待 WSL/CI 验证。

## v0.1.0

- 初始虚拟 CPU、64 KiB 平坦内存、基础 16 位指令、加载、单步/连续运行、复位、初始回归测试。

## v0.10.0 — Local desktop workbench

- Add Electron desktop client using local child-process stdin/stdout, no HTTP service.
- Add opt-in plain debugger framing (`--desktop-bridge`) in `main.asm`; preserve normal CLI and TUI behavior.
- Source editing, file dialogs, actual assembly and execution, register/flag and memory views, graphical breakpoints, reverse, watchpoints, keyboard/display, call frames and trace export.
- Keep v0.9.0 core version and fixed built-in-example tests; desktop uses its own version.
