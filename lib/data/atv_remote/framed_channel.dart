import 'dart:async';
import 'dart:typed_data';

import '../platform/secure_transport.dart';
import 'framing.dart';
import 'proto/proto_wire.dart';

/// Request/response view of a framed connection, used by the pairing
/// handshake where every client message is answered by exactly one frame.
class FramedChannel {
  FramedChannel(this.connection)
    : _frames = StreamIterator(connection.input.transform(const FrameDecoder()));

  final SecureConnection connection;
  final StreamIterator<Uint8List> _frames;

  Future<void> send(ProtoMessage message) => connection.write(encodeFrame(message.toBytes()));

  /// Next frame, or throws [TransportException] on timeout or close.
  Future<Uint8List> receive(Duration timeout) async {
    final bool hasNext;
    try {
      hasNext = await _frames.moveNext().timeout(timeout);
    } on TimeoutException {
      throw const TransportException(TransportError.timeout, 'no reply from TV');
    }
    if (!hasNext) throw const TransportException(TransportError.closed);
    return _frames.current;
  }

  Future<void> close() async {
    // Not awaited: cancelling the async* frame decoder only completes once it
    // resumes, which may require input that will never arrive.
    unawaited(_frames.cancel());
    await connection.close();
  }
}
