# 测试样本说明（`test_fixtures`）

用于无板模拟联调（`rk-xferd --sim --root <sandbox>`）与验收清单 AC-01 ~ AC-09。

## 生成样本

```powershell
python test_fixtures/gen_fixtures.py
# 若需要 AC-02 的 200 MB 断点续传大文件：
python test_fixtures/gen_fixtures.py --large
```

## 启动模拟 Agent（Windows 本机回环）

```powershell
mkdir C:\tmp\lab_sandbox\userdata -Force
.\agent\bin\rk-xferd.exe --sim --root C:\tmp\lab_sandbox --workdir /userdata --ctrl 127.0.0.1:9000 --data 127.0.0.1:9001
```

## 交叉编译到 ElfBoard ELF 2（RK3588 `aarch64`）

```powershell
$env:CGO_ENABLED="0"
$env:GOOS="linux"
$env:GOARCH="arm64"
go build -C agent -ldflags="-s -w" -o bin/rk-xferd-linux-arm64 ./cmd/rk-xferd
```

部署至开发板：

```sh
cp rk-xferd-linux-arm64 /usr/local/bin/rk-xferd
chmod +x /usr/local/bin/rk-xferd
cp S99rkxferd /etc/init.d/S99rkxferd
chmod +x /etc/init.d/S99rkxferd
/etc/init.d/S99rkxferd start
```
