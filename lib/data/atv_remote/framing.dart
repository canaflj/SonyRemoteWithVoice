import 'dart:async';
import 'dart:typed_data';

import 'proto/proto_wire.dart';

/// Both Android TV Remote channels prefix each protobuf message with its
/// length as a varint.
///
/// Real messages are tens of bytes; anything above this limit indicates a
/// corrupt stream or a hostile peer, so the connection is dropped instead of
/// buffering unbounded data.
const int maxFrameBytes = 64 * 1024;

Uint8List encodeFrame(Uint8List message) {
  if (message.length > maxFrameBytes) {
    throw ArgumentError.value(message.length, 'message', 'frame too large');
  }
  final out = BytesBuilder(copy: false);
  ProtoWriter.writeVarint(out, message.length);
  out.add(message);
  return out.takeBytes();
}

class FrameFormatException implements Exception {
  FrameFormatException(this.message);

  final String message;

  @override
  String toString() => 'FrameFormatException: $message';
}

/// Reassembles length-prefixed frames from arbitrary TCP chunking.
class FrameDecoder extends StreamTransformerBase<Uint8List, Uint8List> {
  const FrameDecoder();

  static const int _maxLengthPrefixBytes = 5;

  @override
  Stream<Uint8List> bind(Stream<Uint8List> stream) async* {
    var buffer = Uint8List(0);
    await for (final chunk in stream) {
      buffer = buffer.isEmpty
          ? chunk
          : (BytesBuilder(copy: false)
                  ..add(buffer)
                  ..add(chunk))
                .takeBytes();
      while (true) {
        final header = _readLength(buffer);
        if (header == null) break;
        final (length, headerBytes) = header;
        if (buffer.length < headerBytes + length) break;
        yield Uint8List.sublistView(buffer, headerBytes, headerBytes + length);
        buffer = Uint8List.sublistView(buffer, headerBytes + length);
      }
      if (buffer.length > maxFrameBytes + _maxLengthPrefixBytes) {
        throw FrameFormatException('buffered data exceeds frame limit');
      }
    }
  }

  /// Returns (payload length, prefix size) or null if the prefix is incomplete.
  static (int, int)? _readLength(Uint8List buffer) {
    var value = 0;
    for (var i = 0; i < buffer.length; i++) {
      if (i >= _maxLengthPrefixBytes) {
        throw FrameFormatException('length prefix too long');
      }
      final byte = buffer[i];
      value |= (byte & 0x7f) << (7 * i);
      if (byte & 0x80 == 0) {
        if (value > maxFrameBytes) {
          throw FrameFormatException('frame of $value bytes exceeds limit');
        }
        return (value, i + 1);
      }
    }
    return null;
  }
}
