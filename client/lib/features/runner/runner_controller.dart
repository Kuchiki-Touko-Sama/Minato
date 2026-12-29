import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/network/control_client.dart';
import '../../core/protocol/models.dart';
import '../../shared/formatters.dart';

class RunnerController extends ChangeNotifier {
  RunnerController(this.client) {
    _outSub = client.onRunOutput.listen(_handleOutputEvent);
    _exitSub = client.onRunExit.listen(_handleExitEvent);
  }

  final ControlClient client;
  static const int maxLines = 5000;

  late final StreamSubscription<Map<String, dynamic>> _outSub;
  late final StreamSubscription<Map<String, dynamic>> _exitSub;

  final Queue<OutputLine> _lines = Queue();
  String _targetPath = '';
  String _argsText = '';
  bool _running = false;
  bool _keepAlive = false;
  bool _autoScroll = true;
  String _filter = '';
  String? _runId;
  int? _pid;
  int? _exitCode;
  String? _exitSignal;
  int? _lastElapsedMs;

  List<OutputLine> get lines => List.unmodifiable(_lines);
  List<OutputLine> get filteredLines {
    final q = _filter.trim().toLowerCase();
    if (q.isEmpty) return List.unmodifiable(_lines);
    return _lines.where((l) => l.text.toLowerCase().contains(q)).toList(growable: false);
  }

  String get targetPath => _targetPath;
  String get argsText => _argsText;
  bool get running => _running;
  bool get keepAlive => _keepAlive;
  bool get autoScroll => _autoScroll;
  String get filter => _filter;
  String? get runId => _runId;
  int? get pid => _pid;
  int? get exitCode => _exitCode;
  String? get exitSignal => _exitSignal;
  int? get lastElapsedMs => _lastElapsedMs;

  void setTargetPath(String path) {
    _targetPath = path;
    notifyListeners();
  }

  void setArgsText(String args) {
    _argsText = args;
  }

  void setKeepAlive(bool v) {
    _keepAlive = v;
    notifyListeners();
  }

  void setAutoScroll(bool v) {
    _autoScroll = v;
    notifyListeners();
  }

  void setFilter(String q) {
    _filter = q;
    notifyListeners();
  }

  void clearOutput() {
    _lines.clear();
    notifyListeners();
  }

  void _appendLine(OutputStreamKind kind, String text) {
    _lines.add(OutputLine(stream: kind, text: text, timestamp: DateTime.now()));
    while (_lines.length > maxLines) {
      _lines.removeFirst();
    }
  }

  void _handleOutputEvent(Map<String, dynamic> payload) {
    final streamStr = (payload['stream'] ?? 'stdout').toString();
    final kind = streamStr == 'stderr' ? OutputStreamKind.stderr : OutputStreamKind.stdout;
    final rawLines = payload['lines'] as List<dynamic>? ?? const [];
    for (final line in rawLines) {
      _appendLine(kind, line.toString());
    }
    notifyListeners();
  }

  void _handleExitEvent(Map<String, dynamic> payload) {
    _running = false;
    _exitCode = (payload['exit_code'] as num?)?.toInt();
    _exitSignal = payload['signal']?.toString();
    _lastElapsedMs = (payload['elapsed_ms'] as num?)?.toInt();
    final sigNote = (_exitSignal != null && _exitSignal!.isNotEmpty) ? ', signal=$_exitSignal' : '';
    _appendLine(
      OutputStreamKind.system,
      '[已退出] pid=${payload['pid']} exit_code=$_exitCode$sigNote elapsed=${_lastElapsedMs}ms',
    );
    _runId = null;
    _pid = null;
    notifyListeners();
  }

  Future<void> start({
    required String remotePath,
    String args = '',
    bool ensureExec = true,
  }) async {
    _targetPath = remotePath;
    _argsText = args;
    _exitCode = null;
    _exitSignal = null;
    _lastElapsedMs = null;

    final argList = splitCommandArgs(args);
    _appendLine(
      OutputStreamKind.system,
      '[启动] $remotePath ${argList.isEmpty ? "" : argList.join(" ")}'.trim(),
    );
    notifyListeners();

    final started = await client.runStart(
      path: remotePath,
      args: argList,
      ensureExec: ensureExec,
      keepAlive: _keepAlive,
    );
    _running = true;
    _runId = started.runId;
    _pid = started.pid;
    _appendLine(OutputStreamKind.system, '[运行中] run_id=${started.runId} pid=${started.pid}');
    notifyListeners();
  }

  Future<bool> stop({required bool force}) async {
    final id = _runId ?? '';
    _appendLine(
      OutputStreamKind.system,
      force ? '[强杀] 发送 SIGKILL 至进程组...' : '[停止] 发送 SIGTERM 至进程组（最多等待 3 秒）...',
    );
    notifyListeners();
    final stopped = await client.runStop(runId: id, force: force);
    if (!stopped && !force) {
      _appendLine(
        OutputStreamKind.system,
        '[提示] 进程在 3 秒内未响应 SIGTERM，可能被忽略或阻塞，请点击「强杀 KILL」',
      );
      notifyListeners();
    }
    return stopped;
  }

  void onDisconnected() {
    if (_running) {
      _running = false;
      _runId = null;
      _pid = null;
      _appendLine(OutputStreamKind.system, '[断开] 与开发板断开连接');
      notifyListeners();
    }
  }

  Future<void> exportLogs(String filePath) async {
    final sb = StringBuffer();
    for (final line in _lines) {
      final tag = switch (line.stream) {
        OutputStreamKind.stdout => 'OUT',
        OutputStreamKind.stderr => 'ERR',
        OutputStreamKind.system => 'SYS',
      };
      sb.writeln('[${formatClock(line.timestamp)}] [$tag] ${line.text}');
    }
    await File(filePath).writeAsString(sb.toString());
  }

  @override
  void dispose() {
    _outSub.cancel();
    _exitSub.cancel();
    super.dispose();
  }
}
