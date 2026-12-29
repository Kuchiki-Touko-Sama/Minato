import 'package:flutter/foundation.dart';

import '../../core/network/control_client.dart';
import '../../core/protocol/models.dart';
import '../../shared/formatters.dart';

class KmodController extends ChangeNotifier {
  KmodController(this.client);

  final ControlClient client;

  List<ModuleInfo> _modules = const [];
  List<String> _dmesgLines = const [];
  int _highlightedTailCount = 0;
  int _dmesgRequestLines = 30;
  String _search = '';
  String _pendingKoPath = '';
  String _params = '';
  bool _loading = false;
  String? _error;

  List<ModuleInfo> get filteredModules {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return _modules;
    return _modules
        .where((m) => m.name.toLowerCase().contains(q) || m.usedBy.toLowerCase().contains(q))
        .toList(growable: false);
  }

  List<String> get dmesgLines => _dmesgLines;
  int get highlightedTailCount => _highlightedTailCount;
  int get dmesgRequestLines => _dmesgRequestLines;
  String get pendingKoPath => _pendingKoPath;
  String get params => _params;
  bool get loading => _loading;
  String? get error => _error;

  void setSearch(String q) {
    _search = q;
    notifyListeners();
  }

  void setPendingKoPath(String path) {
    _pendingKoPath = path;
    notifyListeners();
  }

  void setParams(String params) {
    _params = params;
  }

  void setDmesgRequestLines(int lines) {
    _dmesgRequestLines = lines;
    notifyListeners();
  }

  Future<void> refresh() async {
    if (!client.isConnected) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _modules = await client.kmodList();
    } catch (e) {
      _error = e is AgentException ? e.message : '读取模块列表失败: $e';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> fetchDmesg() async {
    if (!client.isConnected) return;
    try {
      _dmesgLines = await client.dmesgTail(lines: _dmesgRequestLines);
      _highlightedTailCount = 0;
      notifyListeners();
    } catch (e) {
      _error = e is AgentException ? e.message : '读取 dmesg 失败: $e';
      notifyListeners();
    }
  }

  Future<KmodOpResult> loadModule(String path, String rawParams) async {
    final params = splitCommandArgs(rawParams);
    final res = await client.kmodLoad(
      path: path,
      params: params,
      dmesgLines: _dmesgRequestLines,
    );
    _dmesgLines = res.dmesgTail;
    _highlightedTailCount = res.newCount;
    await refresh();
    return res;
  }

  Future<KmodOpResult> unloadModule(String name) async {
    final res = await client.kmodUnload(
      name: name,
      dmesgLines: _dmesgRequestLines,
    );
    _dmesgLines = res.dmesgTail;
    _highlightedTailCount = res.newCount;
    await refresh();
    return res;
  }

  void clear() {
    _modules = const [];
    _dmesgLines = const [];
    _highlightedTailCount = 0;
    _error = null;
    notifyListeners();
  }
}
