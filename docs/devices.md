# v0.7.0 — 虚拟中断与外设

## 1. 功能定位

在 v0.6.0 的 1 MiB 分段内存和 8086 指令子集上新增 `INT imm8` 指令及一个纯汇编虚拟设备模块 `src/devices.asm`。它提供**教学用 BIOS/DOS 服务子集**，不是在虚拟机中运行真实 BIOS 或 DOS。客体机器码始终由虚拟 CPU 解释执行，不直接执行宿主系统调用，不访问宿主文件、键盘设备或真实 I/O 端口。

```mermaid
flowchart TD
    A[Guest source .asm] --> B[x86asm: encode CD imm8]
    B --> C[cpu.asm: fetch and decode INT]
    C --> D[devices.asm: dispatch vector and AH]
    D --> E[Private 80 x 25 screen buffer]
    D --> F[256-byte guest keyboard FIFO]
    D --> G[Guest state and exit code]
    E --> H[TUI VGA preview / v detailed view]
    F --> I[WAIT_INPUT / k queue / r or s resume]
    G --> H
```

- `device_interrupt(EDI=vector)`：返回 EAX=0（成功）、1（不支持或参数非法）、2（等待键盘输入）。成功计入一次客体指令；错误回滚 IP 并报告故障 05h；等待时回到 INT 的起始 IP，状态 `WAIT_INPUT`，不增加 `COUNT`。无完整的中断栈帧、向量表查询或 IRET。运行预算仍为每次 10000 条成功执行指令；等待立即结束当前运行，不忙轮询。
- `device_reset`：由 `cpu_reset` 调用，清空 80×25 字符缓冲、复位光标、清空键盘 FIFO 和客体退出状态。`x` 仍保留断点及监视地址。
- `device_keys`：宿主调试命令 `k` 后读取一行并放入客体 FIFO；只接受可打印 ASCII（20h–7Eh），忽略 CR（兼容 CRLF），在末尾附加一个 CR（0Dh）。空行也会注入 CR；最多 255 个 ASCII 字符加 CR。整行超过剩余容量、含非法字符或未以换行结束则拒绝，不会部分入队。
- `device_show`：`v` 显示虚拟屏幕至最后一个非空行，去掉每行末尾空格；全空显示 `(blank)`。附带光标行列（十六进制，从 0 开始）及 FIFO 字节数（十六进制）。
- `device_preview`：仪表盘第 22 行展示最后一个非空行的前 50 字符及队列长度，`v` 进入完整详细视图，`t` 返回仪表盘。

键盘等待属于正常执行状态，不是故障。输入 `k` 并成功排队后 CPU 转为 READY，需要再输入 `r` 或 `s` 执行原来的 INT。如果该地址有断点，重试可能再次命中；再 `r` 可越过当前断点一次。历史记录等待尝试，起止 IP 相同，COUNT 不变。连续运行仍只在停下时刷新界面；单步可以观察每个 INT 的影响。

## 2. 支持的服务

| 中断 | AH/参数 | 行为及返回 |
| --- | --- | --- |
| `INT 10h` | AH=00h, AL=03h | 清空文本屏幕并把光标置于 (0,0)；其他模式报错 |
| `INT 10h` | AH=02h, BH=0, DH=行, DL=列 | 设置光标（行 0–24、列 0–79）；非法坐标或非零页报错 |
| `INT 10h` | AH=03h, BH=0 | DH/DL 返回光标行列，CX=0607h 为固定的教学光标形状 |
| `INT 10h` | AH=0Eh, AL=字符 | Teletype 输出；单页 ASCII 模型，忽略 BH/BL 的页/颜色信息 |
| `INT 16h` | AH=00h | 消费一个键；AX 低字节为 ASCII、高字节固定为 00h；队列为空则等待 |
| `INT 16h` | AH=01h | 非消耗式键盘查询；有键时 ZF=0，AX 同上；无键时 ZF=1，AX 不变 |
| `INT 21h` | AH=01h | 取一个键至 AL 并回显至虚拟屏幕；队列为空则等待，AH 保留 |
| `INT 21h` | AH=02h, DL=字符 | 输出字符，AL=DL |
| `INT 21h` | AH=09h, DS:DX=字符串地址 | 扫描最多 4096 字节，直到 `$`，不输出终止符；成功 AL=24h，缺终止符则故障且不输出部分字符串 |
| `INT 21h` | AH=4Ch, AL=退出码 | HALTED，记录客体退出码 00h–FFh，不影响宿主退出码 |
| `INT 20h` | 无 | 简化的客体退出，退出码 00h |

只支持 `CD imm8` 软件中断编码。其他向量、功能号、非法参数统一故障 05h。除键盘查询明确设置 ZF 外，服务不改变 FLAGS；除表中列出的寄存器外不改变通用寄存器或段寄存器，SP 不因这些服务改变。客体退出后仍可使用调试器查看屏幕、寄存器、内存、历史，`q` 才退出宿主程序。

## 3. 屏幕及输入模型

80×25 共 2000 个字节，光标内部为 0–1999 的线性索引。CR（0Dh）回到本行首，LF（0Ah）下移一行并保持列，BS（08h）向左一列（行首不动、不擦除），BEL（07h）忽略。打印可见字符后光标前进，到行尾自动换行；进入屏幕底部之外时向上滚动一行。其他控制字节和非 ASCII 字节显示为 `?`，不允许客体输出构造宿主终端转义序列。屏幕为独立缓冲区，**没有映射到 B800:0000h**，不支持颜色属性、图形模式、真实 VGA 寄存器或直接显存写入。

键盘为 256 字节环形队列，head/tail 按 8 位回绕，count 明确区分满/空。模拟键盘并非宿主 raw 键盘驱动，没有真实扫描码、扩展键、组合键或中断请求。输入中文、多字节 UTF-8 等均不受支持。DOS 字符串通过原有 `mem_read8(DS, offset)` 读取虚拟内存，支持 16 位偏移和 20 位物理地址回绕；先检查终止符再渲染，避免错误后的部分屏幕修改。

## 4. 自研汇编器与反汇编器

`x86asm` 支持 `int 0x10`、`int 10h`、`int 16` 等 0–255 的立即数，发出 `CD` 加一个向量字节（十进制 16 等于 10h）。负数、越界值及额外操作数报错。新增单字符字面量：`mov al,'A'`、`mov al,'a'`、`db 'H','i',13,10`；大小写保持，支持单个可打印 ASCII，单引号本身用数字 39 表示，不支持多字符字符串或转义序列。反汇编显示如 `0004: CD 10 | INT 10h`；截断指令仍使用 DB 回退。

## 5. 答辩演示

```bash
make clean && make test
./build/x86asm examples/dos_greet.asm build/greet.bin
./build/x86studio --tui --segmented build/greet.bin
```

按顺序输入（每行回车）：

```text
r
v
k
Student
r
v
```

第一次运行停在 `INT 21h / AH=01h`，状态 `WAIT_INPUT`；`v` 显示 `Name:`；键入 Student 后排队八字节（七个 ASCII 字符加 CR），再次运行至退出，虚拟屏幕为：

```text
Name: Student
Hello, Student
```

`GUEST EXIT CODE=00`（普通模式）或 `STATUS=HALTED EXIT=00`（仪表盘）；`m` 后输入 `0200` 查看数据段名字的 ASCII 字节 `53 74 75 64 65 6E 74`（最大保存 32 字符；多余输入仍回显并读到 CR）。`t` 返回仪表盘、`h` 查看历史、`x` 复位（屏幕和队列也清空）、`q` 退出。

其他示例：

- `./build/x86studio --tui --segmented build/self/bios_hello.bin`：`r`、`v`，在第 1 行第 4 列开始显示 `Hi, x86!`，光标到 `01/0C`，CX=0607h。
- `./build/x86studio --segmented build/self/keyboard.bin`：`r`、`h`、`k`、`Q`、`r`、`v`；BX 保存空队列查询时的 FLAGS=0042h，DX=0051h，剩余一个 CR。

## 6. 测试与兼容性

`tests/devices.sh` 新增 33 组：分别运行独立客体汇编器和自研汇编器生成的三个示例，验证机器码、字符字面量、阻塞式客体读/非阻塞查询、FIFO 边界与回绕、空行、复位、客体退出、DS 字符串地址回绕、缺少终止符、光标范围、滚屏、控制字符过滤、错误中断、截断指令及 80×24 TUI。原六套测试继续执行。当前使用 GNU assembler Intel 语法临时等价构建完成七套测试，尚未在 NASM 原生构建环境执行；请以本地 WSL/CI 的 `make clean && make test` 作最终验收。运行时没有引入高级语言或外部库。

后续 v0.8.0 规划一体化开发入口、编辑源代码、汇编与运行的整合。当前依旧使用 `x86asm` 和 `x86studio` 两个可执行程序。
