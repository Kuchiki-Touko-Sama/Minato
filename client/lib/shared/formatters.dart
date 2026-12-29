import 'package:path/path.dart' as p;

String formatBytes(int bytes) {
  if (bytes < 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  double val = bytes / 1024;
  int idx = 0;
  while (val >= 1024 && idx < units.length - 1) {
    val /= 1024;
    idx++;
  }
  return '${val >= 100 ? val.toStringAsFixed(0) : val.toStringAsFixed(1)} ${units[idx]}';
}

String formatSpeed(double mbPerSec) {
  if (mbPerSec <= 0 || mbPerSec.isNaN || mbPerSec.isInfinite) {
    return '0.0 MB/s';
  }
  if (mbPerSec < 1.0) {
    return '${(mbPerSec * 1024).toStringAsFixed(0)} KB/s';
  }
  return '${mbPerSec.toStringAsFixed(mbPerSec >= 100 ? 0 : 1)} MB/s';
}

String formatEta(double seconds) {
  if (seconds <= 0 || seconds.isNaN || seconds.isInfinite) return '--';
  final s = seconds.round();
  if (s < 60) return '${s}s';
  final m = s ~/ 60;
  final remS = s % 60;
  if (m < 60) return '${m}m${remS.toString().padLeft(2, '0')}s';
  final h = m ~/ 60;
  return '${h}h${(m % 60).toString().padLeft(2, '0')}m';
}

String formatDateTime(DateTime dt) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
}

String formatClock(DateTime dt) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
}

/// Strict POSIX path helpers for RK3588 remote paths (never emit '\').
String posixClean(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return '/';
  final prefixed = t.startsWith('/') ? t : '/$t';
  final cleaned = p.posix.normalize(prefixed);
  if (cleaned == '.' || cleaned.isEmpty) return '/';
  return cleaned;
}

String posixJoin(String base, String child) {
  if (child.startsWith('/')) return posixClean(child);
  return posixClean(p.posix.join(posixClean(base), child));
}

String posixDirname(String raw) {
  final c = posixClean(raw);
  if (c == '/') return '/';
  final d = p.posix.dirname(c);
  return d.isEmpty || d == '.' ? '/' : d;
}

String posixBasename(String raw) => p.posix.basename(posixClean(raw));

/// Simple whitespace-aware argument splitter supporting single/double quotes
/// without invoking any shell on the board.
List<String> splitCommandArgs(String raw) {
  final out = <String>[];
  final buf = StringBuffer();
  String? quote;
  for (int i = 0; i < raw.length; i++) {
    final ch = raw[i];
    if (quote != null) {
      if (ch == quote) {
        quote = null;
      } else {
        buf.write(ch);
      }
    } else if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == ' ' || ch == '\t') {
      if (buf.isNotEmpty) {
        out.add(buf.toString());
        buf.clear();
      }
    } else {
      buf.write(ch);
    }
  }
  if (buf.isNotEmpty) out.add(buf.toString());
  return out;
}

String shortHash(String h) {
  if (h.length <= 16) return h;
  return '${h.substring(0, 8)}...${h.substring(h.length - 8)}';
}
