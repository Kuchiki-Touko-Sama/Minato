#!/usr/bin/env python3
"""Generate organized demo fixtures for Minato (rk-lab-deck) presentations & AC verification.

Directory layout under --out (default: test_fixtures/generated):
  01_elf_arch/         - ARM64 / x86_64 / i386 / ARM32 / MIPS-BE ELF headers + plain files
  02_transfer_speed/   - 1MB / 8MB / 32MB (+ optional 200MB with --large), JSON, Chinese+spaces filename
  03_hash_verify/      - Identical pair (HASH MATCH), 1-bit flipped pair (HASH MISMATCH), SHA256/MD5/CRC32 manifest
  04_runner_demo/      - Shell scripts for RK3588 stdout/stderr streaming, SIGTERM ignore, TCP port demo
  05_kmod_sim/         - Placeholder ARM64 .ko modules + non-.ko invalid file
  06_drag_folder_demo/ - Nested folder tree for drag-and-drop batch upload demo
"""

import argparse
import hashlib
import os
import struct
import zlib
from pathlib import Path


def write_fake_elf(path: Path, ei_class: int, ei_data: int, e_machine: int, size: int = 4096) -> None:
    buf = bytearray(size)
    buf[0:4] = b"\x7fELF"
    buf[4] = ei_class  # 1 = 32-bit, 2 = 64-bit
    buf[5] = ei_data   # 1 = little endian, 2 = big endian
    buf[6] = 1         # EV_CURRENT
    fmt = "<H" if ei_data == 1 else ">H"
    struct.pack_into(fmt, buf, 16, 2)          # ET_EXEC
    struct.pack_into(fmt, buf, 18, e_machine)  # e_machine
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(buf)


def write_pattern_file(path: Path, total_bytes: int, seed: int = 17) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    block = bytes((i * 131 + seed) % 256 for i in range(1024 * 1024))
    remain = total_bytes
    with path.open("wb") as f:
        while remain > 0:
            chunk = block if remain >= len(block) else block[:remain]
            f.write(chunk)
            remain -= len(chunk)


def write_lf_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.replace("\r\n", "\n").encode("utf-8"))


def digest_summary(data: bytes) -> tuple[str, str, str]:
    s256 = hashlib.sha256(data).hexdigest()
    md5 = hashlib.md5(data).hexdigest()
    crc = f"{zlib.crc32(data) & 0xFFFFFFFF:08x}"
    return s256, md5, crc


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=str(Path(__file__).parent / "generated"), help="Output directory")
    parser.add_argument("--large", action="store_true", help="Also generate 200 MiB file for AC-02 resume test")
    args = parser.parse_args()

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    # Keep top-level quick legacy fixtures for compatibility.
    write_fake_elf(out / "sample_arm64.elf", 2, 1, 0x00B7)
    write_fake_elf(out / "sample_x86_64.elf", 2, 1, 0x003E)
    write_fake_elf(out / "sample_arm32.elf", 1, 1, 0x0028)
    write_fake_elf(out / "sample_i386.elf", 1, 1, 0x0003)
    write_lf_text(out / "sample_notes.txt", "RK3588 lab fixture plain text file.\n")
    write_lf_text(out / "sample_script.sh", "#!/bin/sh\necho 'hello rk3588'\n")
    write_fake_elf(out / "rk_test_led.ko", 2, 1, 0x00B7, size=512)
    write_pattern_file(out / "payload_4mb.bin", 4 * 1024 * 1024)

    # 01_elf_arch: ELF architecture check showcase
    d1 = out / "01_elf_arch"
    write_fake_elf(d1 / "rk3588_led_blink_arm64.elf", 2, 1, 0x00B7, size=8192)
    write_fake_elf(d1 / "rk3588_pwm_servo_arm64.elf", 2, 1, 0x00B7, size=12288)
    write_fake_elf(d1 / "pc_build_wrong_x86_64.elf", 2, 1, 0x003E, size=8192)
    write_fake_elf(d1 / "legacy_tool_i386.elf", 1, 1, 0x0003, size=4096)
    write_fake_elf(d1 / "cortex_a7_sensor_arm32.elf", 1, 1, 0x0028, size=6144)
    write_fake_elf(d1 / "router_tool_mips_be.elf", 1, 2, 0x0008, size=4096)
    write_lf_text(d1 / "deploy_readme.txt", "普通文本文件：上传不应弹出任何 ELF 架构警告。\n")
    write_lf_text(d1 / "init_env.sh", "#!/bin/sh\nexport LAB_BOARD=elf2-rk3588\necho \"ENV ready: $LAB_BOARD\"\n")

    # 02_transfer_speed: Speed, progress bar, resume, Chinese + spaces filename
    d2 = out / "02_transfer_speed"
    write_pattern_file(d2 / "sensor_dataset_1mb.bin", 1 * 1024 * 1024, seed=23)
    write_pattern_file(d2 / "model_weights_8mb.bin", 8 * 1024 * 1024, seed=41)
    write_pattern_file(d2 / "firmware_pkg_32mb.bin", 32 * 1024 * 1024, seed=73)
    write_lf_text(
        d2 / "tiny_config.json",
        '{\n  "board": "ElfBoard ELF 2",\n  "soc": "RK3588",\n  "sample_rate_hz": 1000,\n  "uart": "/dev/ttyS3"\n}\n',
    )
    write_lf_text(
        d2 / "中文名称与空格 实验报告.txt",
        "Minato 中文与空格文件名传输测试。\n验证 POSIX 路径与参数数组安全处理（无 Shell 注入风险）。\n",
    )
    if args.large:
        write_pattern_file(d2 / "payload_200mb.bin", 200 * 1024 * 1024, seed=97)

    # 03_hash_verify: Match & 1-bit flip mismatch demonstration
    d3 = out / "03_hash_verify"
    base_data = bytes((i * 53 + 19) % 256 for i in range(256 * 1024))
    tampered = bytearray(base_data)
    tampered[len(tampered) // 2] ^= 0x01  # Flip exactly 1 single bit in the middle
    tampered_bytes = bytes(tampered)

    d3.mkdir(parents=True, exist_ok=True)
    (d3 / "verify_same_a.bin").write_bytes(base_data)
    (d3 / "verify_same_b.bin").write_bytes(base_data)
    (d3 / "verify_diff_1bit_orig.bin").write_bytes(base_data)
    (d3 / "verify_diff_1bit_tampered.bin").write_bytes(tampered_bytes)

    s1, m1, c1 = digest_summary(base_data)
    s2, m2, c2 = digest_summary(tampered_bytes)
    write_lf_text(
        d3 / "HASH_MANIFEST.txt",
        f"""Minato 哈希校验演示样本对照表（256 KiB）
================================================
verify_same_a.bin / verify_same_b.bin / verify_diff_1bit_orig.bin:
  SHA-256 : {s1}
  MD5     : {m1}
  CRC32   : {c1}

verify_diff_1bit_tampered.bin (仅在偏移 131072 处翻转 1 bit):
  SHA-256 : {s2}
  MD5     : {m2}
  CRC32   : {c2}
""",
    )

    # 04_runner_demo: Linux/Buildroot shell demos (LF endings)
    d4 = out / "04_runner_demo"
    write_lf_text(
        d4 / "demo_stdout_stderr.sh",
        """#!/bin/sh
echo "[INFO] Minato 实时输出演示启动，参数: $*"
i=1
while [ $i -le 12 ]; do
    echo "[STDOUT] 采集传感器读数 #$i -> temp=$((36 + i % 5)).$((i * 3 % 10))C"
    if [ $((i % 3)) -eq 0 ]; then
        echo "[STDERR] 模拟告警 #$i: 采样周期轻度抖动" >&2
    fi
    i=$((i + 1))
    sleep 1
done
echo "[INFO] 演示正常结束"
""",
    )
    write_lf_text(
        d4 / "demo_ignore_sigterm.sh",
        """#!/bin/sh
trap 'echo "[STDERR] 收到 SIGTERM，已故意忽略，请点击「强杀 KILL」终止我" >&2' TERM
echo "[INFO] 抗 SIGTERM 测试进程已启动 (PID=$$)"
i=1
while true; do
    echo "[STDOUT] 心跳 #$i (模拟死循环/阻塞任务)"
    i=$((i + 1))
    sleep 1
done
""",
    )
    write_lf_text(
        d4 / "demo_args_echo.sh",
        """#!/bin/sh
echo "[INFO] 共收到 $# 个参数："
idx=1
for arg in "$@"; do
    echo "  arg[$idx] = '$arg'"
    idx=$((idx + 1))
done
""",
    )

    # 05_kmod_sim: .ko module load/unload simulation fixtures
    d5 = out / "05_kmod_sim"
    write_fake_elf(d5 / "rk_led_driver.ko", 2, 1, 0x00B7, size=2048)
    write_fake_elf(d5 / "rk_dht11_sensor.ko", 2, 1, 0x00B7, size=4096)
    write_fake_elf(d5 / "rk_motor_pwm.ko", 2, 1, 0x00B7, size=3072)
    write_lf_text(d5 / "not_a_module.txt", "该文件并非 .ko 模块，用于在模块管理页演示错误拦截提示。\n")

    # 06_drag_folder_demo: Nested folder tree for drag-and-drop upload
    d6 = out / "06_drag_folder_demo"
    write_lf_text(d6 / "config" / "net.conf", "iface=eth0\nip=192.168.10.10\nnetmask=255.255.255.0\n")
    write_lf_text(d6 / "config" / "gpio.json", '{\n  "led_pin": 108,\n  "active_low": true\n}\n')
    write_lf_text(d6 / "scripts" / "start.sh", "#!/bin/sh\necho 'start demo pipeline'\n")
    write_lf_text(d6 / "notes" / "实验记录.md", "# 河北大学嵌入式开发课程设计\n\n多级目录拖拽上传演示文件。\n")

    print(f"Generated full demo fixture suite in {os.path.abspath(out)}")


if __name__ == "__main__":
    main()
