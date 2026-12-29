import 'package:flutter/foundation.dart';

import '../../core/network/control_client.dart';
import '../../core/protocol/models.dart';
import '../../core/transfer/transfer_worker.dart';

class VerifyController extends ChangeNotifier {
  VerifyController(this.client);

  final ControlClient client;
  static const int maxHistory = 50;

  final List<VerifyRecord> _history = [];
  bool _running = false;
  String _algo = 'sha256';
  String? _statusMsg;

  List<VerifyRecord> get history => List.unmodifiable(_history);
  VerifyRecord? get latest => _history.isEmpty ? null : _history.first;
  bool get running => _running;
  String get algo => _algo;
  String? get statusMsg => _statusMsg;

  void setAlgo(String algo) {
    _algo = algo;
    notifyListeners();
  }

  void addRecord(VerifyRecord record) {
    _history.insert(0, record);
    if (_history.length > maxHistory) {
      _history.removeRange(maxHistory, _history.length);
    }
    notifyListeners();
  }

  Future<void> compareFiles({
    required String localPath,
    required String localName,
    required String remotePath,
    required String remoteName,
  }) async {
    if (!client.isConnected || _running) return;
    _running = true;
    _statusMsg = '正在并行计算 PC 与板端 $_algo 哈希...';
    notifyListeners();

    try {
      final results = await Future.wait([
        computeLocalFileHashInIsolate(localPath, _algo),
        client.verifyHash(remotePath, _algo),
      ]);
      final localRes = results[0];
      final remoteRes = results[1];

      addRecord(VerifyRecord(
        id: 'cmp-${DateTime.now().microsecondsSinceEpoch}',
        timestamp: DateTime.now(),
        localName: localName,
        localPath: localPath,
        remoteName: remoteName,
        remotePath: remotePath,
        algo: _algo,
        size: localRes.size,
        localHash: localRes.hash,
        remoteHash: remoteRes.hash,
        localElapsedMs: localRes.elapsedMs,
        remoteElapsedMs: remoteRes.elapsedMs,
        localRateMbS: localRes.rateMbS,
        remoteRateMbS: remoteRes.rateMbS,
        sourceLabel: '对比校验',
      ));
      _statusMsg = null;
    } catch (e) {
      final msg = e is AgentException ? e.message : '$e';
      addRecord(VerifyRecord(
        id: 'err-${DateTime.now().microsecondsSinceEpoch}',
        timestamp: DateTime.now(),
        localName: localName,
        localPath: localPath,
        remoteName: remoteName,
        remotePath: remotePath,
        algo: _algo,
        size: 0,
        localHash: '',
        remoteHash: '',
        localElapsedMs: 0,
        remoteElapsedMs: 0,
        localRateMbS: 0,
        remoteRateMbS: 0,
        sourceLabel: '对比校验',
        errorMsg: msg,
      ));
      _statusMsg = msg;
    } finally {
      _running = false;
      notifyListeners();
    }
  }
}
