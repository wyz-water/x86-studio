# 综合实验中心（v1.0.0）

默认分段模式 CS=1000h、DS=2000h、SS=4000h、ES=3000h。下表物理地址以初始 DS=2000h 为例；如程序修改段地址，应按实际段寄存器计算。所有实验使用 `x86asm` 生成真实机器码，再由汇编实现的 CPU 执行。界面上的预期值仅为对照。

| 文件 | 实验 | 预期结果 | 操作建议 |
|---|---|---|---|
| bubble_sort.asm | 五个无符号字冒泡排序 | 20200h: 01 00 02 00 03 00 04 00 05 00 | 设置监视点；运行、单步观察交换；最终 AX=0001 |
| binary_search.asm | 有序数组二分查找 | AX=0005；20220h: 05 00 | 找 21 的零基索引；修改 `mov dx, 21` 试找不存在的数，预期 FFFF |
| fibonacci.asm | 前十项斐波那契 | 0,1,1,2,3,5,8,13,21,34；AX=0037 | 分别查看 20200h 与 20210h |
| gcd.asm | 欧几里得算法 | AX=0015，252 与 105 的最大公约数为 21 | 单步观察 DIV 的商与余数 |
| reverse_string.asm | 原地反转 ASCII 字符串 | EDCBA；20200h: 45 44 43 42 41 | 运行后查看屏幕和内存 |
| calculator.asm | 单位数加法计算器 | 输入 7+8，屏幕第二行 =15，退出码 00 | 运行至 WAIT_INPUT；键盘输入 7+8，注入，再运行；错误输入退出码 01 |

其它精选实验：sum.asm（求和）、factorial.asm（阶乘）、segments.asm（分段别名与 20 位地址回绕）、dos_greet.asm（交互输入输出）、reverse_demo.asm（回滚内存与外设）、nested_calls.asm（调用栈）。另有 branch、flags、keyboard、memory、muldiv、segstack、signed、strings、bios_hello 等示例。正式发布包共 21 个外部示例，用户新增文件也可从桌面端加载；CLI 的内嵌菜单仍为 13 项。

## CLI 与桌面端对照

```bash
make test
./build/x86asm examples/bubble_sort.asm build/bubble.bin
./build/x86studio --segmented build/bubble.bin
```

依次输入 `r`、`w`、`20200`、`q`（每项回车）。桌面端选择同一示例，“汇编并加载”→“运行”，物理内存输入 `20200`→“查看”，应得到相同字节。`tests/labs.sh` 在自研汇编与外部 NASM 两种客体构建路径下各运行 10 组，共 20 组。

## 局限

计算器只接受一位十进制数字、加号、一位数字、CR，支持结果 0–18，不是任意表达式解释器。例程全部使用受限 8086 指令与教学型中断服务，不代表可运行任意 DOS 程序。
