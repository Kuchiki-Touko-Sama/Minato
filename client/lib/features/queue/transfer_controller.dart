import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/elf/elf_inspector.dart';
import '../../core/network/control_client.dart';
import '../../core/protocol/models.dart';
import '../../core/transfer/transfer_worker.dart';

class SpeedSample {
  const SpeedSample(this.timeSec, this.mbPerSec);
  final int timeSec;
  final double mbPerSec;
}

class TransferController extends ChangeNotifier {
  TransferController({
    required this.client,
    required this.onRemoteMutated,
    required this.onLocalMutated,
    required this.onVerifyRecord,
    required this.onAutoRunTrigger,
    required this.onNotice,
  }) {
    _seedInitialSamples();
    _sampleTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final sumSpeed = _tasks
          .where((t) => t.status == TransferStatus.running)
          .fold<double>(0.0, (acc, t) => acc + t.speedMbS);
      if (_samples.isNotEmpty && _samples.last.timeSec == nowSec) {
        if (sumSpeed > _samples.last.mbPerSec) {
          final last = _samples.removeLast();
          _samples.add(SpeedSample(last.timeSec, sumSpeed));
        }
      } else {
        _samples.add(SpeedSample(nowSec, sumSpeed));
      }
      while (_samples.length > 60) {
        _samples.removeFirst();
      }
      if (sumSpeed > 0 ||
          _tasks.any((t) => t.status == TransferStatus.running) ||
          _samples.any((s) => s.mbPerSec > 0)) {
        notifyListeners();
      }
    });
  }

  void _seedInitialSamples() {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (int i = 59; i >= 0; i--) {
      _samples.add(SpeedSample(nowSec - i, 0.0));
    }
  }

  void _recordSpeedSample(double mbPerSec) {
    if (!mbPerSec.isFinite || mbPerSec <= 0) return;
    _lastMeasuredSpeedMbS = mbPerSec;
    if (mbPerSec > _peakSpeedMbS) _peakSpeedMbS = mbPerSec;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (_samples.isNotEmpty && _samples.last.timeSec == nowSec) {
      final prev = _samples.removeLast();
      _samples.add(
        SpeedSample(nowSec, mbPerSec > prev.mbPerSec ? mbPerSec : prev.mbPerSec),
      );
    } else {
      _samples.add(SpeedSample(nowSec, mbPerSec));
      while (_samples.length > 60) {
        _samples.removeFirst();
      }
    }
  }

  final ControlClient client;
  final VoidCallback onRemoteMutated;
  final VoidCallback onLocalMutated;
  final ValueChanged<VerifyRecord> onVerifyRecord;
  final Future<void> Function(String remotePath, String args) onAutoRunTrigger;
  final ValueChanged<String> onNotice;

  static const int maxConcurrent = 1; // Sequential predictable classroom throughput.

  final List<TransferTaskModel> _tasks = [];
  final Map<String, TransferWorkerHandle> _activeHandles = {};
  final Queue<SpeedSample> _samples = Queue();
  Timer? _sampleTimer;
  int _seq = 1;
  double _lastMeasuredSpeedMbS = 0;
  double _peakSpeedMbS = 0;

  List<TransferTaskModel> get tasks => List.unmodifiable(_tasks);
  List<SpeedSample> get speedSamples => List.unmodifiable(_samples);
  double get lastMeasuredSpeedMbS => _lastMeasuredSpeedMbS;
  double get peakSpeedMbS => _peakSpeedMbS;
  double get currentSpeedMbS => _tasks
      .where((t) => t.status == TransferStatus.running)
      .fold<double>(0.0, (acc, t) => acc + t.speedMbS);
  bool get hasRunningTask => _tasks.any((t) => t.status == TransferStatus.running);
  int get activeCount =>
      _tasks.where((t) => t.status == TransferStatus.running || t.status == TransferStatus.queued).length;

  Future<void> enqueueUpload({
    required String localPath,
    required String remotePath,
    required String algo,
    bool overwrite = false,
    bool ensureExec = false,
    bool autoRun = false,
    String runArgs = '',
    ElfCheckResult? elf,
  }) async {
    final f = File(localPath);
    final stat = await f.stat();
    final task = TransferTaskModel(
      id: 'u-${_seq++}',
      direction: TransferDirection.upload,
      fileName: localPath.split(RegExp(r'[/\\]')).last,
      localPath: localPath,
      remotePath: remotePath,
      totalSize: stat.size,
      mtime: stat.modified.millisecondsSinceEpoch ~/ 1000,
      algo: algo,
      overwrite: overwrite,
      ensureExec: ensureExec,
      autoRun: autoRun,
      runArgs: runArgs,
      elfResult: elf,
    );
    _tasks.insert(0, task);
    notifyListeners();
    _pumpQueue();
  }

  void enqueueDownload({
    required String remotePath,
    required String localPath,
    required int totalSize,
    required int mtime,
    required String algo,
  }) {
    final task = TransferTaskModel(
      id: 'd-${_seq++}',
      direction: TransferDirection.download,
      fileName: remotePath.split('/').last,
      localPath: localPath,
      remotePath: remotePath,
      totalSize: totalSize,
      mtime: mtime,
      algo: algo,
    );
    _tasks.insert(0, task);
    notifyListeners();
    _pumpQueue();
  }

  void pauseTask(String id) {
    final task = _tasks.where((t) => t.id == id).firstOrNull;
    if (task == null) return;
    if (task.status == TransferStatus.queued) {
      task.status = TransferStatus.paused;
      task.speedMbS = 0;
      notifyListeners();
      return;
    }
    _activeHandles[id]?.pause();
  }

  void resumeTask(String id) {
    final task = _tasks.where((t) => t.id == id).firstOrNull;
    if (task == null) return;
    if (task.status == TransferStatus.paused || task.status == TransferStatus.failed) {
      task.status = TransferStatus.queued;
      task.errorMsg = null;
      task.errorCode = null;
      notifyListeners();
      _pumpQueue();
    }
  }

  void cancelTask(String id) {
    final task = _tasks.where((t) => t.id == id).firstOrNull;
    if (task == null) return;
    if (_activeHandles.containsKey(id)) {
      _activeHandles[id]?.cancel();
    } else {
      task.status = TransferStatus.canceled;
      task.speedMbS = 0;
      notifyListeners();
    }
  }

  void clearFinished() {
    _tasks.removeWhere((t) =>
        t.status == TransferStatus.completed ||
        t.status == TransferStatus.canceled);
    notifyListeners();
  }

  void cancelAllOnDisconnect() {
    for (final h in _activeHandles.values) {
      h.cancel();
    }
    _activeHandles.clear();
    for (final t in _tasks) {
      if (t.status == TransferStatus.running || t.status == TransferStatus.queued) {
        t.status = TransferStatus.paused;
        t.speedMbS = 0;
      }
    }
    notifyListeners();
  }

  void _pumpQueue() {
    if (!client.isConnected) return;
    if (_activeHandles.length >= maxConcurrent) return;
    final next = _tasks.reversed.where((t) => t.status == TransferStatus.queued).firstOrNull;
    if (next == null) return;
    if (next.direction == TransferDirection.upload) {
      unawaited(_runUpload(next));
    } else {
      unawaited(_runDownload(next));
    }
  }

  Future<void> _runUpload(TransferTaskModel task) async {
    task.status = TransferStatus.running;
    task.errorMsg = null;
    notifyListeners();

    try {
      final init = await client.uploadInit(
        remotePath: task.remotePath,
        size: task.totalSize,
        mtime: task.mtime,
        algo: task.algo,
        overwrite: task.overwrite,
        ensureExec: task.ensureExec,
      );
      final taskId = (init['task_id'] ?? '').toString();
      final offset = (init['offset'] as num?)?.toInt() ?? 0;
      final chunkSize = (init['chunk_size'] as num?)?.toInt() ?? (256 * 1024);

      task.resumeOffset = offset;
      task.transferredBytes = offset;
      notifyListeners();

      final handle = await startUploadIsolate(
        host: client.config.host,
        dataPort: client.config.dataPort,
        taskId: taskId,
        localPath: task.localPath,
        totalSize: task.totalSize,
        offset: offset,
        chunkSize: chunkSize,
        algo: task.algo,
      );
      _activeHandles[task.id] = handle;

      handle.events.listen((evt) {
        final type = evt['type'] as String?;
        switch (type) {
          case 'progress':
            task.transferredBytes = (evt['bytes'] as num?)?.toInt() ?? task.transferredBytes;
            task.speedMbS = (evt['speedMbS'] as num?)?.toDouble() ?? 0;
            task.etaSeconds = (evt['etaSeconds'] as num?)?.toDouble() ?? 0;
            _recordSpeedSample(task.speedMbS);
            notifyListeners();
          case 'paused':
            task.status = TransferStatus.paused;
            task.transferredBytes = (evt['bytes'] as num?)?.toInt() ?? task.transferredBytes;
            task.speedMbS = 0;
            _activeHandles.remove(task.id);
            notifyListeners();
            _pumpQueue();
          case 'canceled':
            task.status = TransferStatus.canceled;
            task.speedMbS = 0;
            _activeHandles.remove(task.id);
            notifyListeners();
            _pumpQueue();
          case 'error':
            task.status = TransferStatus.failed;
            task.errorCode = evt['code']?.toString();
            task.errorMsg = evt['msg']?.toString() ?? '上传失败';
            task.speedMbS = 0;
            _activeHandles.remove(task.id);
            onNotice('上传失败：${task.fileName} — ${task.errorMsg}');
            notifyListeners();
            _pumpQueue();
          case 'done':
            task.status = TransferStatus.completed;
            task.transferredBytes = task.totalSize;
            task.speedMbS = 0;
            task.etaSeconds = 0;
            task.hash = evt['localHash']?.toString();
            task.remoteHash = evt['remoteHash']?.toString();
            final elapsedMs = (evt['elapsedMs'] as num?)?.toInt() ?? 0;
            final rateMbS = (evt['rateMbS'] as num?)?.toDouble() ?? 0.0;
            task.lastRateMbS = rateMbS;
            _recordSpeedSample(rateMbS);
            final elfMap = evt['elf'];
            if (elfMap is Map<String, dynamic>) {
              task.elfResult = ElfCheckResult.fromJson(elfMap);
            }
            _activeHandles.remove(task.id);
            onRemoteMutated();
            onVerifyRecord(VerifyRecord(
              id: 'vr-${DateTime.now().microsecondsSinceEpoch}',
              timestamp: DateTime.now(),
              localName: task.fileName,
              localPath: task.localPath,
              remoteName: task.remotePath.split('/').last,
              remotePath: task.remotePath,
              algo: task.algo,
              size: task.totalSize,
              localHash: task.hash ?? '',
              remoteHash: task.remoteHash ?? '',
              localElapsedMs: elapsedMs,
              remoteElapsedMs: elapsedMs,
              localRateMbS: rateMbS,
              remoteRateMbS: rateMbS,
              sourceLabel: task.resumeOffset > 0 ? '续传校验' : '传后校验',
            ));
            notifyListeners();
            _pumpQueue();
            // Trigger auto-run only if matching ARM64 ELF & verified!
            final elfOk = task.elfResult?.isElf == true &&
                task.elfResult?.compat == ElfCompat.ok &&
                (task.hash ?? '').toLowerCase() == (task.remoteHash ?? '').toLowerCase();
            if (task.autoRun && elfOk) {
              unawaited(onAutoRunTrigger(task.remotePath, task.runArgs));
            } else if (task.autoRun && !elfOk) {
              onNotice('未触发自动运行：目标文件并非匹配的 ARM64 ELF 或校验未通过');
            }
        }
      });
    } catch (e) {
      task.status = TransferStatus.failed;
      task.errorMsg = e is AgentException ? e.message : '$e';
      task.speedMbS = 0;
      _activeHandles.remove(task.id);
      onNotice('上传初始化失败：${task.errorMsg}');
      notifyListeners();
      _pumpQueue();
    }
  }

  Future<void> _runDownload(TransferTaskModel task) async {
    task.status = TransferStatus.running;
    task.errorMsg = null;
    notifyListeners();

    try {
      final init = await client.downloadInit(
        remotePath: task.remotePath,
        offset: 0,
        algo: task.algo,
      );
      final taskId = (init['task_id'] ?? '').toString();
      final total = (init['size'] as num?)?.toInt() ?? task.totalSize;

      final handle = await startDownloadIsolate(
        host: client.config.host,
        dataPort: client.config.dataPort,
        taskId: taskId,
        localPath: task.localPath,
        totalSize: total,
        algo: task.algo,
      );
      _activeHandles[task.id] = handle;

      handle.events.listen((evt) {
        final type = evt['type'] as String?;
        switch (type) {
          case 'progress':
            task.transferredBytes = (evt['bytes'] as num?)?.toInt() ?? task.transferredBytes;
            task.speedMbS = (evt['speedMbS'] as num?)?.toDouble() ?? 0;
            task.etaSeconds = (evt['etaSeconds'] as num?)?.toDouble() ?? 0;
            _recordSpeedSample(task.speedMbS);
            notifyListeners();
          case 'paused':
            task.status = TransferStatus.paused;
            task.speedMbS = 0;
            _activeHandles.remove(task.id);
            notifyListeners();
            _pumpQueue();
          case 'canceled':
            task.status = TransferStatus.canceled;
            task.speedMbS = 0;
            _activeHandles.remove(task.id);
            notifyListeners();
            _pumpQueue();
          case 'error':
            task.status = TransferStatus.failed;
            task.errorCode = evt['code']?.toString();
            task.errorMsg = evt['msg']?.toString() ?? '下载失败';
            task.speedMbS = 0;
            _activeHandles.remove(task.id);
            onNotice('下载失败：${task.fileName} — ${task.errorMsg}');
            notifyListeners();
            _pumpQueue();
          case 'done':
            task.status = TransferStatus.completed;
            task.transferredBytes = total;
            task.speedMbS = 0;
            task.etaSeconds = 0;
            task.hash = evt['localHash']?.toString();
            task.remoteHash = evt['remoteHash']?.toString();
            final elapsedMs = (evt['elapsedMs'] as num?)?.toInt() ?? 0;
            final rateMbS = (evt['rateMbS'] as num?)?.toDouble() ?? 0.0;
            task.lastRateMbS = rateMbS;
            _recordSpeedSample(rateMbS);
            _activeHandles.remove(task.id);
            onLocalMutated();
            onVerifyRecord(VerifyRecord(
              id: 'vr-${DateTime.now().microsecondsSinceEpoch}',
              timestamp: DateTime.now(),
              localName: task.fileName,
              localPath: task.localPath,
              remoteName: task.remotePath.split('/').last,
              remotePath: task.remotePath,
              algo: task.algo,
              size: total,
              localHash: task.hash ?? '',
              remoteHash: task.remoteHash ?? '',
              localElapsedMs: elapsedMs,
              remoteElapsedMs: elapsedMs,
              localRateMbS: rateMbS,
              remoteRateMbS: rateMbS,
              sourceLabel: '下载校验',
            ));
            notifyListeners();
            _pumpQueue();
        }
      });
    } catch (e) {
      task.status = TransferStatus.failed;
      task.errorMsg = e is AgentException ? e.message : '$e';
      task.speedMbS = 0;
      _activeHandles.remove(task.id);
      onNotice('下载初始化失败：${task.errorMsg}');
      notifyListeners();
      _pumpQueue();
    }
  }

  /// Helper to inspect ELF before uploading.
  Future<ElfCheckResult> inspectLocalElf(String path) =>
      ElfInspector.inspectFile(path);

  @override
  void dispose() {
    _sampleTimer?.cancel();
    for (final h in _activeHandles.values) {
      h.cancel();
    }
    super.dispose();
  }
}
