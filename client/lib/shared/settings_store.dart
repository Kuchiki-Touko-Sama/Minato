import 'package:shared_preferences/shared_preferences.dart';

import '../core/protocol/models.dart';

class SettingsStore {
  SettingsStore(this._prefs);

  final SharedPreferences _prefs;

  static Future<SettingsStore> create() async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsStore(prefs);
  }

  ConnectionConfig loadConnection() => ConnectionConfig(
        host: _prefs.getString('conn.host') ?? '127.0.0.1',
        ctrlPort: _prefs.getInt('conn.ctrlPort') ?? 9000,
        dataPort: _prefs.getInt('conn.dataPort') ?? 9001,
        token: _prefs.getString('conn.token') ?? '',
      );

  Future<void> saveConnection(ConnectionConfig cfg) async {
    await _prefs.setString('conn.host', cfg.host);
    await _prefs.setInt('conn.ctrlPort', cfg.ctrlPort);
    await _prefs.setInt('conn.dataPort', cfg.dataPort);
    await _prefs.setString('conn.token', cfg.token);
  }

  bool get isDarkMode => _prefs.getBool('ui.monochromeDarkMode') ?? false;
  Future<void> setDarkMode(bool v) => _prefs.setBool('ui.monochromeDarkMode', v);

  bool get reduceMotion => _prefs.getBool('ui.reduceMotion') ?? false;
  Future<void> setReduceMotion(bool v) => _prefs.setBool('ui.reduceMotion', v);

  bool get autoReconnect => _prefs.getBool('conn.autoReconnect') ?? false;
  Future<void> setAutoReconnect(bool v) =>
      _prefs.setBool('conn.autoReconnect', v);

  String get hashAlgo => _prefs.getString('tx.hashAlgo') ?? 'sha256';
  Future<void> setHashAlgo(String v) => _prefs.setString('tx.hashAlgo', v);

  static const List<String> defaultRemoteBookmarks = [
    '/',
    '/root',
  ];

  List<String> loadRemoteBookmarks() {
    final saved = _prefs.getStringList('remote.bookmarks.v2');
    if (saved == null || saved.isEmpty) return List.of(defaultRemoteBookmarks);
    final out = <String>['/'];
    for (final b in saved) {
      if (b.isNotEmpty && !out.contains(b)) out.add(b);
    }
    return out;
  }

  Future<void> saveRemoteBookmarks(List<String> bookmarks) =>
      _prefs.setStringList('remote.bookmarks.v2', bookmarks);
}
