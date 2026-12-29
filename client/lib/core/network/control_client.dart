import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../protocol/models.dart';

enum LinkState { disconnected, connecting, connected }

/// TCP :9000 NDJSON control channel client with handshake, 3s heartbeat/RTT,
/// optional auto-reconnect, and event broadcast streams.
class ControlClient {
  ControlClient({
    this.clientVer = '0.1.0',
  });

  final String clientVer;

  Socket? _socket;
  StreamSubscription<String>? _lineSub;
  Timer? _pingTimer;
  Timer? _reconnectTimer;

  int _nextId = 1;
  final Map<int, Completer<AgentResponse>> _pending = {};

  ConnectionConfig config = const ConnectionConfig();
  bool autoReconnect = false;
  bool _manualDisconnect = false;

  LinkState _state = LinkState.disconnected;
  HandshakeInfo? _handshake;
  int? _rttMs;
  String? _lastError;

  final StreamController<LinkState> _stateCtrl = StreamController.broadcast();
  final StreamController<int?> _rttCtrl = StreamController.broadcast();
  final StreamController<TelemetrySnapshot> _telemetryCtrl =
      StreamController.broadcast();
  final StreamController<Map<String, dynamic>> _runOutputCtrl =
      StreamController.broadcast();
  final StreamController<Map<String, dynamic>> _runExitCtrl =
      StreamController.broadcast();
  final StreamController<String> _noticeCtrl = StreamController.broadcast();

  LinkState get state => _state;
  bool get isConnected => _state == LinkState.connected;
  HandshakeInfo? get handshake => _handshake;
  int? get rttMs => _rttMs;
  String? get lastError => _lastError;

  Stream<LinkState> get onStateChanged => _stateCtrl.stream;
  Stream<int?> get onRttChanged => _rttCtrl.stream;
  Stream<TelemetrySnapshot> get onTelemetry => _telemetryCtrl.stream;
  Stream<Map<String, dynamic>> get onRunOutput => _runOutputCtrl.stream;
  Stream<Map<String, dynamic>> get onRunExit => _runExitCtrl.stream;
  Stream<String> get onNotice => _noticeCtrl.stream;

  void _setState(LinkState next) {
    if (_state != next) {
      _state = next;
      _stateCtrl.add(next);
    }
  }

  Future<HandshakeInfo> connect(ConnectionConfig cfg) async {
    _manualDisconnect = false;
    _reconnectTimer?.cancel();
    await _teardownSocket();

    config = cfg;
    _lastError = null;
    _setState(LinkState.connecting);

    try {
      final sock = await Socket.connect(
        cfg.host.trim(),
        cfg.ctrlPort,
        timeout: const Duration(seconds: 6),
      );
      sock.setOption(SocketOption.tcpNoDelay, true);
      _socket = sock;

      _lineSub = utf8.decoder
          .bind(sock)
          .transform(const LineSplitter())
          .listen(
            _onLine,
            onError: (Object e) => _handleDisconnect('控制通道错误: $e'),
            onDone: () => _handleDisconnect('与开发板控制通道断开'),
          );

      final res = await send('handshake', {
        'client_ver': clientVer,
        'token': cfg.token,
      });
      final info = HandshakeInfo.fromJson(res.payload ?? const {});
      _handshake = info;
      _setState(LinkState.connected);
      _startHeartbeat();
      // Immediate ping + telemetry refresh.
      unawaited(_sendPing());
      return info;
    } catch (e) {
      _lastError = e is AgentException ? e.message : '连接失败: $e';
      await _teardownSocket();
      _setState(LinkState.disconnected);
      _scheduleReconnectIfNeeded();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    await _teardownSocket();
    _handshake = null;
    _rttMs = null;
    _rttCtrl.add(null);
    _setState(LinkState.disconnected);
  }

  Future<void> _teardownSocket() async {
    _pingTimer?.cancel();
    _pingTimer = null;
    final sub = _lineSub;
    _lineSub = null;
    await sub?.cancel();
    final sock = _socket;
    _socket = null;
    try {
      await sock?.close();
    } catch (_) {}
    sock?.destroy();

    if (_pending.isNotEmpty) {
      final err = const AgentException('ERR_DISCONNECTED', '连接已断开，挂起请求已清理');
      for (final c in _pending.values) {
        if (!c.isCompleted) c.completeError(err);
      }
      _pending.clear();
    }
  }

  void _handleDisconnect(String reason) {
    if (_state == LinkState.disconnected) return;
    _lastError = reason;
    _noticeCtrl.add(reason);
    unawaited(_teardownSocket());
    _handshake = null;
    _rttMs = null;
    _rttCtrl.add(null);
    _setState(LinkState.disconnected);
    _scheduleReconnectIfNeeded();
  }

  void _scheduleReconnectIfNeeded() {
    if (_manualDisconnect || !autoReconnect) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), () async {
      if (_manualDisconnect || _state != LinkState.disconnected) return;
      try {
        await connect(config);
      } catch (_) {}
    });
  }

  void _startHeartbeat() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_sendPing());
    });
  }

  Future<void> _sendPing() async {
    if (_socket == null) return;
    final sentAt = DateTime.now().millisecondsSinceEpoch;
    try {
      await send('ping', {'ts': sentAt}, const Duration(seconds: 5), true);
      final rtt = DateTime.now().millisecondsSinceEpoch - sentAt;
      _rttMs = rtt < 0 ? 0 : rtt;
      _rttCtrl.add(_rttMs);
    } catch (_) {
      // Disconnection handler handles cleanup.
    }
  }

  void _onLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    Map<String, dynamic> obj;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map<String, dynamic>) return;
      obj = decoded;
    } catch (_) {
      return;
    }

    final type = obj['type'];
    if (type == 'evt') {
      final event = (obj['event'] ?? '').toString();
      final payload = obj['payload'] is Map<String, dynamic>
          ? obj['payload'] as Map<String, dynamic>
          : const <String, dynamic>{};
      switch (event) {
        case 'telemetry':
          _telemetryCtrl.add(TelemetrySnapshot.fromJson(payload));
        case 'run_output':
          _runOutputCtrl.add(payload);
        case 'run_exit':
          _runExitCtrl.add(payload);
      }
      return;
    }

    if (type == 'res') {
      final res = AgentResponse.fromJson(obj);
      final completer = _pending.remove(res.id);
      if (completer != null && !completer.isCompleted) {
        if (res.ok) {
          completer.complete(res);
        } else {
          // Special case: kmod_load/unload carry useful dmesg_tail even on error.
          if (res.payload != null &&
              (res.payload!.containsKey('dmesg_tail'))) {
            completer.complete(res);
          } else {
            completer.completeError(AgentException(res.code, res.msg));
          }
        }
      }
    }
  }

  Future<AgentResponse> send(
    String cmd, [
    Map<String, dynamic>? payload,
    Duration timeout = const Duration(seconds: 15),
    bool allowWhileConnecting = false,
  ]) async {
    final sock = _socket;
    if (sock == null || (!allowWhileConnecting && _state != LinkState.connected && cmd != 'handshake')) {
      throw const AgentException('ERR_DISCONNECTED', '尚未连接到 RK3588 开发板');
    }
    final id = _nextId++;
    final completer = Completer<AgentResponse>();
    _pending[id] = completer;

    final req = jsonEncode({
      'id': id,
      'type': 'req',
      'cmd': cmd,
      'payload': ?payload,
    });
    try {
      sock.write('$req\n');
    } catch (e) {
      _pending.remove(id);
      throw AgentException('ERR_INTERNAL', '发送控制指令失败: $e');
    }

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw AgentException('ERR_TIMEOUT', '指令 "$cmd" 响应超时');
      },
    );
  }

  Future<(String path, List<RemoteFileItem> items)> listDir(String path) async {
    final res = await send('list', {'path': path});
    final p = res.payload ?? const {};
    final actualPath = (p['path'] ?? path).toString();
    final raw = p['items'] as List<dynamic>? ?? const [];
    final items = raw
        .whereType<Map<String, dynamic>>()
        .map(RemoteFileItem.fromJson)
        .toList(growable: false);
    return (actualPath, items);
  }

  Future<void> mkdir(String path) async {
    await send('mkdir', {'path': path});
  }

  Future<void> rename(String path, String newPath) async {
    await send('rename', {'path': path, 'new_path': newPath});
  }

  Future<void> deletePath(String path, {bool recursive = true}) async {
    await send('delete', {'path': path, 'recursive': recursive});
  }

  Future<void> chmodExec(String path) async {
    await send('chmod_exec', {'path': path});
  }

  Future<ElfCheckResult> inspectElf(String path) async {
    final res = await send('elf_inspect', {'path': path});
    return ElfCheckResult.fromJson(res.payload ?? const {});
  }

  Future<Map<String, dynamic>> uploadInit({
    required String remotePath,
    required int size,
    required int mtime,
    required String algo,
    required bool overwrite,
    required bool ensureExec,
  }) async {
    final res = await send('upload_init', {
      'remote_path': remotePath,
      'size': size,
      'mtime': mtime,
      'algo': algo,
      'overwrite': overwrite,
      'ensure_exec': ensureExec,
    });
    return res.payload ?? const {};
  }

  Future<Map<String, dynamic>> downloadInit({
    required String remotePath,
    required int offset,
    required String algo,
  }) async {
    final res = await send('download_init', {
      'remote_path': remotePath,
      'offset': offset,
      'algo': algo,
    });
    return res.payload ?? const {};
  }

  Future<HashResult> verifyHash(String path, String algo) async {
    final res = await send(
      'verify_hash',
      {'path': path, 'algo': algo},
      const Duration(minutes: 5),
    );
    return HashResult.fromJson(res.payload ?? const {});
  }

  Future<({String runId, int pid})> runStart({
    required String path,
    required List<String> args,
    String? cwd,
    bool ensureExec = true,
    bool keepAlive = false,
  }) async {
    final res = await send('run_start', {
      'path': path,
      'args': args,
      if (cwd != null && cwd.isNotEmpty) 'cwd': cwd,
      'ensure_exec': ensureExec,
      'keep_alive': keepAlive,
    });
    final p = res.payload ?? const {};
    return (
      runId: (p['run_id'] ?? '').toString(),
      pid: (p['pid'] as num?)?.toInt() ?? 0,
    );
  }

  Future<bool> runStop({required String runId, required bool force}) async {
    final res = await send(
      'run_stop',
      {'run_id': runId, 'force': force},
      const Duration(seconds: 10),
    );
    return res.payload?['stopped'] == true;
  }

  Future<TelemetrySnapshot> getTelemetry() async {
    final res = await send('telemetry_get');
    return TelemetrySnapshot.fromJson(res.payload ?? const {});
  }

  Future<List<ProcInfo>> procList({bool onlyPorts = false}) async {
    final res = await send('proc_list', {'only_ports': onlyPorts});
    final raw = res.payload?['procs'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(ProcInfo.fromJson)
        .toList(growable: false);
  }

  Future<void> procKill(int pid, {required bool force}) async {
    await send('proc_kill', {'pid': pid, 'force': force});
  }

  Future<List<ModuleInfo>> kmodList() async {
    final res = await send('kmod_list');
    final raw = res.payload?['modules'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(ModuleInfo.fromJson)
        .toList(growable: false);
  }

  Future<KmodOpResult> kmodLoad({
    required String path,
    required List<String> params,
    int dmesgLines = 30,
  }) async {
    final res = await send('kmod_load', {
      'path': path,
      'params': params,
      'dmesg_lines': dmesgLines,
    });
    return KmodOpResult.fromJson(
      res.payload ?? const {},
      okOverride: res.ok,
      errorMsg: res.ok ? '' : res.msg,
    );
  }

  Future<KmodOpResult> kmodUnload({
    required String name,
    int dmesgLines = 30,
  }) async {
    final res = await send('kmod_unload', {
      'name': name,
      'dmesg_lines': dmesgLines,
    });
    return KmodOpResult.fromJson(
      res.payload ?? const {},
      okOverride: res.ok,
      errorMsg: res.ok ? '' : res.msg,
    );
  }

  Future<List<String>> dmesgTail({int lines = 30}) async {
    final res = await send('dmesg_tail', {'lines': lines});
    final raw = res.payload?['lines'] as List<dynamic>? ?? const [];
    return raw.map((e) => e.toString()).toList(growable: false);
  }

  Future<void> dispose() async {
    await disconnect();
    await _stateCtrl.close();
    await _rttCtrl.close();
    await _telemetryCtrl.close();
    await _runOutputCtrl.close();
    await _runExitCtrl.close();
    await _noticeCtrl.close();
  }
}
