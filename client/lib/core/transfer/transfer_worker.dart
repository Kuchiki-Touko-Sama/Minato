import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import '../crypto/crc32.dart';
import '../protocol/data_frame.dart';
import '../protocol/models.dart';

/// Streaming hash helper usable inside Isolates for sha256 / md5 / crc32.
class _StreamingDigest {
  _StreamingDigest(this.algo) {
    if (algo == 'crc32') {
      _crc = Crc32Ieee();
    } else {
      final hashObj = algo == 'md5' ? md5 : sha256;
      _sink = _DigestSink();
      _byteSink = hashObj.startChunkedConversion(_sink!);
    }
  }

  final String algo;
  Crc32Ieee? _crc;
  _DigestSink? _sink;
  ByteConversionSink? _byteSink;

  void add(List<int> chunk) {
    if (_crc != null) {
      _crc!.add(chunk);
    } else {
      _byteSink!.add(chunk);
    }
  }

  String finalize() {
    if (_crc != null) {
      return _crc!.finalizeHex();
    }
    _byteSink!.close();
    return _sink!.value!.toString();
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

/// Computes local file hash inside an independent Isolate (PRD FR-04 / NFR-1).
Future<HashResult> computeLocalFileHashInIsolate(String filePath, String algo) {
  return Isolate.run(() async {
    final norm = algo.toLowerCase();
    final digest = _StreamingDigest(norm);
    final f = File(filePath);
    final sw = Stopwatch()..start();
    int total = 0;
    await for (final chunk in f.openRead()) {
      digest.add(chunk);
      total += chunk.length;
    }
    sw.stop();
    final ms = sw.elapsedMilliseconds;
    final secs = sw.elapsedMicroseconds / 1e6;
    final rate = secs > 0 ? (total / (1024 * 1024)) / secs : 0.0;
    return HashResult(
      hash: digest.finalize(),
      algo: norm,
      size: total,
      elapsedMs: ms,
      rateMbS: rate,
    );
  });
}

/// Active handle controlling a running transfer Isolate.
class TransferWorkerHandle {
  TransferWorkerHandle({
    required this.events,
    required this.cancel,
    required this.pause,
  });

  final Stream<Map<String, dynamic>> events;
  final void Function() cancel;
  final void Function() pause;
}

/// Spawns an Isolate to upload a local file over TCP data channel with 100ms throttled progress.
Future<TransferWorkerHandle> startUploadIsolate({
  required String host,
  required int dataPort,
  required String taskId,
  required String localPath,
  required int totalSize,
  required int offset,
  required int chunkSize,
  required String algo,
}) async {
  final outPort = ReceivePort();
  final ctrlReady = Completer<SendPort>();
  final streamCtrl = StreamController<Map<String, dynamic>>.broadcast();
  SendPort? workerCtrl;

  outPort.listen((dynamic msg) {
    if (msg is SendPort) {
      workerCtrl = msg;
      if (!ctrlReady.isCompleted) ctrlReady.complete(msg);
      return;
    }
    if (msg is Map<String, dynamic>) {
      streamCtrl.add(msg);
      if (msg['type'] == 'done' || msg['type'] == 'error' || msg['type'] == 'paused' || msg['type'] == 'canceled') {
        outPort.close();
        unawaited(streamCtrl.close());
      }
    }
  });

  await Isolate.spawn(_uploadEntry, {
    'reply': outPort.sendPort,
    'host': host,
    'dataPort': dataPort,
    'taskId': taskId,
    'localPath': localPath,
    'totalSize': totalSize,
    'offset': offset,
    'chunkSize': chunkSize,
    'algo': algo,
  });

  await ctrlReady.future.timeout(const Duration(seconds: 3), onTimeout: () {
    return outPort.sendPort;
  });

  return TransferWorkerHandle(
    events: streamCtrl.stream,
    cancel: () => workerCtrl?.send('cancel'),
    pause: () => workerCtrl?.send('pause'),
  );
}

Future<void> _uploadEntry(Map<String, dynamic> args) async {
  final reply = args['reply'] as SendPort;
  final ctrlPort = ReceivePort();
  reply.send(ctrlPort.sendPort);

  bool paused = false;
  bool canceled = false;
  ctrlPort.listen((dynamic cmd) {
    if (cmd == 'pause') paused = true;
    if (cmd == 'cancel') canceled = true;
  });

  Socket? socket;
  RandomAccessFile? raf;
  FrameStreamReader? reader;
  try {
    final host = args['host'] as String;
    final dataPort = args['dataPort'] as int;
    final taskId = args['taskId'] as String;
    final localPath = args['localPath'] as String;
    final totalSize = args['totalSize'] as int;
    final offset = args['offset'] as int;
    final chunkSize = (args['chunkSize'] as int).clamp(64 * 1024, 512 * 1024);
    final algo = (args['algo'] as String).toLowerCase();

    socket = await Socket.connect(host, dataPort, timeout: const Duration(seconds: 6));
    socket.setOption(SocketOption.tcpNoDelay, true);
    reader = FrameStreamReader(socket);

    var seq = 1;
    socket.add(DataFrame.bind(taskId, seq: seq).encode());
    await socket.flush();

    raf = await File(localPath).open(mode: FileMode.read);
    final hasher = _StreamingDigest(algo);

    // If resuming from offset > 0, hash the prefix so FrameEnd carries the exact full hash.
    if (offset > 0) {
      int readPrefix = 0;
      while (readPrefix < offset) {
        if (canceled || paused) break;
        final toRead = (offset - readPrefix) > chunkSize ? chunkSize : (offset - readPrefix);
        final bytes = await raf.read(toRead);
        if (bytes.isEmpty) break;
        hasher.add(bytes);
        readPrefix += bytes.length;
      }
    }

    int sent = offset;
    int lastReportBytes = sent;
    final totalSw = Stopwatch()..start();
    final tickSw = Stopwatch()..start();

    while (sent < totalSize && !canceled && !paused) {
      final toRead = (totalSize - sent) > chunkSize ? chunkSize : (totalSize - sent);
      final chunk = await raf.read(toRead);
      if (chunk.isEmpty) break;
      hasher.add(chunk);
      seq++;
      socket.add(DataFrame.data(chunk, seq: seq).encode());
      // Periodically flush to avoid unbounded socket buffer memory growth.
      if (seq % 4 == 0) {
        await socket.flush();
      }
      sent += chunk.length;

      if (tickSw.elapsedMilliseconds >= 100 || sent >= totalSize) {
        final dt = tickSw.elapsedMicroseconds / 1e6;
        final deltaBytes = sent - lastReportBytes;
        final instMbS = dt > 0 ? (deltaBytes / (1024 * 1024)) / dt : 0.0;
        final remain = totalSize - sent;
        final eta = instMbS > 0.01 ? (remain / (1024 * 1024)) / instMbS : 0.0;
        reply.send({
          'type': 'progress',
          'bytes': sent,
          'speedMbS': instMbS,
          'etaSeconds': eta,
        });
        lastReportBytes = sent;
        tickSw.reset();
      }
    }

    if (canceled || paused) {
      socket.add(DataFrame.cancel(reason: canceled ? 'canceled' : 'paused', seq: seq + 1).encode());
      await socket.flush();
      reply.send({
        'type': canceled ? 'canceled' : 'paused',
        'bytes': sent,
      });
      return;
    }

    final localHash = hasher.finalize();
    seq++;
    socket.add(DataFrame.end(meta: {'hash': localHash, 'algo': algo}, seq: seq).encode());
    await socket.flush();

    final resp = await reader.readNext().timeout(const Duration(minutes: 5));
    totalSw.stop();
    if (resp == null) {
      reply.send({
        'type': 'error',
        'code': 'ERR_DISCONNECTED',
        'msg': '服务端在确认落盘前断开了数据连接',
      });
      return;
    }

    Map<String, dynamic> payload = const {};
    if (resp.payload.isNotEmpty) {
      try {
        payload = jsonDecode(utf8.decode(resp.payload)) as Map<String, dynamic>;
      } catch (_) {}
    }

    if (resp.type == DataFrame.typeCancel || payload['ok'] == false) {
      reply.send({
        'type': 'error',
        'code': (payload['code'] ?? 'ERR_INTERNAL').toString(),
        'msg': (payload['msg'] ?? '传输校验或落盘失败').toString(),
      });
      return;
    }

    final secs = totalSw.elapsedMicroseconds / 1e6;
    final safeSecs = secs > 0.0005 ? secs : 0.0005;
    final clientRate = (sent / (1024 * 1024)) / safeSecs;
    final serverRate = (payload['rate_mb_s'] as num?)?.toDouble() ?? 0.0;
    final effectiveRate = (serverRate.isFinite && serverRate > 0.0) ? serverRate : clientRate;

    reply.send({
      'type': 'done',
      'bytes': sent,
      'localHash': localHash,
      'remoteHash': (payload['hash'] ?? localHash).toString(),
      'elapsedMs': totalSw.elapsedMilliseconds,
      'elapsedUs': totalSw.elapsedMicroseconds,
      'rateMbS': effectiveRate,
      'resumed': payload['resumed'] == true,
      'elf': payload['elf'],
    });
  } catch (e) {
    reply.send({
      'type': 'error',
      'code': 'ERR_INTERNAL',
      'msg': '上传异常: $e',
    });
  } finally {
    ctrlPort.close();
    await reader?.close();
    await raf?.close();
    try {
      await socket?.close();
    } catch (_) {}
    socket?.destroy();
  }
}

/// Spawns an Isolate to download a remote file over TCP data channel with 100ms throttled progress.
Future<TransferWorkerHandle> startDownloadIsolate({
  required String host,
  required int dataPort,
  required String taskId,
  required String localPath,
  required int totalSize,
  required String algo,
}) async {
  final outPort = ReceivePort();
  final ctrlReady = Completer<SendPort>();
  final streamCtrl = StreamController<Map<String, dynamic>>.broadcast();
  SendPort? workerCtrl;

  outPort.listen((dynamic msg) {
    if (msg is SendPort) {
      workerCtrl = msg;
      if (!ctrlReady.isCompleted) ctrlReady.complete(msg);
      return;
    }
    if (msg is Map<String, dynamic>) {
      streamCtrl.add(msg);
      if (msg['type'] == 'done' || msg['type'] == 'error' || msg['type'] == 'paused' || msg['type'] == 'canceled') {
        outPort.close();
        unawaited(streamCtrl.close());
      }
    }
  });

  await Isolate.spawn(_downloadEntry, {
    'reply': outPort.sendPort,
    'host': host,
    'dataPort': dataPort,
    'taskId': taskId,
    'localPath': localPath,
    'totalSize': totalSize,
    'algo': algo,
  });

  await ctrlReady.future.timeout(const Duration(seconds: 3), onTimeout: () {
    return outPort.sendPort;
  });

  return TransferWorkerHandle(
    events: streamCtrl.stream,
    cancel: () => workerCtrl?.send('cancel'),
    pause: () => workerCtrl?.send('pause'),
  );
}

Future<void> _downloadEntry(Map<String, dynamic> args) async {
  final reply = args['reply'] as SendPort;
  final ctrlPort = ReceivePort();
  reply.send(ctrlPort.sendPort);

  bool paused = false;
  bool canceled = false;
  ctrlPort.listen((dynamic cmd) {
    if (cmd == 'pause') paused = true;
    if (cmd == 'cancel') canceled = true;
  });

  Socket? socket;
  IOSink? sink;
  FrameStreamReader? reader;
  try {
    final host = args['host'] as String;
    final dataPort = args['dataPort'] as int;
    final taskId = args['taskId'] as String;
    final localPath = args['localPath'] as String;
    final totalSize = args['totalSize'] as int;
    final algo = (args['algo'] as String).toLowerCase();

    final partPath = '$localPath.rkpart';
    final partFile = File(partPath);
    await partFile.parent.create(recursive: true);

    socket = await Socket.connect(host, dataPort, timeout: const Duration(seconds: 6));
    socket.setOption(SocketOption.tcpNoDelay, true);
    reader = FrameStreamReader(socket);
    socket.add(DataFrame.bind(taskId, seq: 1).encode());
    await socket.flush();

    final outSink = partFile.openWrite(mode: FileMode.write);
    sink = outSink;
    final hasher = _StreamingDigest(algo);
    int received = 0;
    int lastReportBytes = 0;
    final totalSw = Stopwatch()..start();
    final tickSw = Stopwatch()..start();
    String? remoteHash;

    while (!canceled && !paused) {
      final frame = await reader.readNext().timeout(const Duration(seconds: 60));
      if (frame == null) break;
      if (frame.type == DataFrame.typeCancel) {
        String msg = '下载被板端终止';
        try {
          final m = jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>;
          msg = (m['msg'] ?? msg).toString();
        } catch (_) {}
        await outSink.close();
        sink = null;
        reply.send({'type': 'error', 'code': 'ERR_REMOTE', 'msg': msg});
        return;
      }
      if (frame.type == DataFrame.typeData) {
        outSink.add(frame.payload);
        hasher.add(frame.payload);
        received += frame.payload.length;
        if (tickSw.elapsedMilliseconds >= 100 || (totalSize > 0 && received >= totalSize)) {
          final dt = tickSw.elapsedMicroseconds / 1e6;
          final delta = received - lastReportBytes;
          final speed = dt > 0 ? (delta / (1024 * 1024)) / dt : 0.0;
          final remain = totalSize - received;
          final eta = speed > 0.01 ? (remain / (1024 * 1024)) / speed : 0.0;
          reply.send({
            'type': 'progress',
            'bytes': received,
            'speedMbS': speed,
            'etaSeconds': eta,
          });
          lastReportBytes = received;
          tickSw.reset();
        }
      } else if (frame.type == DataFrame.typeEnd) {
        if (frame.payload.isNotEmpty) {
          try {
            final m = jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>;
            remoteHash = m['hash']?.toString();
          } catch (_) {}
        }
        break;
      }
    }

    await outSink.flush();
    await outSink.close();
    sink = null;
    totalSw.stop();

    if (canceled || paused) {
      socket.add(DataFrame.cancel(reason: canceled ? 'canceled' : 'paused').encode());
      await socket.flush();
      if (canceled) {
        try {
          if (await partFile.exists()) await partFile.delete();
        } catch (_) {}
      }
      reply.send({'type': canceled ? 'canceled' : 'paused', 'bytes': received});
      return;
    }

    final localHash = hasher.finalize();
    if (remoteHash != null &&
        remoteHash.isNotEmpty &&
        remoteHash.toLowerCase() != localHash.toLowerCase()) {
      reply.send({
        'type': 'error',
        'code': 'ERR_HASH_MISMATCH',
        'msg': '下载校验失败（本地与板端哈希不一致），已保留 .rkpart 且未覆盖原文件',
      });
      return;
    }

    // Atomic promotion on local disk.
    final dest = File(localPath);
    if (await dest.exists()) {
      await dest.delete();
    }
    await partFile.rename(localPath);

    final secs = totalSw.elapsedMicroseconds / 1e6;
    final safeSecs = secs > 0.0005 ? secs : 0.0005;
    reply.send({
      'type': 'done',
      'bytes': received,
      'localHash': localHash,
      'remoteHash': remoteHash ?? localHash,
      'elapsedMs': totalSw.elapsedMilliseconds,
      'elapsedUs': totalSw.elapsedMicroseconds,
      'rateMbS': (received / (1024 * 1024)) / safeSecs,
    });
  } catch (e) {
    reply.send({'type': 'error', 'code': 'ERR_INTERNAL', 'msg': '下载异常: $e'});
  } finally {
    ctrlPort.close();
    await reader?.close();
    try {
      await sink?.close();
    } catch (_) {}
    try {
      await socket?.close();
    } catch (_) {}
    socket?.destroy();
  }
}
