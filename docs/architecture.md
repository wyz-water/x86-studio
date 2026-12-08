# x86 Studio — 初始架构设计

## 1. 目标与边界

宿主为 x86-64 Linux，使用 NASM 语法编写 ELF64 程序，通过 `syscall` 调用内核。客体为 8086 指令子集，代码从偏移 0000h 开始执行。客体机器码存放在数据内存，不调用或跳转到宿主可执行代码。

当前采取 64 KiB 平坦内存，而非真实 8086 的 20 位分段寻址；CS、DS、SS、ES 不单独建模。所有数据操作为 16 位寄存器，堆栈读写按 16 位偏移回绕。加载区限制为 32 KiB，以便普通示例的代码与栈保持分离；暂不做代码写保护或栈溢出诊断。取指必须位于最初的加载区内。HLT 是模拟器终止状态，不模拟真实中断唤醒。

## 2. 系统模块

```mermaid
flowchart TD
    A[Guest ASM source] --> B[NASM - external tool in v0.1]
    B --> C[Raw 16-bit binary]
    C --> D[Assembly loader / main.asm]
    D --> E[Guest memory and CPU / cpu.asm]
    E --> F[Fetch and decode]
    F --> G[Execute and update state]
    G --> H[Registers / flags / stack]
    H --> I[Terminal debugger / main.asm + io.asm]
    I --> E
```

正式版本计划将外部 NASM 的客体汇编步骤扩展为项目自研汇编器。宿主程序本身仍然由 NASM 构建。

| 文件 | 职责 |
| --- | --- |
| `main.asm` | `_start`、参数处理、二进制加载、运行控制与状态展示 |
| `cpu.asm` | 客体状态、复位、指令取指/译码/执行、算术标志和堆栈 |
| `io.asm` | 终端输入、字符串输出、定长十六进制格式化 |
| `constants.inc` | 寄存器编号、容量、状态码和标志掩码 |

## 3. 客体状态

寄存器在 `v_regs` 中按 Intel 三位寄存器编码顺序存储：

| 编码 | 寄存器 |
| --- | --- |
| 000 | AX |
| 001 | CX |
| 010 | DX |
| 011 | BX |
| 100 | SP |
| 101 | BP |
| 110 | SI |
| 111 | DI |

`v_ip` 为 16 位程序计数器。`v_flags` 初始值 0002h（保留位 1），建模的算术标志包括 CF(0)、PF(2)、AF(4)、ZF(6)、SF(7)、OF(11)。未建模完整 FLAGS 的控制位与所有保留位行为。

`program_image` 保存原始载入文件，`v_memory` 保存客体当前可变内存。`cpu_reset` 清空寄存器及内存，从镜像重新加载，设置 SP=FFFEh、IP=0、FLAGS=0002h。`v_count` 记录成功完成的指令数，故障不计数。

## 4. 指令编码

| Opcode（十六进制） | 功能 |
| --- | --- |
| B8–BF | MOV r16, imm16（立即数低字节在前） |
| 89 / 8B | MOV r/m16, r16 / MOV r16, r/m16 |
| 01 / 03 | ADD 的两个方向编码 |
| 29 / 2B | SUB 的两个方向编码 |
| 39 / 3B | CMP 的两个方向编码 |
| 31 / 33 | XOR 的两个方向编码 |
| 40–47 / 48–4F | INC / DEC r16 |
| 50–57 / 58–5F | PUSH / POP r16 |
| EB | JMP rel8 |
| 74 / 75 | JE / JNE rel8 |
| 72 / 73 | JC / JNC rel8 |
| 90 / F4 | NOP / HLT |

对于包含 ModR/M 的指令，目前只接受 mod=11（寄存器直接形式），不支持 mod=00/01/10 内存形式。对于相对跳转，目标地址为读完位移后的 IP 加上符号扩展后的 rel8，结果按 16 位截断。

例如 `01 D8`：

```text
Opcode = 01h         ADD r/m16, r16
ModR/M = 11011000b
         11 011 000
         |  |   +-- AX (destination)
         |  +------ BX (source)
         +--------- register-direct mode
```

运行该指令时，虚拟 AX 与 BX 从状态内存读出，宿主执行 16 位加法，结果写回虚拟 AX。宿主 `pushfq` 提取算术状态位，再通过掩码更新虚拟 FLAGS。CMP 只更新 FLAGS，不写回目标。INC/DEC 保留客体 CF；XOR 的 AF 在真实架构中未定义，本项目约定清零。PUSH SP 采用原始 8086 的递减后 SP 值。

## 5. 故障与运行控制

状态：READY / HALTED / FAULT。非法 Opcode、取指超出加载区、未支持的 ModR/M 寻址方式会暂停虚拟 CPU，并将 IP 恢复至发生故障的指令起点。`x` 可恢复到初始状态。

连续运行使用 10000 条指令的单次预算，避免无限循环占用终端；达到预算时保持 READY，可以再次运行或单步执行。该预算不模拟 CPU 时钟。

## 6. 下一阶段开发接口

下表为后续模块规划，并非本版本已存在的文件或接口。

| 计划模块 | 拟实现内容 |
| --- | --- |
| assembler.asm | 两遍汇编、标签地址、寄存器/立即数解析、错误行号 |
| disassembler.asm | 使用同一套编码规则输出指令助记符 |
| debugger.asm | 断点表、执行历史、地址与内存检查 |
| ui.asm | ANSI 转义序列、分区显示、寄存器变化高亮 |

优先扩展 `cpu.asm` 的 CALL/RET、立即数算术和内存寻址，并在每增加一种指令后编写机器码测试。后续再拆分模块，避免初始目录中出现大量无实际功能的占位文件。
