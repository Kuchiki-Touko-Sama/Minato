import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/elf/elf_inspector.dart';
import '../../core/network/control_client.dart';
import '../../core/protocol/models.dart';
import '../../shared/formatters.dart';

class BrowserController extends ChangeNotifier {
  BrowserController(
    this.client, {
    List<String>? initialBookmarks,
    this.onBookmarksChanged,
  }) {
    _localPath = _detectInitialLocalDir();
    _drives = _detectDrives();
    _remoteBookmarks = _normalizeBookmarks(
      initialBookmarks ?? const ['/', '/root'],
    );
  }

  final ControlClient client;
  final ValueChanged<List<String>>? onBookmarksChanged;

  late String _localPath;
  List<String> _drives = const [];
  List<LocalFileItem> _localItems = const [];
  LocalFileItem? _selectedLocal;
  bool _localLoading = false;
  String? _localError;

  String _remotePath = '/userdata';
  String _remoteWorkdir = '/userdata';
  late List<String> _remoteBookmarks;
  List<RemoteFileItem> _remoteItems = const [];
  RemoteFileItem? _selectedRemote;
  bool _remoteLoading = false;
  String? _remoteError;

  String get localPath => _localPath;
  List<String> get drives => _drives;
  List<LocalFileItem> get localItems => _localItems;
  LocalFileItem? get selectedLocal => _selectedLocal;
  bool get localLoading => _localLoading;
  String? get localError => _localError;

  String get remotePath => _remotePath;
  String get remoteWorkdir => _remoteWorkdir;
  List<RemoteFileItem> get remoteItems => _remoteItems;
  RemoteFileItem? get selectedRemote => _selectedRemote;
  bool get remoteLoading => _remoteLoading;
  String? get remoteError => _remoteError;

  List<String> get remoteBookmarks => List.unmodifiable(_remoteBookmarks);

  static List<String> _normalizeBookmarks(List<String> raw) {
    final out = <String>['/'];
    for (final bm in raw) {
      final c = posixClean(bm);
      if (c != '/' && !out.contains(c)) {
        out.add(c);
      }
    }
    return out;
  }

  void addRemoteBookmark(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty || trimmed.contains(r'\')) return;
    final clean = posixClean(trimmed);
    if (_remoteBookmarks.contains(clean)) return;
    _remoteBookmarks.add(clean);
    onBookmarksChanged?.call(List.unmodifiable(_remoteBookmarks));
    notifyListeners();
  }

  void removeRemoteBookmark(String rawPath) {
    final clean = posixClean(rawPath);
    if (clean == '/') return; // Always keep root "/" pinned first.
    if (_remoteBookmarks.remove(clean)) {
      onBookmarksChanged?.call(List.unmodifiable(_remoteBookmarks));
      notifyListeners();
    }
  }

  static String _detectInitialLocalDir() {
    final cwd = Directory.current.path;
    if (Directory(cwd).existsSync()) return cwd;
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home != null && Directory(home).existsSync()) return home;
    return Platform.isWindows ? r'C:\' : '/';
  }

  static List<String> _detectDrives() {
    if (!Platform.isWindows) return const ['/'];
    final found = <String>[];
    for (int c = 67; c <= 90; c++) {
      final letter = String.fromCharCode(c);
      final root = '$letter:\\';
      if (Directory(root).existsSync()) {
        found.add(root);
      }
    }
    return found.isEmpty ? const [r'C:\'] : found;
  }

  Future<void> refreshLocal() => loadLocal(_localPath);

  Future<void> loadLocal(String path) async {
    _localLoading = true;
    _localError = null;
    notifyListeners();
    try {
      final dir = Directory(path);
      if (!await dir.exists()) {
        _localError = '目录不存在: $path';
        _localItems = const [];
        return;
      }
      final entities = await dir.list(followLinks: false).toList();
      final items = <LocalFileItem>[];
      int sniffBudget = 128;
      for (final ent in entities) {
        try {
          final stat = await ent.stat();
          final name = p.basename(ent.path);
          final isDir = stat.type == FileSystemEntityType.directory;
          String? arch;
          if (!isDir && sniffBudget > 0 && stat.size >= 20 && _shouldSniff(name)) {
            sniffBudget--;
            final res = await ElfInspector.inspectFile(ent.path);
            if (res.isElf) arch = res.machineName;
          }
          items.add(LocalFileItem(
            name: name,
            fullPath: ent.path,
            isDir: isDir,
            size: isDir ? 0 : stat.size,
            mtime: stat.modified,
            elfArch: arch,
          ));
        } catch (_) {
          // Skip unreadable OS-protected entries gracefully.
        }
      }
      items.sort((a, b) {
        if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      _localPath = dir.path;
      _localItems = items;
      if (_selectedLocal != null) {
        _selectedLocal = items.where((e) => e.fullPath == _selectedLocal!.fullPath).firstOrNull;
      }
    } catch (e) {
      _localError = '读取本地目录失败: $e';
      _localItems = const [];
    } finally {
      _localLoading = false;
      notifyListeners();
    }
  }

  static bool _shouldSniff(String name) {
    final ext = p.extension(name).toLowerCase();
    const skip = {
      '.txt', '.md', '.log', '.json', '.yaml', '.yml', '.xml', '.csv',
      '.c', '.h', '.cpp', '.go', '.py', '.dart', '.js', '.png', '.jpg',
      '.jpeg', '.gif', '.svg', '.pdf', '.zip', '.tar', '.gz', '.xz',
      '.rkpart', '.rkmeta', '.ico', '.ttf', '.mp4', '.wav',
    };
    return !skip.contains(ext);
  }

  Future<void> localGoUp() {
    final parent = p.dirname(_localPath);
    if (parent == _localPath) return Future.value();
    return loadLocal(parent);
  }

  void selectLocal(LocalFileItem? item) {
    _selectedLocal = item;
    notifyListeners();
  }

  Future<void> createLocalDir(String name) async {
    final target = p.join(_localPath, name);
    await Directory(target).create(recursive: true);
    await refreshLocal();
  }

  Future<void> renameLocal(LocalFileItem item, String newName) async {
    final dest = p.join(p.dirname(item.fullPath), newName);
    if (item.isDir) {
      await Directory(item.fullPath).rename(dest);
    } else {
      await File(item.fullPath).rename(dest);
    }
    await refreshLocal();
  }

  Future<void> deleteLocal(LocalFileItem item) async {
    if (item.isDir) {
      await Directory(item.fullPath).delete(recursive: true);
    } else {
      await File(item.fullPath).delete();
    }
    if (_selectedLocal?.fullPath == item.fullPath) _selectedLocal = null;
    await refreshLocal();
  }

  void onConnected(HandshakeInfo info) {
    _remoteWorkdir = posixClean(info.workdir);
    _remotePath = _remoteWorkdir;
    _selectedRemote = null;
    loadRemote(_remoteWorkdir);
  }

  void onDisconnected() {
    _remoteItems = const [];
    _selectedRemote = null;
    _remoteError = null;
    notifyListeners();
  }

  Future<void> refreshRemote() => loadRemote(_remotePath);

  Future<void> loadRemote(String path) async {
    if (!client.isConnected) {
      _remoteError = '尚未连接开发板';
      notifyListeners();
      return;
    }
    _remoteLoading = true;
    _remoteError = null;
    notifyListeners();
    try {
      final (actualPath, items) = await client.listDir(path);
      _remotePath = actualPath;
      _remoteItems = items;
      if (_selectedRemote != null) {
        _selectedRemote = items.where((e) => e.name == _selectedRemote!.name).firstOrNull;
      }
    } catch (e) {
      _remoteError = e is AgentException ? e.message : '读取远端目录失败: $e';
    } finally {
      _remoteLoading = false;
      notifyListeners();
    }
  }

  Future<void> remoteGoUp() => loadRemote(posixDirname(_remotePath));

  void selectRemote(RemoteFileItem? item) {
    _selectedRemote = item;
    notifyListeners();
  }

  Future<void> createRemoteDir(String name) async {
    await client.mkdir(posixJoin(_remotePath, name));
    await refreshRemote();
  }

  Future<void> renameRemote(RemoteFileItem item, String newName) async {
    await client.rename(
      posixJoin(_remotePath, item.name),
      posixJoin(_remotePath, newName),
    );
    await refreshRemote();
  }

  Future<void> deleteRemote(RemoteFileItem item) async {
    await client.deletePath(posixJoin(_remotePath, item.name), recursive: true);
    if (_selectedRemote?.name == item.name) _selectedRemote = null;
    await refreshRemote();
  }
}
