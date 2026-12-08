# v0.10.0 桌面可视化工作台

这是 v0.9.0 纯汇编核心的本地桌面客户端，不是浏览器静态演示，也不含 HTTP 服务或数据库。界面使用 Electron、HTML、CSS、JavaScript；所有客体汇编、反汇编、CPU 执行、内存读写、断点、外设和逆向回滚仍由 NASM 编写的原程序实际完成。JavaScript 仅管理子进程、解析输出及渲染界面。

## Windows + WSL2（推荐）

1. 保留原项目 `.git`，将新版文件覆盖到项目根目录。已有项目在 Windows 磁盘，例如 `D:\x86-studio\x86-studio`，不要放在 WSL 专用 Linux 文件系统内使用 Windows Electron。Ubuntu-22.04 内需已安装 `nasm binutils make`。
2. 在 WSL 终端执行 `make clean && make test`（九套原有测试），确保原始 NASM 编译通过。
3. 安装 **Windows 版 Node.js LTS**（https://nodejs.org/），重新打开 Windows CMD。执行 `node -v`、`npm -v` 检查。不要在 WSL 终端安装 Windows 前端依赖。
4. 双击项目根目录 `launch-desktop.cmd`；第一次需要联网下载 Electron。或者在项目根目录的 Windows CMD 执行 `cd desktop`、`npm install`、`npm start`。
5. 窗口自动选择 sum.asm、自研汇编并加载。WSL 名称默认 Ubuntu-22.04；不一致时通过 `wsl -l -v` 查到正确名称并修改界面，重新点击“汇编并加载”。Linux x86-64 原生环境亦可通过 npm 启动（不使用 WSL）。

WSL 依赖官方 `wsl.exe -d Ubuntu-22.04 --cd <Windows绝对项目路径> --exec ...`，不经 shell。默认构建目标只有 `build/x86studio build/x86asm`，额外自定义示例不会被自动汇编。`build/desktop-*` 是临时文件，退出或重新加载后清理。运行期间不要执行 make clean。若旧 WSL 不支持 --cd，请更新 WSL；若驱动器没有挂载，确认项目在 WSL 可访问的 Windows 磁盘。安装完成且 WSL 工具齐全后，运行可离线完成。

## 答辩演示

- sum.asm：汇编加载，点击 F5 运行，AX=000F；点击反汇编行圆点设置断点（0006），复位、运行、F7 单步、F8 回退。断点配置跨复位保留；新客体清除断点。
- reverse_demo.asm：选择后汇编加载，物理地址填 20200，点击查看、监视，运行。监视点命中时内存 34 12，回退后恢复 00 00。再运行、清除监视、运行，虚拟屏幕显示 A；回退两次，屏幕恢复。
- dos_greet.asm：选择后汇编加载（分段模式），运行至 WAIT_INPUT，虚拟键盘输入 Student、注入，再运行，虚拟屏幕显示问候信息。
- nested_calls.asm：单步到 CALL，使用跨过/步出，查看调用栈；教学单步查看实际记录。也可在调试控制台导出最近32条实际执行历史。
- 自定义：新建或打开源码，编辑 ASCII 源码，点击汇编并加载。若失败，日志显示真实汇编器错误；修改后再次汇编。不允许未加载的编辑内容误用于当前客体；旧客体在汇编失败时保留但前端要求成功加载才重新开放操作。

所有按钮发送原有调试命令，控制台支持一行式输入，例如 `s`、`r`、`z`、`b 0006`、`w 20200`、`m 0200`、`y 20200`、`e AX 1234`、`f 20200 FF`、`k Student`。不是宿主 Shell；不允许任意执行系统命令。`q/i/t` 等模式切换不暴露，直接使用桌面编辑器或关闭窗口即可。

## 通信和安全边界

- `src/main.asm` 新增 `--desktop-bridge` 开关，普通模式行为不变。主命令循环在原提示符后输出 RS + `X86-READY` + US（ASCII 30/31），用于分隔完整响应；不启用 ANSI TUI 或内置 IDE。桌面每次执行一条完整命令，等待标记后才发送下一条。没有新服务器或端口。
- `desktop/bridge.cjs` 使用参数数组启动 `make`、`x86asm`、`x86studio`，不通过 shell 执行用户输入。汇编时创建受限的临时源码和客体文件；核心仅模拟客体，不把客体机器码当宿主指令执行。前端每次读取真实 `p/u/w/h/j/v/l` 输出。FLAGS 位显示和地址进位只是显示转换，不进行 CPU 运算。
- Electron 开启 contextIsolation、sandbox、webSecurity，禁用 renderer Node 集成；preload 暴露有限 IPC 方法，校验 sender；禁用网络连接和外部导航，输出使用 textContent。
- 连续运行仍受核心 10000 条预算限制，操作结束后刷新，不是逐时钟动画。回滚最多32次，寄存器/内存编辑及注入键盘会建立回滚边界。界面显示当前最多8条反汇编、16字节物理内存、32条历史，输入支持 ASCII。代码编辑器为带行号的普通文本编辑器。无独立 exe 安装包，仍依赖 WSL 和 Node/Electron。
- 本版本核心保留 v0.9.0 banner，以保证现有测试及 CLI 兼容；桌面版本为 v0.10.0。没有修改 CPU、assembler、debugger、advanced、devices 等核心算法。

## 开发验证

`cd desktop && npm test` 运行 Node 内置测试（无需 Electron），依赖已构建的汇编程序。Windows 上使用 npm 时默认走 WSL；Linux 使用原生 ELF。原有测试仍用 `make test`。原生 NASM 与 Windows Electron/WSL 的最终联调需在目标电脑验收。

本次验证：九套原测试与六组 Node 适配器集成测试均在 Linux 等价 GNU 汇编构建中通过；另使用 Chromium 内存测试页面连接真实 Linux 汇编进程，验证断点、单步、逆向、切换示例、键盘及显示器交互。未安装 Electron，未实测 Windows/WSL 进程连接、原生文件对话框或安装脚本。
