# rk-lab-deck · RK3588 教学版双栏快传与实验控制工作台

面向 ElfBoard ELF 2（RK3588，`aarch64`，Buildroot Linux）教学实验的双端桌面工具：

- **板端 Agent（`agent/`，`rk-xferd`）**：Go 零依赖静态单文件守护进程（TCP `:9000` NDJSON 控制通道 + TCP `:9001` 16B 大端 `RKXF` 数据通道）
- **PC 客户端（`client/`，`rk_lab_ui`）**：Flutter Desktop（Mandara Corniche 风格、内置 `Maple Mono` 等宽字体与自定义应用图标）
- **规范文档（`docs/`）**：完整 PRD 与 UI 设计规范副本

## 目录结构

```text
├── agent/                  # Go 守护进程 rk-xferd
│   ├── cmd/rk-xferd/       # CLI 入口（--ctrl/--data/--root/--workdir/--sim/--token/--telemetry-ms）
│   ├── internal/           # protocol / elfcheck / fsops / runner / sysinfo / procmon / kmod / server
│   ├── deploy/S99rkxferd   # Buildroot System V init 自启脚本模板
│   └── bin/                # 已构建二进制：rk-xferd.exe（Windows 回环）、rk-xferd-linux-arm64（板端静态）
├── client/                 # Flutter Desktop 客户端 rk_lab_ui
│   ├── assets/fonts/       # 内置 MapleMono v7.9（Regular / Medium / SemiBold / Bold）及 LICENSE.txt
│   ├── assets/images/      # 应用 logo（app_logo.png / app_logo.jpg / app_icon.ico）
│   └── lib/                # core / shared / features / workbench_page.dart / main.dart
├── test_fixtures/          # 无板模拟测试样本生成脚本与已生成样本
└── docs/                   # PRD.md 与 UI_DESIGN.md
```

## 快速联调（无开发板 `--sim` 模式）

1. 启动 Windows 本机回环模拟 Agent：

```powershell
New-Item -ItemType Directory -Force -Path C:\tmp\lab_sandbox\userdata | Out-Null
.\agent\bin\rk-xferd.exe --sim --root C:\tmp\lab_sandbox --workdir /userdata --ctrl 127.0.0.1:9000 --data 127.0.0.1:9001
```

2. 生成无板验收测试样本（含假 `aarch64` / `x86_64` / `ARM32` / `i386` ELF、`.ko` 占位文件与 `4MB` 数据文件）：

```powershell
python test_fixtures/gen_fixtures.py
# 若需要 AC-02 的 200MB 断点续传文件：
python test_fixtures/gen_fixtures.py --large
```

3. 启动或测试 Flutter 客户端：

```powershell
Set-Location client
flutter analyze
flutter test
flutter run -d windows
```

> **Windows 本机编译提示**：运行 `flutter run -d windows` 或 `flutter build windows` 需要安装 Visual Studio（含 **使用 C++ 的桌面开发** 工作负载与 Windows 10/11 SDK），并开启 Windows **开发者模式**（`start ms-settings:developers`，用于插件符号链接）。

## 交叉编译板端 Agent（RK3588 `aarch64`）

```powershell
Set-Location agent
$env:CGO_ENABLED='0'
$env:GOOS='linux'
$env:GOARCH='arm64'
go build -ldflags='-s -w' -o bin/rk-xferd-linux-arm64 ./cmd/rk-xferd
```

部署到开发板：

```sh
cp rk-xferd-linux-arm64 /usr/local/bin/rk-xferd
chmod +x /usr/local/bin/rk-xferd
cp S99rkxferd /etc/init.d/S99rkxferd
chmod +x /etc/init.d/S99rkxferd
/etc/init.d/S99rkxferd start
```

## 字体与图标说明

- `MapleMono-Regular.ttf` / `Medium` / `SemiBold` / `Bold` 已从 `subframe7536/maple-font` v7.9 内置到 `client/assets/fonts/` 并在 `client/pubspec.yaml` 中注册为 `MapleMono`；中文自动回退至 `Noto Sans SC` / `Microsoft YaHei UI` / `Cascadia Mono`。
- 根目录提供的 JPG Logo 已转换为圆角 PNG（`client/assets/images/app_logo.png`）与多尺寸 ICO（`client/windows/runner/resources/app_icon.ico`）。

## 开源许可

- 本项目以 [MIT License](LICENSE) 开源发布。
- 第三方开源依赖库与内置字体许可列表见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，也可在应用内点击左上角 Logo → **关于 Minato** → **开源许可** 查看。
