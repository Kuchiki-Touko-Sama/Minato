import 'dart:typed_data';

/// IEEE 802.3 CRC32 streaming calculator matching Go's hash/crc32.NewIEEE().
class Crc32Ieee {
  Crc32Ieee() : _crc = 0xFFFFFFFF;

  static final Uint32List _table = _buildTable();
  int _crc;

  static Uint32List _buildTable() {
    final table = Uint32List(256);
    const poly = 0xEDB88320;
    for (int i = 0; i < 256; i++) {
      int c = i;
      for (int j = 0; j < 8; j++) {
        c = (c & 1) != 0 ? (poly ^ (c >>> 1)) : (c >>> 1);
      }
      table[i] = c;
    }
    return table;
  }

  void add(List<int> bytes, [int start = 0, int? end]) {
    final limit = end ?? bytes.length;
    var c = _crc;
    for (int i = start; i < limit; i++) {
      c = _table[(c ^ bytes[i]) & 0xFF] ^ (c >>> 8);
    }
    _crc = c;
  }

  /// Returns 8-character lowercase big-endian hex string matching Go's Sum().
  String finalizeHex() {
    final val = (_crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
    return val.toRadixString(16).padLeft(8, '0');
  }
}
