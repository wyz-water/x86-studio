# Changelog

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
