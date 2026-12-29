import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rk_lab_ui/core/crypto/crc32.dart';
import 'package:rk_lab_ui/core/elf/elf_inspector.dart';
import 'package:rk_lab_ui/core/network/board_discovery.dart';
import 'package:rk_lab_ui/core/network/control_client.dart';
import 'package:rk_lab_ui/core/protocol/data_frame.dart';
import 'package:rk_lab_ui/core/protocol/models.dart';
import 'package:rk_lab_ui/core/transfer/transfer_worker.dart';
import 'package:rk_lab_ui/shared/formatters.dart';

Uint8List _makeElf(int eiClass, int eiData, int machine) {
  final b = Uint8List(20);
  b[0] = 0x7F;
  b[1] = 0x45;
  b[2] = 0x4C;
  b[3] = 0x46;
  b[4] = eiClass;
  b[5] = eiData;
  final bd = ByteData.sublistView(b);
  bd.setUint16(18, machine, eiData == 2 ? Endian.big : Endian.little);
  return b;
}

void main() {
  test('ElfInspector accurately classifies architectures', () {
    expect(ElfInspector.inspectBytes(Uint8List.fromList(utf8.encode('#!/bin/sh\necho hi'))).isElf, isFalse);
    final arm64 = ElfInspector.inspectBytes(_makeElf(2, 1, 0x00B7));
    expect(arm64.isElf, isTrue);
    expect(arm64.compat, ElfCompat.ok);
    expect(arm64.machineName, 'aarch64');

    final x64 = ElfInspector.inspectBytes(_makeElf(2, 1, 0x003E));
    expect(x64.compat, ElfCompat.mismatch);
    expect(x64.machineName, 'x86_64');

    final i386 = ElfInspector.inspectBytes(_makeElf(1, 1, 0x0003));
    expect(i386.compat, ElfCompat.mismatch);

    final arm32 = ElfInspector.inspectBytes(_makeElf(1, 1, 0x0028));
    expect(arm32.compat, ElfCompat.warn);
    expect(arm32.machineName, 'ARM32');

    final mipsBe = ElfInspector.inspectBytes(_makeElf(1, 2, 0x0008));
    expect(mipsBe.compat, ElfCompat.warn);
    expect(mipsBe.machineHex, '0x0008');
  });

  test('CRC32 IEEE matches standard vector "123456789" -> cbf43926', () {
    final crc = Crc32Ieee()..add(utf8.encode('123456789'));
    expect(crc.finalizeHex(), 'cbf43926');
  });

  test('DataFrame encodes 16-byte big-endian RKXF header properly', () {
    final frame = DataFrame.bind('tx-42', seq: 7);
    final raw = frame.encode();
    expect(raw.sublist(0, 4), [0x52, 0x4B, 0x58, 0x46]);
    expect(raw[4], DataFrame.typeBind);
    final bd = ByteData.sublistView(raw);
    expect(bd.getUint32(8, Endian.big), 5);
    expect(bd.getUint32(12, Endian.big), 7);
    expect(utf8.decode(raw.sublist(16)), 'tx-42');
  });

  test('POSIX path helpers and argument splitting work cleanly', () {
    expect(posixJoin('/userdata', 'a/b/../c'), '/userdata/a/c');
    expect(posixDirname('/userdata/demo'), '/userdata');
    expect(posixDirname('/'), '/');
    expect(splitCommandArgs('--port 8080 "hello world" \'foo bar\''), [
      '--port',
      '8080',
      'hello world',
      'foo bar',
    ]);
  });

  test('Live loopback against rk-xferd.exe --sim passes full protocol & Isolate upload', () async {
    final agentExe = File('../agent/bin/rk-xferd.exe');
    if (!agentExe.existsSync()) {
      return;
    }

    final tmpRoot = await Directory.systemTemp.createTemp('rk_dart_loopback_');
    final userdataDir = Directory('${tmpRoot.path}${Platform.pathSeparator}userdata');
    await userdataDir.create(recursive: true);

    final proc = await Process.start(agentExe.absolute.path, [
      '--sim',
      '--root',
      tmpRoot.path,
      '--workdir',
      '/userdata',
      '--ctrl',
      '127.0.0.1:19000',
      '--data',
      '127.0.0.1:19001',
      '--discover',
      '127.0.0.1:19002',
    ]);

    final client = ControlClient();
    try {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final discovered = await BoardDiscovery.scan(
        ctrlPort: 19000,
        dataPort: 19001,
        discoverPort: 19002,
      );
      expect(
        discovered.any((b) => b.host == '127.0.0.1' && b.ctrlPort == 19000 && b.sim && b.via == 'udp'),
        isTrue,
      );
      final hs = await client.connect(const ConnectionConfig(
        host: '127.0.0.1',
        ctrlPort: 19000,
        dataPort: 19001,
      ));
      expect(hs.sim, isTrue);
      expect(hs.arch, 'aarch64');

      // Telemetry
      final snap = await client.getTelemetry();
      expect(snap.sim, isTrue);
      expect(snap.disks, isNotEmpty);

      // Upload via real Isolate worker
      final srcFile = File('${tmpRoot.path}${Platform.pathSeparator}upload_src.bin');
      final payload = Uint8List.fromList(List.generate(512 * 1024, (i) => (i * 19 + 5) & 0xFF));
      await srcFile.writeAsBytes(payload);
      final srcStat = await srcFile.stat();

      final init = await client.uploadInit(
        remotePath: '/userdata/upload_dst.bin',
        size: payload.length,
        mtime: srcStat.modified.millisecondsSinceEpoch ~/ 1000,
        algo: 'sha256',
        overwrite: true,
        ensureExec: false,
      );
      final handle = await startUploadIsolate(
        host: '127.0.0.1',
        dataPort: 19001,
        taskId: init['task_id'].toString(),
        localPath: srcFile.path,
        totalSize: payload.length,
        offset: (init['offset'] as num).toInt(),
        chunkSize: (init['chunk_size'] as num).toInt(),
        algo: 'sha256',
      );
      Map<String, dynamic>? doneEvt;
      await for (final evt in handle.events) {
        if (evt['type'] == 'done' || evt['type'] == 'error') {
          doneEvt = evt;
          break;
        }
      }
      expect(doneEvt?['type'], 'done');
      expect(doneEvt?['localHash'], doneEvt?['remoteHash']);

      // Verify independent hash parity
      final localHash = await computeLocalFileHashInIsolate(srcFile.path, 'crc32');
      final remoteHash = await client.verifyHash('/userdata/upload_dst.bin', 'crc32');
      expect(localHash.hash, remoteHash.hash);

      // kmod --sim roundtrip
      final fakeKo = File('${userdataDir.path}${Platform.pathSeparator}demo_drv.ko');
      await fakeKo.writeAsBytes(Uint8List(64));
      final loaded = await client.kmodLoad(path: '/userdata/demo_drv.ko', params: ['debug=1'], dmesgLines: 20);
      expect(loaded.ok, isTrue);
      final mods = await client.kmodList();
      expect(mods.any((m) => m.name == 'demo_drv'), isTrue);
      final unloaded = await client.kmodUnload(name: 'demo_drv', dmesgLines: 20);
      expect(unloaded.ok, isTrue);
    } finally {
      await client.dispose();
      proc.kill();
      await proc.exitCode;
      if (await tmpRoot.exists()) {
        await tmpRoot.delete(recursive: true);
      }
    }
  });
}
