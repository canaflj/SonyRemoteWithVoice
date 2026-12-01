import 'dart:async';
import 'dart:typed_data';

import '../platform/secure_transport.dart';
import 'framing.dart';
import 'proto/proto_wire.dart';
import 'proto/remote_messages.dart';

/// Feature bits this client advertises in `remote_configure` and
/// `remote_set_active`. 622 = ping | key | ime | power | volume | app-link,
/// the mask used by existing open-source clients.
const int clientFeatureMask = 622;

const RemoteDeviceInfo clientDeviceInfo = RemoteDeviceInfo(
  model: 'BRAVIA Remote',
  vendor: 'bravia_remote',
  packageName: 'atvremote',
  appVersion: '0.1.0',
);

/// One live connection on the remote port (TCP 6466).
///
/// Answers the TV's configure / set-active / ping messages and turns the
/// TV's status messages into [events]. The TV pings every few seconds; if
/// nothing arrives within [silenceTimeout] the session is considered dead.
class AtvRemoteSession {
  AtvRemoteSession._(this._connection, this.silenceTimeout);

  static const Duration defaultSilenceTimeout = Duration(seconds: 16);
  static const Duration handshakeTimeout = Duration(seconds: 8);

  /// Waits until the TV has sent `remote_configure` and been answered.
  static Future<AtvRemoteSession> open(
    SecureConnection connection, {
    Duration silenceTimeout = defaultSilenceTimeout,
  }) async {
    final session = AtvRemoteSession._(connection, silenceTimeout);
    session._start();
    try {
      await session._configured.future.timeout(handshakeTimeout);
    } on TimeoutException {
      await session.close();
      throw const TransportException(TransportError.timeout, 'TV did not configure session');
    } on Object {
      await session.close();
      rethrow;
    }
    return session;
  }

  final SecureConnection _connection;
  final Duration silenceTimeout;
  final StreamController<RemoteEvent> _events = StreamController<RemoteEvent>.broadcast();
  final Completer<void> _configured = Completer<void>();
  final Completer<Object?> _done = Completer<Object?>();
  StreamSubscription<Uint8List>? _subscription;
  Timer? _watchdog;

  /// TV status updates (power, volume, IME, current app).
  Stream<RemoteEvent> get events => _events.stream;

  /// Completes when the session ends; the value is the error, if any.
  Future<Object?> get done => _done.future;

  bool get isOpen => !_done.isCompleted;

  void _start() {
    _resetWatchdog();
    _subscription = _connection.input
        .transform(const FrameDecoder())
        .listen(
          _onFrame,
          onError: _finish,
          onDone: () => _finish(const TransportException(TransportError.closed)),
          cancelOnError: true,
        );
  }

  void _onFrame(Uint8List frame) {
    _resetWatchdog();
    final RemoteEvent event;
    try {
      event = RemoteEvent.decode(frame);
    } on ProtoFormatException catch (e) {
      _finish(e);
      return;
    }
    switch (event) {
      case RemoteConfigureEvent():
        unawaited(_send(OutboundRemoteMessage.configure(clientFeatureMask, clientDeviceInfo)));
        if (!_configured.isCompleted) _configured.complete();
      case RemoteSetActiveEvent():
        unawaited(_send(OutboundRemoteMessage.setActive(clientFeatureMask)));
      case RemotePingEvent(:final value):
        unawaited(_send(OutboundRemoteMessage.pingResponse(value)));
      case RemoteErrorEvent():
      case RemoteUnhandledEvent():
        break;
      default:
        _events.add(event);
    }
  }

  void _resetWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer(silenceTimeout, () {
      _finish(const TransportException(TransportError.timeout, 'TV stopped responding'));
    });
  }

  Future<void> _send(OutboundRemoteMessage message) async {
    if (!isOpen) throw const TransportException(TransportError.closed);
    try {
      await _connection.write(encodeFrame(message.toBytes()));
    } on TransportException catch (e) {
      _finish(e);
      rethrow;
    }
  }

  Future<void> sendKey(int androidKeyCode, [KeyDirection direction = KeyDirection.short]) =>
      _send(OutboundRemoteMessage.key(androidKeyCode, direction));

  Future<void> sendAppLink(String link) => _send(OutboundRemoteMessage.launchAppLink(link));

  Future<void> sendImeText({
    required int imeCounter,
    required int fieldCounter,
    required String text,
  }) => _send(
    OutboundRemoteMessage.imeText(imeCounter: imeCounter, fieldCounter: fieldCounter, text: text),
  );

  void _finish([Object? error]) {
    if (_done.isCompleted) return;
    _watchdog?.cancel();
    if (!_configured.isCompleted) {
      _configured.completeError(error ?? const TransportException(TransportError.closed));
    }
    _done.complete(error);
    unawaited(_subscription?.cancel());
    unawaited(_events.close());
    unawaited(_connection.close().catchError((_) {}));
  }

  Future<void> close() async => _finish();
}
