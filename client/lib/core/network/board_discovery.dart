import 'dart:async';
import 'dart:convert';
import 'dart:io';

class DiscoveredBoard {
  const DiscoveredBoard({
    required this.host,
    required this.ctrlPort,
    required this.dataPort,
    required this.hostname,
    required this.arch,
    required this.sim,
    required this.authRequired,
    required this.rttMs,
    required this.via, // 'udp' | 'tcp'
  });

  final String host;
  final int ctrlPort;
  final int dataPort;
  final String hostname;
  final String arch;
  final bool sim;
  final bool authRequired;
  final int rttMs;
  final String via;

  String get key => '$host:$ctrlPort';
}

/// Discovers rk-xferd boards on the local LAN via:
/// 1) Fast UDP broadcast probe (:9002, RK_DISCOVER_V1) including directed subnet broadcasts + 127.0.0.1.
/// 2) Bounded parallel TCP :9000 subnet scan fallback with protocol handshake probe.
class BoardDiscovery {
  BoardDiscovery._();

  static const int defaultDiscoverPort = 9002;
  static const String _probeMagic = 'RK_DISCOVER_V1';

  static Future<List<DiscoveredBoard>> scan({
    int ctrlPort = 9000,
    int dataPort = 9001,
    int discoverPort = defaultDiscoverPort,
    bool Function()? isCancelled,
    void Function(DiscoveredBoard board)? onFound,
    void Function(double progress, String stage)? onProgress,
  }) async {
    final found = <String, DiscoveredBoard>{};

    void record(DiscoveredBoard b) {
      final existing = found[b.key];
      if (existing == null || (existing.via == 'tcp' && b.via == 'udp')) {
        found[b.key] = b;
        onFound?.call(b);
      }
    }

    onProgress?.call(0.08, '正在发送 UDP 局域网广播探测...');
    final subnets = await _collectLocalSubnets();

    // Stage 1: UDP broadcast + directed subnet broadcasts + loopback
    await _probeUdp(
      discoverPort: discoverPort,
      subnets: subnets,
      isCancelled: isCancelled,
      onFound: record,
    );

    if (isCancelled?.call() == true) {
      return _sorted(found.values);
    }

    // Stage 2: Fast parallel TCP subnet probe fallback (for older agents or filtered broadcasts)
    final candidates = <String>[];
    final seenIp = <String>{};
    void addIp(String ip) {
      if (seenIp.add(ip)) candidates.add(ip);
    }

    addIp('127.0.0.1');
    // Limit scan to at most 3 private /24 subnets so scanning stays fast (~1.5s).
    for (final prefix in subnets.take(3)) {
      for (int host = 1; host <= 254; host++) {
        addIp('$prefix.$host');
      }
    }

    final toProbe = candidates
        .where((ip) => !found.containsKey('$ip:$ctrlPort'))
        .toList(growable: false);

    if (toProbe.isNotEmpty) {
      onProgress?.call(0.25, '正在快速扫描局域网 :$ctrlPort (${toProbe.length} 个地址)...');
      int completed = 0;
      const concurrency = 48;
      int nextIdx = 0;

      Future<void> worker() async {
        while (true) {
          if (isCancelled?.call() == true) return;
          final idx = nextIdx++;
          if (idx >= toProbe.length) return;
          final ip = toProbe[idx];
          final board = await _probeTcp(ip, ctrlPort, dataPort);
          if (board != null) record(board);
          completed++;
          if (completed % 16 == 0 || completed == toProbe.length) {
            final pct = 0.25 + 0.75 * (completed / toProbe.length);
            onProgress?.call(pct, '已扫描 $completed / ${toProbe.length}');
          }
        }
      }

      await Future.wait(List.generate(concurrency, (_) => worker()));
    }

    onProgress?.call(1.0, found.isEmpty ? '未发现开发板' : '已发现 ${found.length} 台设备');
    return _sorted(found.values);
  }

  static List<DiscoveredBoard> _sorted(Iterable<DiscoveredBoard> items) {
    final list = items.toList();
    list.sort((a, b) {
      // Non-loopback real LAN boards first, then by RTT.
      final aLocal = a.host == '127.0.0.1';
      final bLocal = b.host == '127.0.0.1';
      if (aLocal != bLocal) return aLocal ? 1 : -1;
      if (a.sim != b.sim) return a.sim ? 1 : -1;
      return a.rttMs.compareTo(b.rttMs);
    });
    return list;
  }

  static Future<List<String>> _collectLocalSubnets() async {
    final prefixes = <String>{};
    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in ifaces) {
        final nameLow = iface.name.toLowerCase();
        // Skip common VPN/tunnel virtual adapters that often map fake ranges.
        if (nameLow.contains('mihomo') ||
            nameLow.contains('clash') ||
            nameLow.contains('wintun') ||
            nameLow.contains('tun')) {
          continue;
        }
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (!_isPrivateIpv4(ip)) continue;
          final parts = ip.split('.');
          if (parts.length == 4) {
            prefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
          }
        }
      }
    } catch (_) {}
    return prefixes.toList(growable: false);
  }

  static bool _isPrivateIpv4(String ip) {
    final p = ip.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.any((e) => e == null)) return false;
    final a = p[0]!;
    final b = p[1]!;
    if (a == 192 && b == 168) return true;
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    return false;
  }

  /// Excludes RFC 2544 benchmarking/TUN fake-IP range (198.18.0.0/15, e.g. Clash/Mihomo).
  static bool _isVirtualFakeIp(String ip) {
    final p = ip.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.any((e) => e == null)) return false;
    return p[0] == 198 && (p[1] == 18 || p[1] == 19);
  }

  static Future<bool> _isTcpReachable(String host, int port) async {
    Socket? sock;
    try {
      sock = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 220),
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      try {
        sock?.destroy();
      } catch (_) {}
    }
  }

  static Future<void> _probeUdp({
    required int discoverPort,
    required List<String> subnets,
    required bool Function()? isCancelled,
    required void Function(DiscoveredBoard) onFound,
  }) async {
    RawDatagramSocket? sock;
    final candidates = <String, DiscoveredBoard>{};
    try {
      sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      sock.broadcastEnabled = true;
      final sentAt = DateTime.now().millisecondsSinceEpoch;
      final payload = utf8.encode(_probeMagic);

      sock.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = sock?.receive();
        if (dg == null) return;
        try {
          final map = jsonDecode(utf8.decode(dg.data));
          if (map is! Map<String, dynamic>) return;
          if (map['service'] != 'rk-xferd') return;
          final advertisedHost = (map['ctrl_host'] ?? '').toString().trim();
          final host = advertisedHost.isNotEmpty ? advertisedHost : dg.address.address;
          if (_isVirtualFakeIp(host)) return;
          final ctrlPort = (map['ctrl_port'] as num?)?.toInt() ?? 9000;
          final rtt = (DateTime.now().millisecondsSinceEpoch - sentAt).clamp(0, 9999);
          final b = DiscoveredBoard(
            host: host,
            ctrlPort: ctrlPort,
            dataPort: (map['data_port'] as num?)?.toInt() ?? 9001,
            hostname: (map['hostname'] ?? 'rk3588').toString(),
            arch: (map['arch'] ?? 'aarch64').toString(),
            sim: map['sim'] == true,
            authRequired: map['auth_required'] == true,
            rttMs: rtt,
            via: 'udp',
          );
          candidates.putIfAbsent(b.key, () => b);
        } catch (_) {}
      });

      final targets = <String>[
        '127.0.0.1',
        '255.255.255.255',
        for (final prefix in subnets) '$prefix.255',
      ];
      for (final ip in targets) {
        try {
          sock.send(payload, InternetAddress(ip), discoverPort);
        } catch (_) {}
      }

      for (int i = 0; i < 8; i++) {
        if (isCancelled?.call() == true) break;
        await Future<void>.delayed(const Duration(milliseconds: 55));
      }
    } catch (_) {
      // UDP bind/broadcast may be restricted; TCP fallback handles discovery cleanly.
    } finally {
      sock?.close();
    }

    // Confirm TCP reachability so phantom or loopback-only NIC replies never appear.
    await Future.wait(candidates.values.map((b) async {
      if (isCancelled?.call() == true) return;
      if (await _isTcpReachable(b.host, b.ctrlPort)) {
        onFound(b);
      }
    }));
  }

  static Future<DiscoveredBoard?> _probeTcp(
    String ip,
    int ctrlPort,
    int dataPort,
  ) async {
    Socket? sock;
    final sw = Stopwatch()..start();
    try {
      sock = await Socket.connect(
        ip,
        ctrlPort,
        timeout: const Duration(milliseconds: 240),
      );
      sock.setOption(SocketOption.tcpNoDelay, true);
      final req = jsonEncode({
        'id': 1,
        'type': 'req',
        'cmd': 'handshake',
        'payload': {'client_ver': 'discover', 'token': ''},
      });
      sock.write('$req\n');

      final line = await utf8.decoder
          .bind(sock)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(milliseconds: 350));
      sw.stop();

      final decoded = jsonDecode(line);
      if (decoded is! Map<String, dynamic> || decoded['type'] != 'res') {
        return null;
      }

      final code = (decoded['code'] ?? '').toString();
      if (decoded['ok'] == true && decoded['payload'] is Map<String, dynamic>) {
        final p = decoded['payload'] as Map<String, dynamic>;
        if (!p.containsKey('proto_ver')) return null;
        return DiscoveredBoard(
          host: ip,
          ctrlPort: ctrlPort,
          dataPort: dataPort,
          hostname: (p['hostname'] ?? 'rk3588').toString(),
          arch: (p['arch'] ?? 'aarch64').toString(),
          sim: p['sim'] == true,
          authRequired: false,
          rttMs: sw.elapsedMilliseconds,
          via: 'tcp',
        );
      }
      if (code == 'ERR_AUTH' && decoded['msg'].toString().contains('Token')) {
        return DiscoveredBoard(
          host: ip,
          ctrlPort: ctrlPort,
          dataPort: dataPort,
          hostname: 'rk-xferd',
          arch: 'aarch64',
          sim: false,
          authRequired: true,
          rttMs: sw.elapsedMilliseconds,
          via: 'tcp',
        );
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      try {
        sock?.destroy();
      } catch (_) {}
    }
  }
}
