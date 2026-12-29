import 'package:flutter/foundation.dart';

import '../../core/network/control_client.dart';
import '../../core/protocol/models.dart';

enum ProcFilterMode { all, onlyPorts, workdir }

class ProcmonController extends ChangeNotifier {
  ProcmonController(this.client);

  final ControlClient client;

  List<ProcInfo> _procs = const [];
  bool _loading = false;
  String? _error;
  ProcFilterMode _filterMode = ProcFilterMode.all;
  String _search = '';

  bool get loading => _loading;
  String? get error => _error;
  ProcFilterMode get filterMode => _filterMode;
  String get search => _search;

  List<ProcInfo> get filtered {
    final q = _search.trim().toLowerCase();
    return _procs.where((p) {
      if (_filterMode == ProcFilterMode.onlyPorts && p.ports.isEmpty) return false;
      if (_filterMode == ProcFilterMode.workdir && !p.workdirRelated && !p.isManaged) {
        return false;
      }
      if (q.isEmpty) return true;
      if (p.pid.toString().contains(q)) return true;
      if (p.name.toLowerCase().contains(q)) return true;
      if (p.cmd.toLowerCase().contains(q)) return true;
      if (p.ports.any((pb) => pb.port.toString().contains(q) || pb.proto.toLowerCase().contains(q))) {
        return true;
      }
      return false;
    }).toList(growable: false);
  }

  void setFilterMode(ProcFilterMode mode) {
    _filterMode = mode;
    notifyListeners();
    if (client.isConnected) refresh();
  }

  void setSearch(String s) {
    _search = s;
    notifyListeners();
  }

  Future<void> refresh() async {
    if (!client.isConnected) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _procs = await client.procList(onlyPorts: _filterMode == ProcFilterMode.onlyPorts);
    } catch (e) {
      _error = e is AgentException ? e.message : '读取进程列表失败: $e';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> kill(int pid, {required bool force}) async {
    await client.procKill(pid, force: force);
    await refresh();
  }

  void clear() {
    _procs = const [];
    _error = null;
    notifyListeners();
  }
}
