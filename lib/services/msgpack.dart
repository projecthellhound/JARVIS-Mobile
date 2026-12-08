import 'dart:convert';
import 'dart:typed_data';

/// Minimal MessagePack codec covering exactly what Fish Audio's
/// `/v1/tts/live` socket exchanges.
///
/// Written here rather than taken from a package because every published Dart
/// msgpack library is pinned below Dart 3 — `msgpack_dart` 1.0.1 and
/// `messagepack` 0.2.1 both declare `sdk: <3.0.0`, and this project runs Dart
/// 3.13.7. Adding one would mean overriding a constraint its author set
/// deliberately, for a protocol surface this narrow.
///
/// Encoded (client to server): string-keyed maps of strings, ints, bools and
/// nested maps — the `start`, `text`, `flush` and `stop` events.
/// Decoded (server to client): string-keyed maps whose values are strings,
/// ints, bools or a binary blob — the `audio`, `finish` and `error` events.
///
/// Anything outside that surface throws rather than guessing, so an unexpected
/// server frame surfaces as a clear error instead of silent corruption.
class MsgpackError implements Exception {
  final String message;
  const MsgpackError(this.message);
  @override
  String toString() => 'MsgpackError: $message';
}

Uint8List msgpackEncode(Object? value) {
  final out = BytesBuilder(copy: false);
  _write(out, value);
  return out.toBytes();
}

void _write(BytesBuilder out, Object? v) {
  if (v == null) {
    out.addByte(0xc0);
  } else if (v is bool) {
    out.addByte(v ? 0xc3 : 0xc2);
  } else if (v is int) {
    _writeInt(out, v);
  } else if (v is double) {
    final b = ByteData(9)
      ..setUint8(0, 0xcb)
      ..setFloat64(1, v);
    out.add(b.buffer.asUint8List());
  } else if (v is String) {
    _writeStr(out, v);
  } else if (v is Uint8List) {
    _writeBin(out, v);
  } else if (v is Map) {
    _writeMap(out, v);
  } else if (v is List) {
    _writeList(out, v);
  } else {
    throw MsgpackError('cannot encode ${v.runtimeType}');
  }
}

void _writeInt(BytesBuilder out, int v) {
  if (v >= 0) {
    if (v < 0x80) {
      out.addByte(v);
    } else if (v <= 0xff) {
      out..addByte(0xcc)..addByte(v);
    } else if (v <= 0xffff) {
      out.addByte(0xcd);
      out.add((ByteData(2)..setUint16(0, v)).buffer.asUint8List());
    } else if (v <= 0xffffffff) {
      out.addByte(0xce);
      out.add((ByteData(4)..setUint32(0, v)).buffer.asUint8List());
    } else {
      out.addByte(0xcf);
      out.add((ByteData(8)..setUint64(0, v)).buffer.asUint8List());
    }
  } else {
    if (v >= -32) {
      out.addByte(0xe0 | (v + 32));
    } else if (v >= -128) {
      out.addByte(0xd0);
      out.add((ByteData(1)..setInt8(0, v)).buffer.asUint8List());
    } else if (v >= -32768) {
      out.addByte(0xd1);
      out.add((ByteData(2)..setInt16(0, v)).buffer.asUint8List());
    } else if (v >= -2147483648) {
      out.addByte(0xd2);
      out.add((ByteData(4)..setInt32(0, v)).buffer.asUint8List());
    } else {
      out.addByte(0xd3);
      out.add((ByteData(8)..setInt64(0, v)).buffer.asUint8List());
    }
  }
}

void _writeStr(BytesBuilder out, String s) {
  final b = utf8.encode(s);
  final n = b.length;
  if (n < 32) {
    out.addByte(0xa0 | n);
  } else if (n <= 0xff) {
    out..addByte(0xd9)..addByte(n);
  } else if (n <= 0xffff) {
    out.addByte(0xda);
    out.add((ByteData(2)..setUint16(0, n)).buffer.asUint8List());
  } else {
    out.addByte(0xdb);
    out.add((ByteData(4)..setUint32(0, n)).buffer.asUint8List());
  }
  out.add(b);
}

void _writeBin(BytesBuilder out, Uint8List b) {
  final n = b.length;
  if (n <= 0xff) {
    out..addByte(0xc4)..addByte(n);
  } else if (n <= 0xffff) {
    out.addByte(0xc5);
    out.add((ByteData(2)..setUint16(0, n)).buffer.asUint8List());
  } else {
    out.addByte(0xc6);
    out.add((ByteData(4)..setUint32(0, n)).buffer.asUint8List());
  }
  out.add(b);
}

void _writeMap(BytesBuilder out, Map<dynamic, dynamic> m) {
  final n = m.length;
  if (n < 16) {
    out.addByte(0x80 | n);
  } else if (n <= 0xffff) {
    out.addByte(0xde);
    out.add((ByteData(2)..setUint16(0, n)).buffer.asUint8List());
  } else {
    out.addByte(0xdf);
    out.add((ByteData(4)..setUint32(0, n)).buffer.asUint8List());
  }
  m.forEach((k, v) {
    _write(out, k);
    _write(out, v);
  });
}

void _writeList(BytesBuilder out, List<dynamic> l) {
  final n = l.length;
  if (n < 16) {
    out.addByte(0x90 | n);
  } else if (n <= 0xffff) {
    out.addByte(0xdc);
    out.add((ByteData(2)..setUint16(0, n)).buffer.asUint8List());
  } else {
    out.addByte(0xdd);
    out.add((ByteData(4)..setUint32(0, n)).buffer.asUint8List());
  }
  for (final v in l) {
    _write(out, v);
  }
}

Object? msgpackDecode(Uint8List bytes) => _Reader(bytes).read();

class _Reader {
  final Uint8List _b;
  final ByteData _d;
  int _i = 0;

  _Reader(this._b) : _d = ByteData.sublistView(_b);

  Object? read() {
    if (_i >= _b.length) throw const MsgpackError('unexpected end of frame');
    final c = _b[_i++];

    if (c <= 0x7f) return c; // positive fixint
    if (c >= 0xe0) return c - 256; // negative fixint
    if ((c & 0xf0) == 0x80) return _map(c & 0x0f);
    if ((c & 0xf0) == 0x90) return _list(c & 0x0f);
    if ((c & 0xe0) == 0xa0) return _str(c & 0x1f);

    switch (c) {
      case 0xc0:
        return null;
      case 0xc2:
        return false;
      case 0xc3:
        return true;
      case 0xc4:
        return _bin(_u8());
      case 0xc5:
        return _bin(_u16());
      case 0xc6:
        return _bin(_u32());
      case 0xca:
        final v = _d.getFloat32(_i);
        _i += 4;
        return v;
      case 0xcb:
        final v = _d.getFloat64(_i);
        _i += 8;
        return v;
      case 0xcc:
        return _u8();
      case 0xcd:
        return _u16();
      case 0xce:
        return _u32();
      case 0xcf:
        final v = _d.getUint64(_i);
        _i += 8;
        return v;
      case 0xd0:
        final v = _d.getInt8(_i);
        _i += 1;
        return v;
      case 0xd1:
        final v = _d.getInt16(_i);
        _i += 2;
        return v;
      case 0xd2:
        final v = _d.getInt32(_i);
        _i += 4;
        return v;
      case 0xd3:
        final v = _d.getInt64(_i);
        _i += 8;
        return v;
      case 0xd9:
        return _str(_u8());
      case 0xda:
        return _str(_u16());
      case 0xdb:
        return _str(_u32());
      case 0xdc:
        return _list(_u16());
      case 0xdd:
        return _list(_u32());
      case 0xde:
        return _map(_u16());
      case 0xdf:
        return _map(_u32());
      default:
        throw MsgpackError(
            'unsupported msgpack type 0x${c.toRadixString(16)}');
    }
  }

  int _u8() => _b[_i++];
  int _u16() {
    final v = _d.getUint16(_i);
    _i += 2;
    return v;
  }

  int _u32() {
    final v = _d.getUint32(_i);
    _i += 4;
    return v;
  }

  String _str(int n) {
    _need(n);
    final s = utf8.decode(_b.sublist(_i, _i + n), allowMalformed: true);
    _i += n;
    return s;
  }

  Uint8List _bin(int n) {
    _need(n);
    // A copy, not a view: the audio outlives the socket frame it arrived in.
    final out = Uint8List.fromList(_b.sublist(_i, _i + n));
    _i += n;
    return out;
  }

  Map<String, Object?> _map(int n) {
    final m = <String, Object?>{};
    for (var k = 0; k < n; k++) {
      final key = read();
      m['$key'] = read();
    }
    return m;
  }

  List<Object?> _list(int n) => [for (var k = 0; k < n; k++) read()];

  void _need(int n) {
    if (_i + n > _b.length) {
      throw const MsgpackError('frame truncated');
    }
  }
}
