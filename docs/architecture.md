# x86 Studio — v0.9.0 架构设计

## 1. 边界

宿主为 x86-64 Linux ELF64，NASM 汇编 + LD 链接，通过 syscall 完成 I/O。客体采用 8086 的部分真实指令编码与 1 MiB 分段物理内存；不把客体字节作为宿主机器码直接执行。默认四段为 0000h，`--segmented` 初始化 CS/DS/ES/SS 为 1000h/2000h/3000h/4000h。16 位偏移和 20 位物理地址分别回绕。CS 仅在启动和复位时初始化，不支持远控制流。代码从 CS:0000h 开始，长度 1–32768 字节，取指限制在原始加载范围；数据读写可覆盖代码，复位恢复镜像。HLT 被简化为终止状态。

## 2. 模块

```mermaid
flowchart TD
    A[Guest ASM source] --> S[IDE: ide.asm]
    S --> B[Shared assembler: assembler.asm]
    B --> S
    S --> D[Loader and debugger: main.asm]
    A --> B
    A --> N[External NASM: comparison]
    B --> C[Raw machine code]
    N --> C
    C --> D[Loader and debugger: main.asm]
    D --> L[Debugger: debugger.asm]
    L --> E[CPU state: cpu.asm]
    D --> M[Read-only disassembly: disasm.asm]
    E -. Guest memory .-> M
    E --> F[Fetch opcode and ModR/M]
    F --> G[Resolve register or effective address]
    G --> H[Execute ALU, stack or branch]
    H --> I[Write back and update flags]
    I --> D
    D --> J[Terminal I/O: io.asm]
    D --> K[ANSI dashboard: tui.asm]
    K --> J
```

| 文件 | 责任 |
| --- | --- |
| `assembler.asm` | 共享汇编核心：词法扫描、操作数解析、符号表、两遍编码与诊断 |
| `assembler_entry.asm` | 独立汇编器的 ELF64 入口 |
| `ide.asm` | 集成源代码工作区、内置示例、文件读写及汇编运行一体化 |
| `devices.asm` | 虚拟显示、键盘 FIFO 和教学型 BIOS/DOS 服务 |
| `cpu.asm` | 客体状态，取指、操作数寻址、译码、执行、标志、堆栈与故障 |
| `main.asm` | 入口、加载、命令分派、状态与内存查看 |
| `debugger.asm` | 地址断点、运行恢复、包装 cpu_step、32 项执行历史 |
| `disasm.asm` | 独立只读机器码反汇编、指令与操作数格式化 |
| `io.asm` | Linux 系统调用、十六进制格式化、有界输出捕获、命令/地址输入 |
| `tui.asm` | ANSI 分区仪表盘、寄存器高亮、内存监视和历史摘要 |
| `constants.inc` | 寄存器编号、容量、状态与标志掩码 |

## 3. 寄存器和状态

`v_regs` 的 8 个 word 按 Intel 编码顺序存放。8 位寄存器是同一存储空间的高低字节：

| 编码 | r16 | r8 |
| --- | --- | --- |
| 000 | AX | AL |
| 001 | CX | CL |
| 010 | DX | DL |
| 011 | BX | BL |
| 100 | SP | AH |
| 101 | BP | CH |
| 110 | SI | DH |
| 111 | DI | BH |

r8 的字节偏移为 `(code & 3) * 2 + (code >> 2)`；r16 的字节偏移为 `code * 2`。例如 AX=1234h 时 AL=34h、AH=12h。写 AH=ABh 后 AX=AB34h。

`v_segs` 按 ES/CS/SS/DS 编码顺序存储四个 word，`v_ip` 为 16 位，`v_flags` 初始 0002h，建模 CF(0)、PF(2)、AF(4)、ZF(6)、SF(7)、DF(10)、OF(11)。TF/IF 可通过 POPF 存储，但当前无硬件中断/陷阱交付（软件 INT 使用虚拟服务）。`v_count` 只统计成功执行的指令。`program_image` 保存初始镜像，`v_memory` 为 1 MiB 当前物理内存，`v_code_ptr` 指向初始 CS 的代码基址。

## 4. 取指与译码

`fetch8` / `fetch16` 在读完所需字节前验证程序边界，成功时更新 IP，失败时 CF=1。`cpu_step` 保存起始 IP，解析 opcode、方向位、宽度位、ModR/M 和立即数；故障时恢复起始 IP，不增加计数。所有支持的写操作都在完整取指后发生。

ModR/M 格式为 `mod[7:6] | reg[5:3] | r/m[2:0]`。mod=11 时 r/m 为寄存器，mod=00/01/10 时为内存：

| r/m | mod=00 | mod=01 / mod=10 |
| --- | --- | --- |
| 000 | BX+SI | BX+SI+disp |
| 001 | BX+DI | BX+DI+disp |
| 010 | BP+SI | BP+SI+disp |
| 011 | BP+DI | BP+DI+disp |
| 100 | SI | SI+disp |
| 101 | DI | DI+disp |
| 110 | disp16 直接地址 | BP+disp |
| 111 | BX | BX+disp |

mod=01 的 disp8 符号扩展，mod=10 的 disp16 按 16 位相加。有效地址在执行前求值。读写 word 采用两个 byte，因此同段 FFFFh 的下一个字节偏移为 0000h。`physical_address` 计算 `((segment << 4) + offset) & 0xFFFFF`，BP 参与的内存有效地址默认 SS，其他默认 DS，段覆盖可改变选择。

内部操作数描述符：0–7 为寄存器；`0x10000 | offset` 为内存；0x20000 为立即数（值存于 R10D）。R14D 保存操作宽度（0=byte，1=word），R12D/R13D 分别为目标/源描述符，R15D 保存 ALU 操作类别。`read_operand` 和 `write_operand` 集中处理位宽和内存映射（`ea_seg` 存本次有效段值），调用时不改变客体 FLAGS。R12–R15 与 RBX 作为宿主 callee-saved 寄存器在 cpu_step 中保存恢复。

## 5. 支持编码表（十六进制）

| Opcode / 扩展 | 含义 |
| --- | --- |
| B0–B7, B8–BF | MOV r8,imm8 / MOV r16,imm16 |
| 88–8B | MOV r/m 与 r，方向及宽度位 |
| A0–A3 | MOV AL/AX 与 moffs16 |
| C6/C7 /0 | MOV r/m,imm |
| 00–05, 08–0D, 10–15, 18–1D | ADD / OR / ADC / SBB（ModR/M 或累加器立即数） |
| 20–25, 28–2D, 30–35, 38–3D | AND / SUB / XOR / CMP（同上） |
| 80/81/83 /0–7 | 立即数 ALU：ADD OR ADC SBB AND SUB XOR CMP；83 为符号扩展 imm8 |
| 84/85, A8/A9, F6/F7 /0 | TEST r/m,r / 累加器立即数 / r/m 立即数 |
| F6/F7 /2, /3 | NOT / NEG |
| F6/F7 /4, /6 | MUL / DIV（无符号） |
| F6/F7 /5, /7 | IMUL / IDIV（有符号） |
| 8C, 8E | 段寄存器 MOV（不允许写 CS） |
| 06/0E/16/1E, 07/17/1F | PUSH/POP 段寄存器（CS 仅 PUSH） |
| 26/2E/36/3E | ES/CS/SS/DS 段覆盖前缀 |
| D0–D3 /4, /5, /7 | SHL / SHR / SAR，次数 1 或 CL |
| A4–A7, AA–AF | MOVS、CMPS、STOS、LODS、SCAS 的 byte/word 形式 |
| F2/F3 | REPNE / REP、REPE 字符串重复前缀 |
| 98, 99, 9C, 9D | CBW、CWD、PUSHF、POPF |
| F5, F8, F9, FC, FD | CMC、CLC、STC、CLD、STD |
| 40–47, 48–4F | INC / DEC r16 |
| FE/FF /0, /1 | INC / DEC r/m8 或 r/m16 |
| 50–57, 58–5F | PUSH / POP r16 |
| 70–7F | 16 种短条件跳转，依据客体 FLAGS |
| E2 | LOOP rel8（CX 递减，FLAGS 不变） |
| EB, E9 | JMP rel8 / rel16 |
| E8, C3 | CALL rel16 / RET |
| 90, F4 | NOP / HLT |

未列出的形式不支持。比如 FF /2（间接 CALL）、/4（间接 JMP）和 /6（内存 PUSH）仍然报告故障；也不支持 C2（RET imm16）、远跳转、远调用、循环移位 ROL/ROR/RCL/RCR、完整硬件中断或其他未列出的指令。v0.7.0 支持 CD imm8 的限定软件服务。

## 6. ALU 与 FLAGS

宿主使用相同位宽的算术指令计算客体结果，然后 `pushfq` 提取真实算术标志，按掩码 08D5h 更新客体 FLAGS。ADC/SBB 在实际运算之前通过 BT 恢复客体 CF；INC/DEC 的掩码 08D4h 保留原 CF。CMP/TEST 不写回，MOV/NOT 不改标志。逻辑指令的 AF 未定义，本项目约定为 0。

MUL 对 8 位形式将 AL×操作数写入 AX；16 位形式将 AX×操作数写入 DX:AX。高半部分非零时 CF、OF 置位，其余未定义标志保留。DIV 以 AX（8 位形式）或 DX:AX（16 位形式）为被除数，写商 AL/AX 和余数 AH/DX。除法先检查除数，再用 32 位除法计算完整商，验证商是否适合客体位宽后才写回，防止宿主除零异常。DIV 的未定义标志保留。新增 IMUL 用符号扩展后乘法并检查结果是否适合有符号低半部，IDIV 使用宿主 64 位运算并检查商范围后写回；详见 [扩展指令](segmented.md)。

## 7. 堆栈与控制流

PUSH/POP 使用 SS:SP 作为逻辑地址，每次移动两个字节，保存/读取小端序 word；PUSH SP 使用原始 8086 递减后的 SP。近 CALL 压入已读完位移的返回 IP，随后加上 rel16；RET 弹出返回 IP。Jcc 读取客体 FLAGS，短相对位移从下一条指令地址开始计算。LOOP 递减 CX 并在非零时跳转，不影响 FLAGS。

## 8. 调试、故障和验证

READY / HALTED / FAULT / WAIT_INPUT 四种状态，故障码区分 opcode、取指、未支持的 ModR/M 扩展、除法错误和非法虚拟中断服务。`r` 使用 10000 条指令的单次预算；达到预算保留 READY。`m` 由 `read_hex16` 解析 1–4 个十六进制字符，再显示 DS:offset 的 16 个字节；`w` 输入 1–5 位物理地址，直接显示 16 个物理字节。读操作不改变客体状态。

原冒烟测试覆盖内置循环、堆栈、分支、复位、加载限制及运行预算。扩展测试使用固定机器码以及新客体示例验证位宽、寻址、ALU、MUL/DIV、故障和内存查看。详见 `tests/extended.sh`。v0.2.0 已在用户 WSL 环境通过原冒烟及扩展测试。v0.3.0 增加汇编器独立测试，当前环境的等价 GNU 汇编构建通过原有及新增测试；本次原始 NASM 编译仍需 WSL/CI 验证。

## 9. 后续接口

v0.3.0 已新增 `build/x86asm`：详见 [自研汇编器设计与语法](assembler.md)。宿主源码仍由 NASM 构建，客体源代码可由自研汇编器独立生成二进制，不需要调用外部 NASM。模拟器 `build/x86studio` 的二进制加载接口保持不变。v0.4.0 已新增只读反汇编、软件地址断点与环形执行历史。反汇编器采用独立表驱动译码，支持当前 CPU 的编码子集；调试器包装 cpu_step，保持 CPU 核心不变。详见 [调试器设计](debugger.md)。13 组新增测试与原三套测试均在等价 GNU 汇编构建中通过，仍需原生 NASM 验收。v0.5.0 已增加可选 ANSI 分区 TUI（`--tui`），读取同一虚拟 CPU 与调试历史，普通模式保持兼容。详见 [TUI 设计](tui.md)。


v0.6.0 同时扩展 CPU、汇编器、反汇编器、调试历史和 TUI，以共享 1 MiB 内存模型并保持原命令兼容。详见 [分段内存与扩展指令](segmented.md)。

## v0.7.0：虚拟中断与外设

CPU 译码 CD imm8 后调用 `devices.asm` 的 `device_interrupt`。虚拟设备维护独立 80×25 文本缓冲区、256 字节键盘 FIFO 和客体退出码。缺键时进入 WAIT_INPUT 并回到原 IP，不计成功指令；注入键盘后恢复 READY。不实现 IVT/IRQ/IRET 或真实 BIOS/DOS。错误服务为故障 05h。详见 [虚拟中断与外设](devices.md)。

## v0.8.0：共享汇编器与源码工作区

IDE 通过 `assemble_buffer` 在同一宿主进程调用原两遍扫描核心；成功返回借用机器码，错误返回行号和诊断。独立 `x86asm` 通过 `assembler_entry.asm` 进入 `assembler_cli`。源码和客体镜像独立，只有成功加载才会替换当前客体；新客体重置断点与历史。详见 [IDE 设计](ide.md)。

## v0.9.0：高级调试与逆向执行

`dbg_step` 在每次有效执行尝试前调用 `adv_capture`，保存完整客体状态，执行之后更新历史并比较物理字节监视点。`advanced.asm` 维护32个快照槽，`adv_reverse` 恢复状态并截断已撤销的历史。CPU 的近 CALL/RET 处理增加调用跟踪钩子，其他指令核心逻辑保持；独立汇编器及共享源码编辑逻辑不变。高级运行使用同一个执行循环，并保留断点、监视点、故障、等待输入和10000条预算。状态编辑、输入注入与新程序加载明确划定逆向边界。详见 [高级调试器](advanced.md)。
