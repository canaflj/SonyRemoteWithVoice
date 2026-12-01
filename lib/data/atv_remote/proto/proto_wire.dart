import 'dart:convert';
import 'dart:typed_data';

/// Minimal protobuf wire-format codec (proto2/proto3 compatible).
///
/// The Android TV Remote v2 protocol uses a small, fixed set of messages, so
/// a hand-written codec avoids a protoc/codegen toolchain. Only the wire
/// types used by the protocol are supported: varint (0), length-delimited (2).
/// Fixed32/fixed64 fields sent by a TV are skipped, never rejected.
class ProtoWriter {
  final BytesBuilder _out = BytesBuilder(copy: false);

  static const int _wireVarint = 0;
  static const int _wireLengthDelimited = 2;

  void writeInt(int field, int? value) {
    if (value == null) return;
    _tag(field, _wireVarint);
    writeVarint(_out, value);
  }

  void writeBool(int field, bool? value) {
    if (value == null) return;
    writeInt(field, value ? 1 : 0);
  }

  void writeString(int field, String? value) {
    if (value == null) return;
    writeBytes(field, utf8.encode(value));
  }

  void writeBytes(int field, List<int>? value) {
    if (value == null) return;
    _tag(field, _wireLengthDelimited);
    writeVarint(_out, value.length);
    _out.add(value);
  }

  /// Writes an embedded message. An empty message is still emitted, because
  /// presence of a sub-message (e.g. `pairing_configuration_ack {}`) is
  /// itself meaningful in this protocol.
  void writeMessage(int field, ProtoMessage? message) {
    if (message == null) return;
    writeBytes(field, message.toBytes());
  }

  void _tag(int field, int wireType) => writeVarint(_out, (field << 3) | wireType);

  Uint8List takeBytes() => _out.takeBytes();

  /// Encodes [value] as an unsigned LEB128 varint. Negative values are
  /// encoded as 64-bit two's complement (10 bytes), matching protobuf int32.
  static void writeVarint(BytesBuilder out, int value) {
    var v = value;
    if (v < 0) {
      // Dart ints are 64-bit on the VM; emit the 10-byte two's complement.
      for (var i = 0; i < 9; i++) {
        out.addByte((v & 0x7f) | 0x80);
        v = v >> 7;
      }
      out.addByte(1);
      return;
    }
    while (v >= 0x80) {
      out.addByte((v & 0x7f) | 0x80);
      v >>= 7;
    }
    out.addByte(v);
  }
}

/// Thrown when bytes from the network do not form a valid protobuf message.
class ProtoFormatException implements Exception {
  ProtoFormatException(this.message);

  final String message;

  @override
  String toString() => 'ProtoFormatException: $message';
}

/// A decoded field: either a varint value or a length-delimited payload.
class ProtoField {
  ProtoField.varint(this.number, int this.varint) : bytes = null;
  ProtoField.bytes(this.number, Uint8List this.bytes) : varint = null;

  final int number;
  final int? varint;
  final Uint8List? bytes;
}

class ProtoReader {
  ProtoReader(this._data);

  final Uint8List _data;
  int _pos = 0;

  static const int _maxVarintBytes = 10;

  /// Reads all fields. Unknown wire types 1 (fixed64) and 5 (fixed32) are
  /// skipped; groups (3/4) are rejected as malformed for this protocol.
  List<ProtoField> readAll() {
    final fields = <ProtoField>[];
    while (_pos < _data.length) {
      final tag = _readVarint();
      final number = tag >> 3;
      final wireType = tag & 0x7;
      if (number == 0) throw ProtoFormatException('field number 0');
      switch (wireType) {
        case 0:
          fields.add(ProtoField.varint(number, _readVarint()));
        case 1:
          _skip(8);
        case 2:
          final length = _readVarint();
          if (length < 0 || _pos + length > _data.length) {
            throw ProtoFormatException('length $length exceeds buffer');
          }
          fields.add(ProtoField.bytes(number, Uint8List.sublistView(_data, _pos, _pos + length)));
          _pos += length;
        case 5:
          _skip(4);
        default:
          throw ProtoFormatException('unsupported wire type $wireType');
      }
    }
    return fields;
  }

  void _skip(int count) {
    if (_pos + count > _data.length) {
      throw ProtoFormatException('truncated fixed-width field');
    }
    _pos += count;
  }

  int _readVarint() {
    var result = 0;
    var shift = 0;
    for (var i = 0; i < _maxVarintBytes; i++) {
      if (_pos >= _data.length) throw ProtoFormatException('truncated varint');
      final byte = _data[_pos++];
      result |= (byte & 0x7f) << shift;
      if (byte & 0x80 == 0) return result;
      shift += 7;
    }
    throw ProtoFormatException('varint too long');
  }
}

/// Convenience accessors over decoded fields (last value wins, per spec).
class ProtoFields {
  ProtoFields.decode(Uint8List data) : _fields = ProtoReader(data).readAll();

  final List<ProtoField> _fields;

  ProtoField? _last(int number) {
    for (var i = _fields.length - 1; i >= 0; i--) {
      if (_fields[i].number == number) return _fields[i];
    }
    return null;
  }

  bool has(int number) => _last(number) != null;

  int? int32(int number) {
    final v = _last(number)?.varint;
    if (v == null) return null;
    // Sign-extend int32 values that were sent as 64-bit two's complement.
    return v.toSigned(32);
  }

  bool? boolean(int number) {
    final v = _last(number)?.varint;
    return v == null ? null : v != 0;
  }

  Uint8List? bytes(int number) => _last(number)?.bytes;

  String? string(int number) {
    final b = bytes(number);
    return b == null ? null : utf8.decode(b, allowMalformed: true);
  }

  Iterable<Uint8List> repeatedBytes(int number) =>
      _fields.where((f) => f.number == number && f.bytes != null).map((f) => f.bytes!);
}

abstract class ProtoMessage {
  const ProtoMessage();

  void writeTo(ProtoWriter writer);

  Uint8List toBytes() {
    final writer = ProtoWriter();
    writeTo(writer);
    return writer.takeBytes();
  }
}

/// Inline message whose body is written by a closure.
class RawProtoMessage extends ProtoMessage {
  const RawProtoMessage(this._write);

  final void Function(ProtoWriter) _write;

  @override
  void writeTo(ProtoWriter writer) => _write(writer);
}
