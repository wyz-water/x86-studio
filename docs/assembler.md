# x86asm 自研汇编器设计与语法（v0.8.0）

## 1. 设计目标与边界

`src/assembler.asm` 是共享的 x86-64 汇编器模块，独立 CLI 通过 `src/assembler_entry.asm` 的 ELF64 入口和 Linux syscall 读写文件；IDE 直接调用同一模块。它自身负责解析 8086 子集的源代码、查找符号、生成真实机器码，不调用 NASM 进程或其他高级语言程序。生成的 `.bin` 是客体代码，由 `x86studio` 软件模拟执行，不能直接作为 Linux 可执行程序运行。

```bash
make
./build/x86asm examples/factorial.asm build/factorial.bin
od -An -v -tx1 build/factorial.bin
./build/x86studio build/factorial.bin
```

CLI 要求两个参数：输入 `.asm` 文件和输出 `.bin` 文件。两个文件必须不同；父目录需已存在。成功返回 0 并打印 `OK: assembled guest machine code.`；失败返回 1。语法和编码错误在 stderr 显示源文件行号。在两遍汇编成功前不打开输出文件。成功后可覆盖既有普通输出文件；文件系统写入失败不提供原子替换保证。通过 Linux x86-64 的 fstat 检查输入和输出是否为同一个 inode（包括符号链接或硬链接），防止误覆盖源文件。

## 2. 两遍扫描流程

```mermaid
flowchart TD
    A[Read source] --> B[Pass 1: tokenize and parse]
    B --> C[Record label offsets and instruction lengths]
    C --> D[Pass 2: parse again]
    D --> E[Resolve label targets and encode displacement]
    E --> F[Validate size and emit raw bytes]
    F --> G[Write binary file]
    G --> H[Virtual CPU: fetch decode execute]
```

- 第一遍从 PC=0 开始扫描每行。遇到标签时保存当前 PC；按确定的编码形式计算长度，跳转目标的位移暂时置零。非跳转指令在两遍中执行同一编码逻辑。
- 第二遍从 PC=0 重新扫描。标签必须与第一遍记录的地址一致。通过符号表查找跳转目标，根据下一条指令地址计算相对位移，检查范围并写入机器码。最后验证两遍长度一致。
- `JMP` 默认 rel16；显式 `short` 采用 rel8。Jcc 和 LOOP 固定 rel8，CALL 固定 rel16。常用字立即数 ALU 指令固定使用 81h 等完整宽度编码，不做自动缩短，避免第一遍和第二遍的指令长度变化。

## 3. 核心模块（均在 assembler.asm）

| 函数 | 职责 |
| --- | --- |
| `_start` / `assemble_pass` | 文件读取、两遍扫描、输出写入 |
| `next_token` | 跳过空白和注释；单词、标点切分、ASCII 小写化 |
| `lookup` / `parse_number` | 助记符、寄存器查表与数字解析 |
| `define_symbol` / `find_symbol` | 全局标签记录、重复定义检查、查找与两遍一致性检查 |
| `parse_operand` / `parse_memory` | 操作数类型、位宽、8086 有效地址计算 |
| `parse_two` / `parse_one` | 参数数量、宽度推导与组合校验 |
| `encode_instruction` | MOV、ALU、控制流等编码分派 |
| `emit8` / `emit16` / `emit_rm` | 机器码输出、小端序与 ModR/M 字节 |
| `fail_line` | 输出十进制源文件行号与诊断信息 |

源文件最大 256 KiB，不允许 NUL 字节；机器码必须为 1–32768 字节；最多 1024 个标签；每个标识符或单词最长 63 字符。操作数结构为五个 dword：类型、位宽、寄存器/ModR/M 编码、位移或立即数、位移字节数。符号表每项 68 字节，前 64 字节存放以 NUL 结尾的标签名称，后 4 字节保存 PC 偏移。源码和输出缓冲区均静态分配，使用显式容量检查。

## 4. 支持的语法

一行包含可选的一个或多个全局 `label:`、一条指令或一条伪指令，分号开始行尾注释。允许空行、空格、Tab、LF 或 CRLF；助记符、寄存器和标签均不区分 ASCII 大小写。标签以字母或下划线开头，其余字符只能是字母、数字或下划线。

| 类型 | 例子 / 规则 |
| --- | --- |
| 16 位寄存器 | AX CX DX BX SP BP SI DI |
| 8 位寄存器 | AL CL DL BL AH CH DH BH |
| 段寄存器 | ES CS SS DS（只允许受支持的 MOV/PUSH/POP 组合） |
| 段覆盖 | `[es:bx+si]`、`word [ss:bp]`、`es rep movsb` |
| 数字 | `123`、`0x1234`、`1234h`、`0FFh`，可有正负号；十六进制后缀写法必须以数字开头 |
| 单字符立即数 | `'A'`、`'a'`、`' '`（单可打印 ASCII，大小写保留；单引号用数字 39） |
| 立即数范围 | byte: -128..255；word: -32768..65535 |
| 内存 | `[0x2000]`、`[bx]`、`[bp]`、`[si]`、`[di]`、`[bx+si]`、`[bx+di]`、`[bp+si]`、`[bp+di]` |
| 位移 | `[bx+si-2]`、`[bp+di+256]`、`[0x2000+bx]`；最多一个数值项；支持 -32768..65535 |
| 宽度 | 与寄存器配对时推导位宽；内存立即数或单操作数内存需要 `byte [..]` 或 `word [..]` |
| 跳转 | `jmp label`、`jmp short label`、`call label`、`jne label`、`loop label`；目标可用标签或非负数值绝对偏移 |
| 伪指令 | `bits 16`、`org 0`（在发出字节前）、`db 1,2,3`、`db 'H','i'`、`dw 0x1234,-1` |

指令族：MOV；ADD、OR、ADC、SBB、AND、SUB、XOR、CMP、TEST；INC、DEC、NOT、NEG、MUL、DIV；PUSH、POP（仅 r16）；JMP、CALL、RET、LOOP；16 种 Jcc 及常用同义助记符；NOP、HLT、INT imm8；CBW/CWD、SHL/SHR/SAR（SAL 同义）、STC/CLC/CMC/CLD/STD、MOVSB/W、CMPSB/W、STOSB/W、LODSB/W、SCASB/W 及 REP/REPE/REPNE。二操作数允许寄存器与寄存器、寄存器与内存、内存与寄存器、寄存器/明确宽度内存与立即数，实际编码受指令语义限制；禁止内存到内存、8/16 位宽度不匹配等组合。MUL/DIV 使用隐含累加器语义。

不支持：宏、`%include`、多字符字符串数据、EQU/TIMES、复杂算术表达式、局部标签、标签作普通立即数或内存地址、远跳转和远调用、32/64 位客体模式、重定位/链接、未实现的 CPU 指令。它不是完整 NASM 替代品。

## 5. 编码实例与答辩要点

```asm
bits 16
mov ax, 5
mov bx, 3
add ax, bx
hlt
```

机器码：`B8 05 00 BB 03 00 01 D8 F4`。

`ADD AX,BX` 采用 Opcode 01h 和 ModR/M D8h。D8h = `11 011 000`，mod=11 表示寄存器寻址，reg=011 表示 BX，r/m=000 表示 AX。立即数 0005h 按低字节在前发出 `05 00`。

```asm
start: jmp short done
       nop
done:  hlt
```

第一遍：`start=0000h`、`done=0003h`；第二遍：位移 `0003h - 0002h = 1`。机器码为 `EB 01 90 F4`。向后跳转使用有符号位移，rel8 范围为 -128..127。

例如 `MOV AX,[BX+SI-2]` 的编码为 `8B 40 FE`：8Bh 为 MOV r16,r/m16；ModR/M 40h = `01 000 000`，mod=01 表示 disp8，AX 是 reg 字段，BX+SI 是 r/m 字段；FEh 表示 -2。CPU 译码时再将其符号扩展并计算地址。

## 6. 验证方式

`make test` 先构建外部 NASM 示例和两个宿主程序，再用自研汇编器构建 `build/self/*.bin`，运行原冒烟、23 组扩展指令和 37 组汇编器测试。精确字节测试采用固定的人工机器码预期值；端到端测试检查虚拟 CPU 的寄存器、FLAGS、堆栈与内存结果；错误测试验证诊断、非零退出和旧输出保留。

当前交付环境使用等价 GNU assembler Intel 语法进行宿主构建和测试，所有三套测试均通过。原始 NASM 版本请在 WSL/CI 中执行 `make clean && make test` 作最终验收。


新增语法的机器码与边界测试见 `tests/segmented.sh`。移位次数只允许 1 或 CL；不支持 MOV CS、POP CS 和多操作数 IMUL。字符串前缀语法为 `rep movsb`、`repe cmpsw`、`repne scasb`，可在前面写段覆盖（例如 `es rep movsw`）。详细语义见 [分段内存与扩展指令](segmented.md)。

## v0.7.0 补充

`int 10h` 发出 `CD 10`，中断向量须为 0–255 的立即数。单字符字面量可用作数值操作数或 DB/DW（例如 `mov al,'H'` → `B0 48`），不支持多字符字符串与转义。详细服务语义见 [虚拟外设](devices.md)，专项测试见 `tests/devices.sh`。

## v0.8.0：内置汇编器 API

`assemble_buffer` 接收源码地址和长度，返回机器码或诊断行号，不退出进程。每次构建重新初始化符号表。参见 [IDE 设计](ide.md)。
