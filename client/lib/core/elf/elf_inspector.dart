import 'dart:io';
import 'dart:typed_data';

import '../protocol/models.dart';

/// Pure Dart ELF architecture inspector based solely on the first 20 bytes.
/// Matches PRD FR-05 strictly (no CRLF / ldd checks).
class ElfInspector {
  const ElfInspector._();

  static ElfCheckResult inspectBytes(Uint8List header) {
    if (header.length < 20 ||
        header[0] != 0x7F ||
        header[1] != 0x45 || // 'E'
        header[2] != 0x4C || // 'L'
        header[3] != 0x46) {
      return ElfCheckResult.none;
    }

    final eiClass = header[4];
    final elfClass = switch (eiClass) {
      1 => '32-bit',
      2 => '64-bit',
      _ => 'unknown($eiClass)',
    };

    final eiData = header[5];
    final String endian;
    final Endian byteOrder;
    switch (eiData) {
      case 1:
        endian = 'little';
        byteOrder = Endian.little;
      case 2:
        endian = 'big';
        byteOrder = Endian.big;
      default:
        return ElfCheckResult(
          isElf: true,
          elfClass: elfClass,
          endian: 'unknown($eiData)',
          machineName: 'unknown',
          compat: ElfCompat.warn,
          message: '未知的 ELF 字节序',
        );
    }

    final bd = ByteData.sublistView(header);
    final machine = bd.getUint16(18, byteOrder);
    final machineHex = '0x${machine.toRadixString(16).toUpperCase().padLeft(4, '0')}';

    return switch (machine) {
      0x00B7 => ElfCheckResult(
          isElf: true,
          elfClass: elfClass,
          endian: endian,
          machineHex: machineHex,
          machineName: 'aarch64',
          compat: ElfCompat.ok,
          message: '匹配 RK3588（ARM64）',
        ),
      0x003E => ElfCheckResult(
          isElf: true,
          elfClass: elfClass,
          endian: endian,
          machineHex: machineHex,
          machineName: 'x86_64',
          compat: ElfCompat.mismatch,
          message: '该文件为 x86/x86_64 程序，无法在 RK3588（ARM64）上直接运行，请确认是否误传了 PC 编译产物',
        ),
      0x0003 => ElfCheckResult(
          isElf: true,
          elfClass: elfClass,
          endian: endian,
          machineHex: machineHex,
          machineName: 'x86 (i386)',
          compat: ElfCompat.mismatch,
          message: '该文件为 x86/x86_64 程序，无法在 RK3588（ARM64）上直接运行，请确认是否误传了 PC 编译产物',
        ),
      0x0028 => ElfCheckResult(
          isElf: true,
          elfClass: elfClass,
          endian: endian,
          machineHex: machineHex,
          machineName: 'ARM32',
          compat: ElfCompat.warn,
          message: '32 位 ARM 程序，取决于板端 Buildroot 是否包含 32 位运行库',
        ),
      _ => ElfCheckResult(
          isElf: true,
          elfClass: elfClass,
          endian: endian,
          machineHex: machineHex,
          machineName: 'EM_$machineHex',
          compat: ElfCompat.warn,
          message: '未知目标架构 ($machineHex)，可能无法在 RK3588（ARM64）上直接运行',
        ),
    };
  }

  static Future<ElfCheckResult> inspectFile(String filePath) async {
    RandomAccessFile? raf;
    try {
      raf = await File(filePath).open(mode: FileMode.read);
      final bytes = await raf.read(20);
      return inspectBytes(bytes);
    } catch (_) {
      return ElfCheckResult.none;
    } finally {
      await raf?.close();
    }
  }

  static ElfCompat compatForArchLabel(String? arch) {
    if (arch == null || arch.isEmpty) return ElfCompat.none;
    final low = arch.toLowerCase();
    if (low.contains('aarch64') || low.contains('arm64')) {
      return ElfCompat.ok;
    }
    if (low.contains('x86') || low.contains('386') || low.contains('amd64')) {
      return ElfCompat.mismatch;
    }
    return ElfCompat.warn;
  }
}
