# Minato 课程设计答辩演示剧本（`DEMO_GUIDE.md`）

运行以下命令可一键重新生成全套演示文件（已生成至 `test_fixtures/generated/`）：

```powershell
python test_fixtures/gen_fixtures.py
# 若需要额外生成 200 MB 大文件用于断点续传极限演示：
python test_fixtures/gen_fixtures.py --large
```

## 演示前准备

启动本机无板模拟 Agent（已内置 UDP `:9002` 自动发现）：

```powershell
New-Item -ItemType Directory -Force -Path C:\tmp\lab_sandbox\userdata | Out-Null
.\agent\bin\rk-xferd.exe --sim --root C:\tmp\lab_sandbox --workdir /userdata --ctrl 127.0.0.1:9000 --data 127.0.0.1:9001 --discover :9002
```

打开 `Minato` PC 客户端即可进入以下演示流程：

| 步骤 | 演示内容 | 使用样本目录 / 文件 | 预期看点 |
| :--- | :--- | :--- | :--- |
| 1 | **局域网自动检测与仪表盘** | 顶栏雷达图标 | 自动发现本机 `127.0.0.1:9000`（`SIM` / `aarch64`），点击一键连接后显示 RTT、IP、网口与低饱和蓝磁盘空间条 |
| 2 | **ELF 架构检测** | `01_elf_arch/` | 拖入/上传 `pc_build_wrong_x86_64.elf` 或 `legacy_tool_i386.elf` 弹出红色不匹配提示；`cortex_a7_sensor_arm32.elf` 与 `router_tool_mips_be.elf` 给出注意提醒；`rk3588_led_blink_arm64.elf` 正常放行并显示 `ARM64` 标；`deploy_readme.txt` 不误报 |
| 3 | **高速快传、中文路径与吞吐曲线** | `02_transfer_speed/` | 上传 `firmware_pkg_32mb.bin` 展示蓝色进度条、实时速度、ETA 与 60s 吞吐曲线尖峰；上传 `中文名称与空格 实验报告.txt` 验证无乱码、无注入 |
| 4 | **多级目录拖拽上传** | `06_drag_folder_demo/` | 直接从资源管理器将该文件夹拖入左栏，批量发起上传队列 |
| 5 | **哈希校验对比（含 1-bit 翻转）** | `03_hash_verify/` | 上传 `verify_same_a.bin` 与 `verify_diff_1bit_tampered.bin`：选中相同内容文件点「对比校验」显示 `HASH MATCH`；选中仅差 1 bit 的两个文件显示 `HASH MISMATCH` 红框；可与 `HASH_MANIFEST.txt` 交叉核对 |
| 6 | **进程与端口管理 + 安全保护** | 底部「进程与端口」Tab | 搜索/筛选「仅端口占用」查看 `rk_tcp_lab (TCP :8080)`；`PID 1` 与 `rk-xferd` 自身显示加锁“受保护”；尝试结束 `dropbear` 触发高危确认 |
| 7 | **内核模块（`.ko`）加载/卸载与 dmesg** | `05_kmod_sim/` | 上传 `rk_led_driver.ko` 后右键“加载内核模块 (.ko)”，填参数 `debug=1` 点击加载 → 列表新增该模块且底部高亮 `[SIM]` `dmesg` 新增行；再点击卸载完成闭环 |
| 8 | **实时输出与强杀（真机/Linux 环境）** | `04_runner_demo/` | 在真实 RK3588 或 WSL2/Linux 下运行 `demo_stdout_stderr.sh` 查看 `stdout`/`stderr` 分色输出与导出日志；运行 `demo_ignore_sigterm.sh` 演示“停止 TERM”超时提示后“强杀 KILL”彻底终止 |
| 9 | **应用品牌与关于页** | 左上角 Logo | 点击左上角 Logo 弹出「关于 Minato」窗口，展示课程信息、技术架构与 GitHub 仓库一键复制/打开 |
