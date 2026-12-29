<p align="center">
  <img src="client/assets/images/app_logo.png" width="88" height="88" alt="Minato Logo" />
</p>

<h1 align="center">Minato</h1>

<p align="center">
  面向 RK3588（Buildroot Linux）的双栏快传与实验控制工作台<br />
  <sub>河北大学嵌入式开发课程设计作品 · Flutter Desktop + Go 零依赖静态守护进程</sub>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-111111.svg" /></a>
  <img alt="Client: Flutter Desktop" src="https://img.shields.io/badge/Client-Flutter%20Desktop-5B7B9A.svg" />
  <img alt="Agent: Go static arm64" src="https://img.shields.io/badge/Agent-Go%20linux%2Farm64%20static-3F3F46.svg" />
</p>

---

## 目录

- [项目简介](#项目简介)
- [核心特性](#核心特性)
- [系统架构与目录结构](#系统架构与目录结构)
- [快速开始](#快速开始)
  - [1. 编译或启动板端 Agent（`rk-xferd`）](#1-编译或启动板端-agentrk-xferd)
  - [2. 启动 PC 客户端（`Minato`）](#2-启动-pc-客户端minato)
  - [3. 生成演示与测试样本](#3-生成演示与测试样本)
- [应用使用指南](#应用使用指南)
  - [连接开发板与局域网自动发现](#1-连接开发板与局域网自动发现)
  - [顶栏仪表盘与窗口操作](#2-顶栏仪表盘与窗口操作)
  - [双栏文件浏览与远端书签管理](#3-双栏文件浏览与远端书签管理)
  - [高速快传、断点续传与吞吐曲线](#4-高速快传断点续传与吞吐曲线)
  - [ELF 架构检测](#5-elf-架构检测)
  - [哈希校验台](#6-哈希校验台)
  - [运行输出与进程强杀](#7-运行输出与进程强杀)
  - [进程与端口管理](#8-进程与端口管理)
  - [内核模块（`.ko`）管理与 `dmesg`](#9-内核模块ko管理与-dmesg)
  - [关于页面与开源许可](#10-关于页面与开源许可)
- [常见问题排查](#常见问题排查)
- [开源许可与第三方组件](#开源许可与第三方组件)

---

## 项目简介

**Minato** 是一款面向日常嵌入式 Linux 开发与课堂实验的桌面工作台，目标硬件为 **ElfBoard ELF 2（RK3588，`aarch64`，Buildroot Linux）**，同时内置 `--sim` 模拟模式，在**没有实体开发板**的情况下也能在 Windows / Linux 上完整联调与演示核心功能。

界面采用克制的**黑白极简桌面风格**，配低饱和雾蓝进度条（浅色默认 `#5B7B9A`，支持深/浅色切换），内置 **Maple Mono v7.9** 等宽字体与等宽数字排版，并采用无边框一体化顶栏。

---

## 核心特性

- **局域网自动发现**：UDP `:9002` 广播探测 + 本机 `/24` 网段 TCP `:9000` 兜底扫描（真实 `handshake` 校验，兼容旧版 Agent 与口令保护板端）。
- **控制 / 数据双通道分离**：大文件高速传输不阻塞目录浏览、仪表盘刷新、心跳与强杀进程。
- **双栏浏览与书签管理**：左栏 PC 本地支持盘符切换与拖拽文件/文件夹批量上传；右栏「目标开发板」严格遵循 POSIX 路径规范，支持 `/` 与 `/root` 默认书签及自定义增删持久化。
- **断点续传与原子落盘**：`256 KB` 二进制分片流式传输（独立 `Isolate` + `100 ms` 节流刷新），`.rkpart` / `.rkmeta` 续传与坏包保护（校验失败不覆盖已有同名文件）。
- **ELF 架构检测**：仅解析前 20 字节 ELF 头（不做 CRLF/`ldd` 扩展检查），上传错配 `x86`/`x86_64` 时明确提示并拦截误运行。
- **实验控制集成**：传完即跑、实时分色 `stdout/stderr`、`SIGTERM` → `SIGKILL` 强杀、`/proc` 进程端口排查（硬编码保护 `PID 1` 与 `rk-xferd` 自身）、`.ko` 模块加载/卸载与 `dmesg` 新增行高亮。
- **零依赖静态板端**：`rk-xferd` 使用纯 Go 标准库静态编译（`CGO_ENABLED=0`），不依赖 `glibc`/`musl` 或 GNU 扩展参数，直接运行于 Buildroot + BusyBox。

---

## 系统架构与目录结构

| 通道 / 组件 | 默认端口 | 协议格式 | 职责 |
| :--- | :--- | :--- | :--- |
| **控制通道（Control）** | TCP `9000` | UTF-8 按行 JSON（NDJSON） | 握手、Token 校验、3s 心跳/RTT、目录操作、协商、哈希、运行控制、遥测、进程端口、模块管理 |
| **数据通道（Data）** | TCP `9001` | 16B 大端 `RKXF` 帧头 + 裸字节流 | 大文件分片上传/下载、确认与校验结果回传 |
| **发现通道（Discover）** | UDP `9002` | `RK_DISCOVER_V1` → JSON | 局域网毫秒级自动发现（可用 `--discover off` 关闭） |

```text
Minato/
├── agent/                          # 开发板端 Go 守护进程 rk-xferd（零第三方依赖）
│   ├── cmd/rk-xferd/main.go        # CLI 参数入口
│   ├── internal/
│   │   ├── protocol/               # NDJSON 信封与 16B RKXF 二进制帧编解码
│   │   ├── server/                 # 控制/数据监听与 UDP 自动发现服务
│   │   ├── fsops/                  # 安全路径沙箱、目录操作、.rkpart 续传、流式哈希
│   │   ├── elfcheck/               # 跨平台前 20 字节 ELF 架构识别
│   │   ├── runner/                 # 进程组托管（Setpgid）、流式输出、TERM/KILL
│   │   ├── sysinfo/                # IPv4、网口链路与磁盘空间遥测
│   │   ├── procmon/                # /proc 与 socket inode 端口映射、受保护 PID 拦截
│   │   └── kmod/                   # /proc/modules、insmod/rmmod、dmesg 截取（含 --sim）
│   └── deploy/S99rkxferd           # Buildroot System V init 自启脚本模板
├── client/                         # PC 端 Flutter Desktop 应用
│   ├── assets/fonts/               # 内置 MapleMono v7.9（4 个字重）及 OFL 许可证
│   ├── assets/images/              # 应用 Logo（PNG/JPG/ICO）
│   ├── windows/runner/             # 原生 Win32 无边框标题栏与窗口控制通道
│   ├── lib/
│   │   ├── core/                   # theme / protocol / network / transfer / elf / crypto / platform
│   │   ├── features/               # connection / browser / queue / verify / runner / procmon / kmod
│   │   ├── shared/                 # 格式化、通用黑白组件、持久化设置
│   │   └── workbench_page.dart     # 三段式工作台主框架
│   └── test/                       # 单元测试、回环联调测试与界面回归测试
├── test_fixtures/                  # 无板模拟测试样本生成脚本与答辩演示剧本
│   ├── gen_fixtures.py
│   ├── DEMO_GUIDE.md
│   └── README.md
├── docs/PRD.md                     # 项目需求文档
├── LICENSE                         # MIT License
└── README.md
```

---

## 快速开始

### 1. 编译或启动板端 Agent（`rk-xferd`）

#### 方式 A：无开发板本机 `--sim` 模拟联调（Windows）

```powershell
# 编译本机回环二进制
Set-Location agent
go build -o bin/rk-xferd.exe ./cmd/rk-xferd

# 创建沙箱目录并启动模拟服务
New-Item -ItemType Directory -Force -Path C:\tmp\lab_sandbox\userdata | Out-Null
.\bin\rk-xferd.exe --sim --root C:\tmp\lab_sandbox --workdir /userdata --ctrl 127.0.0.1:9000 --data 127.0.0.1:9001 --discover :9002
```

#### 方式 B：交叉编译并部署到 RK3588 Buildroot 真机

```powershell
Set-Location agent
$env:CGO_ENABLED='0'
$env:GOOS='linux'
$env:GOARCH='arm64'
go build -ldflags='-s -w' -o bin/rk-xferd-linux-arm64 ./cmd/rk-xferd
Remove-Item Env:CGO_ENABLED,Env:GOOS,Env:GOARCH -ErrorAction SilentlyContinue
```

将 `agent/bin/rk-xferd-linux-arm64` 拷贝到开发板（建议以 `root` 运行）：

```sh
cp rk-xferd-linux-arm64 /usr/local/bin/rk-xferd
chmod +x /usr/local/bin/rk-xferd

# 先前台试跑验证端口与输出
/usr/local/bin/rk-xferd --ctrl :9000 --data :9001 --discover :9002 --root / --workdir /userdata

# 如需开机自启（Buildroot System V init）
cp S99rkxferd /etc/init.d/S99rkxferd
chmod +x /etc/init.d/S99rkxferd
/etc/init.d/S99rkxferd start
```

> **提示**：如板端精简 BusyBox 未编译 `nohup`，可将 `S99rkxferd` 启动行改为 `start-stop-daemon` 或 `( "$DAEMON" $ARGS >>"$LOGFILE" 2>&1 < /dev/null & )`。若目标板不是 `aarch64`，改为 `GOARCH=arm GOARM=7` 等对应目标架构即可。

#### 方式 C：交叉编译并运行到 `amd64` Linux Desktop / 虚拟机环境（Ubuntu 等）

在 Windows **PowerShell** 中交叉编译（注意必须使用 `$env:` 语法设置环境变量，否则 `GOOS=linux` 不会生效）：

```powershell
Set-Location agent
$env:CGO_ENABLED='0'
$env:GOOS='linux'
$env:GOARCH='amd64'
go build -ldflags='-s -w' -o bin/rk-xferd-linux-amd64 ./cmd/rk-xferd
Remove-Item Env:CGO_ENABLED,Env:GOOS,Env:GOARCH -ErrorAction SilentlyContinue
```

拷贝到 Linux 本地目录再启动（若通过 VMware `/mnt/hgfs` 共享目录访问，建议先复制到 `/tmp` 以避免共享文件系统影响权限或 `.rkpart` 原子重命名）：

```bash
cp rk-xferd-linux-amd64 /tmp/rk-xferd
chmod +x /tmp/rk-xferd
mkdir -p /tmp/lab_sandbox/userdata

# 无硬件模拟模式（拦截真实 insmod/rmmod/dmesg 与系统进程误杀，推荐日常联调）
/tmp/rk-xferd --sim --root /tmp/lab_sandbox --workdir /userdata --ctrl :9000 --data :9001 --discover :9002

# 若需在 Linux 虚拟机中实测真实 /proc 进程与端口管理，可去掉 --sim：
# /tmp/rk-xferd --root /tmp/lab_sandbox --workdir /userdata --ctrl :9000 --data :9001 --discover :9002
```

#### `rk-xferd` 常用启动参数

| 参数 | 默认值 | 说明 |
| :--- | :--- | :--- |
| `--ctrl` | `:9000` | 控制通道 TCP 监听地址 |
| `--data` | `:9001` | 数据通道 TCP 监听地址 |
| `--discover` | `:9002` | 局域网 UDP 自动发现监听地址（设为 `off` 禁用） |
| `--root` | `/` | 访问根目录边界；模拟测试建议设为沙箱目录以阻止越界读写 |
| `--workdir` | `/userdata` | PC 右栏连接后默认打开的目录（不存在时回退 `/`） |
| `--sim` | `false` | 模拟模式：拦截真实 `insmod`/`rmmod`/`dmesg`/杀系统进程并返回 `[SIM]` 数据 |
| `--token` | 空 | 可选局域网连接口令；非空时握手阶段强制校验 |
| `--telemetry-ms` | `1500` | 仪表盘指标主动推送间隔（毫秒） |

---

### 2. 启动 PC 客户端（`Minato`）

环境要求：
- Flutter SDK `3.47+`（当前开发锁定 `3.50.3` / Dart `3.14.3`）
- Windows 编译需安装 **Visual Studio（使用 C++ 的桌面开发 + Windows 10/11 SDK）**，并在系统设置中开启 **开发者模式**（`start ms-settings:developers`，用于插件符号链接）。

```powershell
Set-Location client
flutter pub get
flutter analyze
flutter test
flutter run -d windows
```

---

### 3. 生成演示与测试样本

```powershell
python test_fixtures/gen_fixtures.py
# 如需额外生成 200 MB 文件测试断点续传极限场景：
python test_fixtures/gen_fixtures.py --large
```

生成的样本位于 `test_fixtures/generated/`（已加入 `.gitignore`），包含 6 大类共 37 个文件，配套答辩演示流程见 [test_fixtures/DEMO_GUIDE.md](test_fixtures/DEMO_GUIDE.md)。

---

## 应用使用指南

### 1. 连接开发板与局域网自动发现
- **自动发现**：打开 `Minato` 后，后台会静默扫描一次局域网；若发现运行中的 `rk-xferd`，顶栏会显示发现数量（雷达图标）及可一键连接的 `发现 IP (arch) · 连接` 胶囊。
- **手动扫描**：点击顶栏端口旁的 **雷达图标** 打开「局域网开发板检测」弹窗，查看设备 IP、端口、架构、`SIM` / `需口令` 状态、RTT 及发现方式（`UDP` / `TCP`），点击黑色 **连接** 按钮即可一键填充并连接。
- **手动连接与高级设置**：在顶栏输入框填写 IP 并按回车或点击 **连接**；点击 **`:9000`** 或右侧 **滑块设置图标** 可修改控制端口、数据端口、连接口令 Token、断线自动重连（每 3 秒）与“减少动态效果”开关（配置自动持久化）。

### 2. 顶栏仪表盘与窗口操作
- **无边框窗口**：已移除 Windows 原生标题栏，最小化 / 最大化（还原）/ 关闭按钮位于顶栏最右侧。拖拽左上角 **`Minato` 文字区域**、顶栏空白处或窗口最顶缘留白即可移动窗口，双击空白处可最大化/还原，拖动窗口边缘可调整大小（最小 `1024×640`）。
- **状态遥测**：连接成功后实时展示 `RTT (ms)`、`SIM` 徽章（仅模拟模式）、板端 IP（点击可复制）、网口链路状态（`UP` / `DOWN` 与速率）、`WORKDIR` 与 `ROOT` 分区容量条（悬停查看精确已用/总量/剩余，`≥ 95%` 自动切红告警）。
- **外观切换**：点击顶栏右侧月亮/太阳图标可在**浅色黑白（默认）**与**深色反色**间一键切换。

### 3. 双栏文件浏览与远端书签管理
- **左栏（PC 本地）**：支持盘符胶囊切换、可编辑地址栏、新建文件夹、重命名选中项、删除选中项、上级目录与刷新；**支持直接从 Windows 资源管理器拖入单个文件、多文件或多级文件夹**发起上传。
- **右栏（目标开发板）**：所有路径严格按 POSIX（`/`）规范处理；支持 **新建目录**、**重命名**、**删除选中文件/目录**（带二次确认）及右键菜单。
- **快捷目录书签**：
  - 默认仅保留 **`/`**（根目录，固定首位不可删除）和 **`/root`**（家目录）。
  - 点击书签栏末尾 **`+`** 可添加任意 POSIX 目录书签（默认填入当前路径）。
  - 右键远端文件夹选择 **「固定为快捷书签」** 即可快速加入。
  - 点击非根目录书签右侧的 **`×`** 或右键选择 **「删除此书签」** 即可移除（增删结果自动本地持久化）。
- **中间快捷操作条**：从上到下依次为 **上传**（`→`）、**下载**（`←`）、**对比校验**、**运行选中远端文件**；左右分栏宽度可拖拽中间分隔条自由调整。

### 4. 高速快传、断点续传与吞吐曲线
- **发起传输**：双击本地文件、拖入左栏，或选中后点中间 `→` 按钮。通过按钮/右键上传时会弹出配置窗，可选择校验算法（`SHA-256` / `MD5` / `CRC32`）、**重新覆盖**、**上传后标记可执行（`chmod +x`）** 以及 **传完即跑**（仅对匹配的 ARM64 ELF 可勾选，可附带运行参数）。
- **断点续传**：传输大文件时若暂停、断网或板端重启，同目录会保留 `{文件名}.rkpart` 与 `.rkmeta`；再次上传同一文件（大小与修改时间一致且未勾选覆盖）会自动从断点偏移量续传，完成后重新全量校验再原子重命名，**校验失败绝不覆盖已有同名文件**。
- **队列与速率**：底部「传输队列」Tab 显示雾蓝色进度条、实时速度 / ETA、已完成实测速率，并支持单任务暂停、继续/续传、取消与清理已完成任务；右侧绘制最近 **60 秒吞吐速率曲线** 与峰值。

### 5. ELF 架构检测
- 客户端上传前与板端落盘后会读取文件前 **20 字节** 识别 ELF 架构：
  - `aarch64 (0x00B7)`：标为 **`ARM64`**，正常放行。
  - `x86_64 (0x003E)` / `i386 (0x0003)`：弹出 **`检测到 ELF 架构不匹配`** 警告，可选择「取消上传」或「仍作为普通文件上传」；在右栏对其点击「运行」会被直接拦截。
  - `ARM32 (0x0028)` 或未知架构（兼容大小端）：给出提示由用户决定是否继续。
  - 普通文本/脚本/数据文件：不弹出任何误报。

### 6. 哈希校验台
- 支持 **传后自动记录**（上传/下载/续传完成后自动写入），也支持左右各选中一个文件后点击 **「对比校验」**，由 PC 独立 `Isolate` 与板端并行流式计算。
- 并排展示双方完整哈希值、耗时、吞吐与一致结论（`HASH MATCH` / `HASH MISMATCH`），支持一键复制与会话内最近 **50 条** 历史记录。

### 7. 运行输出与进程强杀
- 触发方式：右栏右键远端程序 → **「运行程序...」**、点击中间播放按钮、或在「运行输出」Tab 直接填写路径与参数点击 **运行**。
- 参数按空格与引号分词后通过 `exec.Command` 参数列表启动（**禁止拼接 Shell**），在独立进程组中隔离运行。
- 日志区保留最近 `5000` 行，区分 `stdout` / `stderr` / 系统状态，支持关键字过滤、自动滚屏、断线保留/回收切换、清空与导出为 `.log` / `.txt`。
- **停止 TERM**：向进程组发送 `SIGTERM` 并观察最多 3 秒；若程序忽略 `SIGTERM` 或死循环，直接点击 **强杀 KILL** 立即发送 `SIGKILL`。

### 8. 进程与端口管理
- 在底部「进程与端口」Tab 可按 PID、进程名、命令行或端口号搜索，并使用 **全部 / 仅端口占用 / 工作区相关** 胶囊快速筛选。
- 列表展示监听协议与端口标签（如 `TCP :8080`）、`托管` 标记；点击 **结束** / **强杀** 可清理占端口的实验进程。
- **安全保护**：板端硬编码拒绝终止 `PID 1` 与 `rk-xferd` 自身（UI 加锁置灰）；对 `dropbear`/`sshd`/`weston` 等关键系统服务弹出高危确认。

### 9. 内核模块（`.ko`）管理与 `dmesg`
- 在右栏右键 `.ko` 文件选择 **「加载内核模块 (.ko)」**，路径自动填入底部「模块管理」Tab。
- 可选填 `insmod` 加载参数并选择 `dmesg` 末尾行数（`20 / 30 / 50 / 100`），点击 **加载模块** 后自动刷新 `/proc/modules` 列表，并在下方 `dmesg` 区域高亮本次新增日志。
- 点击模块行尾 **卸载**（二次确认）执行 `rmmod`；若引用计数大于 0 或被依赖会给出提示并回传报错与最新 `dmesg`。也可随时点击 **「查看最新 dmesg」** 手动拉取。

### 10. 关于页面与开源许可
- 点击顶栏左上角 **Logo** 即可弹出 **「关于 Minato」** 窗口，查看项目课程信息、技术架构、GitHub 仓库地址（支持一键复制与浏览器打开）以及 **「开源许可」** 全文入口。

---

## 常见问题排查

1. **局域网检测不到开发板**：确认开发板已运行 `rk-xferd` 且与 PC 在同一网段；检查防火墙是否放行 TCP `9000`、`9001` 与 UDP `9002`。若使用了旧版 Agent（无 UDP `:9002`），等待 ~1.5 秒让 TCP `:9000` 兜底扫描完成。
2. **连接报 Token 错误**：开发板启动时若指定了 `--token`，需在顶栏点击 `:9000` 或设置图标填入一致口令。
3. **无边框窗口改动或标题栏异常**：修改 `client/windows/runner/` 下 C++ 文件后，需停止旧进程并重新执行 `flutter run -d windows`（热重载不会更新原生窗口层）。
4. **真机 `insmod` / `rmmod` 失败**：确认板端 `rk-xferd` 以 `root` 身份运行，且 `.ko` 与当前内核版本匹配；若模块引用计数 `> 0`，需先卸载依赖模块。
5. **无法执行 `flutter build windows`**：检查是否已安装 Visual Studio（含「使用 C++ 的桌面开发」与 Windows SDK）并开启 Windows 开发者模式。

---

## 开源许可与第三方组件

本项目以 **[MIT License](LICENSE)** 开源发布（`Copyright (c) 2026 Kuchiki-Touko-Sama`）。

主要使用的开源组件与字体（版本与本地 `client/pubspec.lock` 及构建环境核对）：

| 组件 / 包名 | 版本 | 许可证 | 用途说明 |
| :--- | :--- | :--- | :--- |
| Flutter SDK / Dart SDK | `3.50.3` / `3.14.3` | `BSD-3-Clause` | PC 客户端框架与语言运行时 |
| Go Standard Library | `go1.27.5` | `BSD-3-Clause` | 板端 `rk-xferd`（零第三方 Go 模块依赖） |
| `material_ui` | `1.14.0` | `BSD-3-Clause` | Flutter Material UI 组件 |
| `crypto` | `3.0.8` | `BSD-3-Clause` | 流式 `SHA-256` / `MD5` 计算 |
| `path` | `1.9.1` | `BSD-3-Clause` | 跨平台与 POSIX 路径处理 |
| `shared_preferences` | `2.5.6` | `BSD-3-Clause` | 连接配置、书签与外观偏好持久化 |
| `file_selector` | `1.1.0` | `BSD-3-Clause` | 原生保存日志文件对话框 |
| `desktop_drop` | `0.8.4` | `Apache-2.0` | 系统资源管理器拖入上传 |
| `flutter_lints`（dev） | `6.0.0` | `BSD-3-Clause` | 静态代码检查规则 |
| **Maple Mono**（内置字体） | `v7.9` | `SIL OFL 1.1` | 全局等宽字体，许可文本见 [client/assets/fonts/LICENSE.txt](client/assets/fonts/LICENSE.txt) |

> 完整运行时 Dart/Flutter 依赖许可证原文可在应用内通过 **点击左上角 Logo → 关于 Minato → 开源许可** 查看。
