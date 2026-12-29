import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Binary frame codec for TCP data channel (default :9001).
/// 16-byte big-endian header + payload bytes.
/// Offset 0..3: Magic "RKXF" (0x52 0x4B 0x58 0x46)
/// Offset 4:    Type  (0x01 BIND, 0x02 DATA, 0x03 END, 0x04 ACK, 0x05 CANCEL)
/// Offset 5:    Flags (0x00)
/// Offset 6..7: Reserved (0x0000)
/// Offset 8..11:  Length (uint32 BE)
/// Offset 12..15: Seq    (uint32 BE)
class DataFrame {
  const DataFrame({
    required this.type,
    required this.seq,
    required this.payload,
    this.flags = 0,
  });

  static const int headerSize = 16;
  static const int maxPayloadSize = 4 * 1024 * 1024;
  static const List<int> magic = [0x52, 0x4B, 0x58, 0x46];

  static const int typeBind = 0x01;
  static const int typeData = 0x02;
  static const int typeEnd = 0x03;
  static const int typeAck = 0x04;
  static const int typeCancel = 0x05;

  final int type;
  final int flags;
  final int seq;
  final Uint8List payload;

  Uint8List encode() {
    final total = headerSize + payload.length;
    final out = Uint8List(total);
    out[0] = magic[0];
    out[1] = magic[1];
    out[2] = magic[2];
    out[3] = magic[3];
    out[4] = type;
    out[5] = flags;
    out[6] = 0;
    out[7] = 0;
    final bd = ByteData.sublistView(out);
    bd.setUint32(8, payload.length, Endian.big);
    bd.setUint32(12, seq, Endian.big);
    if (payload.isNotEmpty) {
      out.setRange(headerSize, total, payload);
    }
    return out;
  }

  static DataFrame bind(String taskId, {int seq = 1}) => DataFrame(
        type: typeBind,
        seq: seq,
        payload: Uint8List.fromList(utf8.encode(taskId)),
      );

  static DataFrame data(Uint8List chunk, {required int seq}) => DataFrame(
        type: typeData,
        seq: seq,
        payload: chunk,
      );

  static DataFrame end({Map<String, dynamic>? meta, required int seq}) =>
      DataFrame(
        type: typeEnd,
        seq: seq,
        payload: meta == null
            ? Uint8List(0)
            : Uint8List.fromList(utf8.encode(jsonEncode(meta))),
      );

  static DataFrame cancel({required String reason, int seq = 0}) => DataFrame(
        type: typeCancel,
        seq: seq,
        payload: Uint8List.fromList(
          utf8.encode(jsonEncode({'ok': false, 'msg': reason})),
        ),
      );
}

/// Incremental reader decoding RKXF frames from a TCP Socket stream.
class FrameStreamReader {
  FrameStreamReader(Socket socket) {
    _sub = socket.listen(
      _onBytes,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
  }

  late final StreamSubscription<Uint8List> _sub;
  final BytesBuilder _buf = BytesBuilder(copy: false);
  Completer<void>? _signal;
  bool _done = false;
  Object? _error;

  void _wake() {
    final s = _signal;
    if (s != null && !s.isCompleted) {
      _signal = null;
      s.complete();
    }
  }

  void _onBytes(Uint8List data) {
    _buf.add(data);
    _wake();
  }

  void _onError(Object err) {
    _error = err;
    _done = true;
    _wake();
  }

  void _onDone() {
    _done = true;
    _wake();
  }

  Future<void> _ensureBytes(int need) async {
    while (_buf.length < need) {
      if (_error != null) throw _error!;
      if (_done) {
        throw const SocketException('数据通道已断开');
      }
      _signal ??= Completer<void>();
      await _signal!.future;
    }
  }

  Future<DataFrame?> readNext() async {
    if (_buf.length < DataFrame.headerSize) {
      if (_error != null) throw _error!;
      if (_done && _buf.isEmpty) return null;
      await _ensureBytes(DataFrame.headerSize);
    }
    final current = _buf.takeBytes();
    // Validate magic header.
    if (current[0] != DataFrame.magic[0] ||
        current[1] != DataFrame.magic[1] ||
        current[2] != DataFrame.magic[2] ||
        current[3] != DataFrame.magic[3]) {
      throw const FormatException('无效的数据通道帧 Magic 标识');
    }
    final bd = ByteData.sublistView(current);
    final type = current[4];
    final flags = current[5];
    final length = bd.getUint32(8, Endian.big);
    final seq = bd.getUint32(12, Endian.big);
    if (length > DataFrame.maxPayloadSize) {
      throw FormatException('数据帧 Payload 超出上限: $length');
    }

    final totalNeed = DataFrame.headerSize + length;
    if (current.length < totalNeed) {
      _buf.add(current);
      await _ensureBytes(totalNeed);
      final combined = _buf.takeBytes();
      final payload = Uint8List.fromList(
        combined.sublist(DataFrame.headerSize, totalNeed),
      );
      if (combined.length > totalNeed) {
        _buf.add(combined.sublist(totalNeed));
      }
      return DataFrame(type: type, flags: flags, seq: seq, payload: payload);
    }

    final payload = Uint8List.fromList(
      current.sublist(DataFrame.headerSize, totalNeed),
    );
    if (current.length > totalNeed) {
      _buf.add(current.sublist(totalNeed));
    }
    return DataFrame(type: type, flags: flags, seq: seq, payload: payload);
  }

  Future<void> close() => _sub.cancel();
}
