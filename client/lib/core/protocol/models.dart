import 'dart:typed_data';

class ConnectionConfig {
  const ConnectionConfig({
    this.host = '127.0.0.1',
    this.ctrlPort = 9000,
    this.dataPort = 9001,
    this.token = '',
  });

  final String host;
  final int ctrlPort;
  final int dataPort;
  final String token;

  ConnectionConfig copyWith({
    String? host,
    int? ctrlPort,
    int? dataPort,
    String? token,
  }) {
    return ConnectionConfig(
      host: host ?? this.host,
      ctrlPort: ctrlPort ?? this.ctrlPort,
      dataPort: dataPort ?? this.dataPort,
      token: token ?? this.token,
    );
  }
}

class HandshakeInfo {
  const HandshakeInfo({
    required this.protoVer,
    required this.agentVer,
    required this.hostname,
    required this.kernel,
    required this.arch,
    required this.workdir,
    required this.root,
    required this.sim,
  });

  final String protoVer;
  final String agentVer;
  final String hostname;
  final String kernel;
  final String arch;
  final String workdir;
  final String root;
  final bool sim;

  factory HandshakeInfo.fromJson(Map<String, dynamic> j) => HandshakeInfo(
        protoVer: (j['proto_ver'] ?? '1.0').toString(),
        agentVer: (j['agent_ver'] ?? '').toString(),
        hostname: (j['hostname'] ?? 'rk3588').toString(),
        kernel: (j['kernel'] ?? '').toString(),
        arch: (j['arch'] ?? 'aarch64').toString(),
        workdir: (j['workdir'] ?? '/userdata').toString(),
        root: (j['root'] ?? '/').toString(),
        sim: j['sim'] == true,
      );
}

class LocalFileItem {
  const LocalFileItem({
    required this.name,
    required this.fullPath,
    required this.isDir,
    required this.size,
    required this.mtime,
    this.elfArch,
  });

  final String name;
  final String fullPath;
  final bool isDir;
  final int size;
  final DateTime mtime;
  final String? elfArch;
}

class RemoteFileItem {
  const RemoteFileItem({
    required this.name,
    required this.isDir,
    required this.size,
    required this.mtime,
    required this.mode,
    this.elfArch,
  });

  final String name;
  final bool isDir;
  final int size;
  final DateTime mtime;
  final String mode;
  final String? elfArch;

  bool get isExecutable => mode.contains('x');
  bool get isKernelModule => !isDir && name.toLowerCase().endsWith('.ko');

  factory RemoteFileItem.fromJson(Map<String, dynamic> j) => RemoteFileItem(
        name: (j['name'] ?? '').toString(),
        isDir: j['dir'] == true,
        size: (j['size'] as num?)?.toInt() ?? 0,
        mtime: DateTime.fromMillisecondsSinceEpoch(
          ((j['mtime'] as num?)?.toInt() ?? 0) * 1000,
        ),
        mode: (j['mode'] ?? '').toString(),
        elfArch: (j['elf_arch'] as String?)?.isNotEmpty == true
            ? j['elf_arch'] as String
            : null,
      );
}

enum ElfCompat { none, ok, warn, mismatch }

class ElfCheckResult {
  const ElfCheckResult({
    required this.isElf,
    this.elfClass = '',
    this.endian = '',
    this.machineHex = '',
    this.machineName = '',
    this.compat = ElfCompat.none,
    this.message = '',
  });

  final bool isElf;
  final String elfClass;
  final String endian;
  final String machineHex;
  final String machineName;
  final ElfCompat compat;
  final String message;

  static const ElfCheckResult none = ElfCheckResult(isElf: false);

  factory ElfCheckResult.fromJson(Map<String, dynamic> j) {
    final c = switch ((j['compat'] ?? 'none').toString()) {
      'ok' => ElfCompat.ok,
      'warn' => ElfCompat.warn,
      'mismatch' => ElfCompat.mismatch,
      _ => ElfCompat.none,
    };
    return ElfCheckResult(
      isElf: j['is_elf'] == true,
      elfClass: (j['class'] ?? '').toString(),
      endian: (j['endian'] ?? '').toString(),
      machineHex: (j['machine_hex'] ?? '').toString(),
      machineName: (j['machine_name'] ?? '').toString(),
      compat: c,
      message: (j['message'] ?? '').toString(),
    );
  }
}

class NicInfo {
  const NicInfo({
    required this.name,
    required this.operState,
    required this.carrier,
    required this.speedMbps,
    required this.ips,
  });

  final String name;
  final String operState;
  final int carrier;
  final int speedMbps;
  final List<String> ips;

  bool get isUp => operState.toLowerCase() == 'up' || carrier == 1;

  factory NicInfo.fromJson(Map<String, dynamic> j) => NicInfo(
        name: (j['name'] ?? '').toString(),
        operState: (j['operstate'] ?? 'unknown').toString(),
        carrier: (j['carrier'] as num?)?.toInt() ?? -1,
        speedMbps: (j['speed_mbps'] as num?)?.toInt() ?? 0,
        ips: (j['ips'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList(growable: false) ??
            const [],
      );
}

class DiskInfo {
  const DiskInfo({
    required this.label,
    required this.mount,
    required this.path,
    required this.total,
    required this.used,
    required this.avail,
    required this.pct,
  });

  final String label;
  final String mount;
  final String path;
  final int total;
  final int used;
  final int avail;
  final double pct;

  factory DiskInfo.fromJson(Map<String, dynamic> j) => DiskInfo(
        label: (j['label'] ?? 'DISK').toString(),
        mount: (j['mount'] ?? '/').toString(),
        path: (j['path'] ?? '/').toString(),
        total: (j['total'] as num?)?.toInt() ?? 0,
        used: (j['used'] as num?)?.toInt() ?? 0,
        avail: (j['avail'] as num?)?.toInt() ?? 0,
        pct: (j['pct'] as num?)?.toDouble() ?? 0,
      );
}

class TelemetrySnapshot {
  const TelemetrySnapshot({
    required this.ips,
    required this.nics,
    required this.disks,
    required this.sim,
  });

  final List<String> ips;
  final List<NicInfo> nics;
  final List<DiskInfo> disks;
  final bool sim;

  factory TelemetrySnapshot.fromJson(Map<String, dynamic> j) =>
      TelemetrySnapshot(
        ips: (j['ips'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList(growable: false) ??
            const [],
        nics: (j['nics'] as List<dynamic>?)
                ?.map((e) => NicInfo.fromJson(e as Map<String, dynamic>))
                .toList(growable: false) ??
            const [],
        disks: (j['disks'] as List<dynamic>?)
                ?.map((e) => DiskInfo.fromJson(e as Map<String, dynamic>))
                .toList(growable: false) ??
            const [],
        sim: j['sim'] == true,
      );
}

class PortBinding {
  const PortBinding({
    required this.proto,
    required this.addr,
    required this.port,
  });

  final String proto;
  final String addr;
  final int port;

  factory PortBinding.fromJson(Map<String, dynamic> j) => PortBinding(
        proto: (j['proto'] ?? 'TCP').toString(),
        addr: (j['addr'] ?? '0.0.0.0').toString(),
        port: (j['port'] as num?)?.toInt() ?? 0,
      );
}

class ProcInfo {
  const ProcInfo({
    required this.pid,
    required this.name,
    required this.cmd,
    required this.ports,
    required this.isManaged,
    required this.protected,
    required this.criticalWarning,
    required this.workdirRelated,
    this.sim = false,
  });

  final int pid;
  final String name;
  final String cmd;
  final List<PortBinding> ports;
  final bool isManaged;
  final bool protected;
  final bool criticalWarning;
  final bool workdirRelated;
  final bool sim;

  factory ProcInfo.fromJson(Map<String, dynamic> j) => ProcInfo(
        pid: (j['pid'] as num?)?.toInt() ?? 0,
        name: (j['name'] ?? '').toString(),
        cmd: (j['cmd'] ?? '').toString(),
        ports: (j['ports'] as List<dynamic>?)
                ?.map((e) => PortBinding.fromJson(e as Map<String, dynamic>))
                .toList(growable: false) ??
            const [],
        isManaged: j['is_managed'] == true,
        protected: j['protected'] == true,
        criticalWarning: j['critical_warning'] == true,
        workdirRelated: j['workdir_related'] == true,
        sim: j['sim'] == true,
      );
}

class ModuleInfo {
  const ModuleInfo({
    required this.name,
    required this.size,
    required this.refCount,
    required this.usedBy,
    required this.state,
    this.sim = false,
  });

  final String name;
  final int size;
  final int refCount;
  final String usedBy;
  final String state;
  final bool sim;

  factory ModuleInfo.fromJson(Map<String, dynamic> j) => ModuleInfo(
        name: (j['name'] ?? '').toString(),
        size: (j['size'] as num?)?.toInt() ?? 0,
        refCount: (j['ref_count'] as num?)?.toInt() ?? 0,
        usedBy: (j['used_by'] ?? '-').toString(),
        state: (j['state'] ?? 'Live').toString(),
        sim: j['sim'] == true,
      );
}

class KmodOpResult {
  const KmodOpResult({
    required this.ok,
    required this.output,
    required this.dmesgTail,
    required this.newCount,
    this.errorMsg = '',
  });

  final bool ok;
  final String output;
  final List<String> dmesgTail;
  final int newCount;
  final String errorMsg;

  factory KmodOpResult.fromJson(
    Map<String, dynamic> j, {
    bool okOverride = true,
    String errorMsg = '',
  }) =>
      KmodOpResult(
        ok: j['ok'] == true && okOverride,
        output: (j['output'] ?? '').toString(),
        dmesgTail: (j['dmesg_tail'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList(growable: false) ??
            const [],
        newCount: (j['new_count'] as num?)?.toInt() ?? 0,
        errorMsg: errorMsg,
      );
}

class HashResult {
  const HashResult({
    required this.hash,
    required this.algo,
    required this.size,
    required this.elapsedMs,
    required this.rateMbS,
  });

  final String hash;
  final String algo;
  final int size;
  final int elapsedMs;
  final double rateMbS;

  factory HashResult.fromJson(Map<String, dynamic> j) => HashResult(
        hash: (j['hash'] ?? '').toString(),
        algo: (j['algo'] ?? 'sha256').toString(),
        size: (j['size'] as num?)?.toInt() ?? 0,
        elapsedMs: (j['elapsed_ms'] as num?)?.toInt() ?? 0,
        rateMbS: (j['rate_mb_s'] as num?)?.toDouble() ?? 0,
      );
}

class VerifyRecord {
  const VerifyRecord({
    required this.id,
    required this.timestamp,
    required this.localName,
    required this.localPath,
    required this.remoteName,
    required this.remotePath,
    required this.algo,
    required this.size,
    required this.localHash,
    required this.remoteHash,
    required this.localElapsedMs,
    required this.remoteElapsedMs,
    required this.localRateMbS,
    required this.remoteRateMbS,
    required this.sourceLabel,
    this.errorMsg,
  });

  final String id;
  final DateTime timestamp;
  final String localName;
  final String localPath;
  final String remoteName;
  final String remotePath;
  final String algo;
  final int size;
  final String localHash;
  final String remoteHash;
  final int localElapsedMs;
  final int remoteElapsedMs;
  final double localRateMbS;
  final double remoteRateMbS;
  final String sourceLabel; // '对比校验' | '传后校验'
  final String? errorMsg;

  bool get isMatch =>
      errorMsg == null &&
      localHash.isNotEmpty &&
      remoteHash.isNotEmpty &&
      localHash.toLowerCase() == remoteHash.toLowerCase();
}

enum TransferDirection { upload, download }

enum TransferStatus {
  queued,
  running,
  paused,
  verifying,
  completed,
  failed,
  canceled,
}

class TransferTaskModel {
  TransferTaskModel({
    required this.id,
    required this.direction,
    required this.fileName,
    required this.localPath,
    required this.remotePath,
    required this.totalSize,
    required this.mtime,
    required this.algo,
    this.overwrite = false,
    this.ensureExec = false,
    this.autoRun = false,
    this.runArgs = '',
    this.status = TransferStatus.queued,
    this.transferredBytes = 0,
    this.resumeOffset = 0,
    this.speedMbS = 0,
    this.lastRateMbS = 0,
    this.etaSeconds = 0,
    this.hash,
    this.remoteHash,
    this.errorCode,
    this.errorMsg,
    this.elfResult,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  final TransferDirection direction;
  final String fileName;
  final String localPath;
  final String remotePath;
  final int totalSize;
  final int mtime; // Unix seconds
  final String algo;
  final bool overwrite;
  final bool ensureExec;
  final bool autoRun;
  final String runArgs;
  final DateTime createdAt;

  TransferStatus status;
  int transferredBytes;
  int resumeOffset;
  double speedMbS;
  double lastRateMbS;
  double etaSeconds;
  String? hash;
  String? remoteHash;
  String? errorCode;
  String? errorMsg;
  ElfCheckResult? elfResult;

  double get progress =>
      totalSize <= 0 ? (status == TransferStatus.completed ? 1.0 : 0.0) : (transferredBytes / totalSize).clamp(0.0, 1.0);
}

enum OutputStreamKind { stdout, stderr, system }

class OutputLine {
  const OutputLine({
    required this.stream,
    required this.text,
    required this.timestamp,
  });

  final OutputStreamKind stream;
  final String text;
  final DateTime timestamp;
}

class AgentResponse {
  const AgentResponse({
    required this.id,
    required this.ok,
    required this.code,
    required this.msg,
    this.payload,
  });

  final int id;
  final bool ok;
  final String code;
  final String msg;
  final Map<String, dynamic>? payload;

  factory AgentResponse.fromJson(Map<String, dynamic> j) => AgentResponse(
        id: (j['id'] as num?)?.toInt() ?? 0,
        ok: j['ok'] == true,
        code: (j['code'] ?? 'OK').toString(),
        msg: (j['msg'] ?? '').toString(),
        payload: j['payload'] is Map<String, dynamic>
            ? j['payload'] as Map<String, dynamic>
            : null,
      );
}

class AgentException implements Exception {
  const AgentException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '[$code] $message';
}

class RawDataResult {
  const RawDataResult({required this.bytes, required this.type, required this.seq});
  final Uint8List bytes;
  final int type;
  final int seq;
}
