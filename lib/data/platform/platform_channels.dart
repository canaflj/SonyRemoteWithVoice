import 'dart:async';

import 'package:flutter/services.dart';

import '../../domain/endpoint_validation.dart';
import '../../domain/entities/tv_device.dart';
import '../../domain/services.dart';
import 'secure_transport.dart';

/// Channel names shared with MainActivity.kt.
abstract final class _Channels {
  static const tls = MethodChannel('bravia_remote/tls');
  static const tlsEvents = EventChannel('bravia_remote/tls_events');
  static const identity = MethodChannel('bravia_remote/identity');
  static const nsd = EventChannel('bravia_remote/nsd_events');
}

/// TLS sockets implemented natively so the client key can stay inside the
/// Android Keystore (Dart's SecureSocket requires an exportable PEM key).
class PlatformSecureTransport implements SecureTransport {
  PlatformSecureTransport() {
    // Lives as long as the app; the native event channel is a singleton.
    _Channels.tlsEvents.receiveBroadcastStream().listen(_dispatch);
  }

  final Map<int, _PlatformConnection> _open = {};

  /// Events that raced ahead of the `connect` reply, replayed on registration.
  final Map<int, List<Map<Object?, Object?>>> _early = {};

  /// Bounds [_early]; a connection that never registers is abandoned.
  static const int _maxEarlyEvents = 64;

  @override
  Future<SecureConnection> connect({
    required String host,
    required int port,
    Uint8List? pinnedSha256,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    try {
      final reply = await _Channels.tls.invokeMapMethod<String, Object?>('connect', {
        'host': host,
        'port': port,
        'pinSha256': pinnedSha256,
        'timeoutMs': timeout.inMilliseconds,
      });
      final id = reply!['id']! as int;
      final connection = _PlatformConnection(id, reply['peerCertificate']! as Uint8List);
      _open[id] = connection;
      _early.remove(id)?.forEach(_dispatch);
      return connection;
    } on PlatformException catch (e) {
      throw TransportException(_errorFromCode(e.code), e.message);
    }
  }

  void _dispatch(dynamic event) {
    if (event is! Map) return;
    final id = event['id'];
    if (id is! int) return;
    final connection = _open[id];
    if (connection == null) {
      final pending = _early.putIfAbsent(id, () => []);
      if (pending.length < _maxEarlyEvents) pending.add(event);
      return;
    }
    switch (event['type']) {
      case 'data':
        connection._input.add(event['data'] as Uint8List);
      case 'closed':
        _open.remove(id);
        unawaited(connection._input.close());
      case 'error':
        _open.remove(id);
        connection._input.addError(
          TransportException(
            _errorFromCode(event['code'] as String? ?? ''),
            event['message'] as String?,
          ),
        );
        unawaited(connection._input.close());
    }
  }

  static TransportError _errorFromCode(String code) => switch (code) {
    'UNREACHABLE' => TransportError.unreachable,
    'TIMEOUT' => TransportError.timeout,
    'TLS_REJECTED' => TransportError.tlsRejected,
    'CERT_MISMATCH' => TransportError.certificateMismatch,
    _ => TransportError.io,
  };
}

class _PlatformConnection implements SecureConnection {
  _PlatformConnection(this._id, this.peerCertificate);

  final int _id;
  final StreamController<Uint8List> _input = StreamController<Uint8List>();

  @override
  final Uint8List peerCertificate;

  @override
  Stream<Uint8List> get input => _input.stream;

  @override
  Future<void> write(Uint8List data) async {
    try {
      await _Channels.tls.invokeMethod<void>('write', {'id': _id, 'data': data});
    } on PlatformException catch (e) {
      throw TransportException(TransportError.io, e.message);
    }
  }

  @override
  Future<void> close() async {
    await _Channels.tls.invokeMethod<void>('close', {'id': _id});
    // Not awaited: completes only once a paused listener sees the done event.
    if (!_input.isClosed) unawaited(_input.close());
  }
}

class PlatformClientIdentity implements ClientIdentity {
  @override
  Future<Uint8List> certificate() async =>
      (await _Channels.identity.invokeMethod<Uint8List>('certificate'))!;

  @override
  Future<void> reset() => _Channels.identity.invokeMethod<void>('reset');
}

/// mDNS/DNS-SD discovery of `_androidtvremote2._tcp` via Android NsdManager.
///
/// The native event channel supports one listener at a time, so a single
/// native browse is shared by all callers and runs while anyone listens.
class NsdDiscoveryService implements TvDiscoveryService {
  NsdDiscoveryService() {
    _updates = StreamController<List<TvEndpoint>>.broadcast(
      onListen: _startNative,
      onCancel: _stopNative,
    );
  }

  late final StreamController<List<TvEndpoint>> _updates;
  final Map<String, TvEndpoint> _found = {};
  StreamSubscription<dynamic>? _native;

  @override
  Stream<List<TvEndpoint>> discover() async* {
    // A late subscriber first gets what the running browse already found.
    if (_found.isNotEmpty) yield List.unmodifiable(_found.values);
    yield* _updates.stream;
  }

  void _startNative() {
    _found.clear();
    _native = _Channels.nsd.receiveBroadcastStream().listen(_onEvent, onError: _updates.addError);
  }

  void _stopNative() {
    unawaited(_native?.cancel());
    _native = null;
  }

  void _onEvent(dynamic event) {
    if (event is! Map) return;
    final name = event['name'];
    if (event['lost'] == true && name is String) {
      _found.remove(name);
    } else {
      final endpoint = endpointFromDiscovery(name: name, host: event['host'], port: event['port']);
      if (endpoint == null) return;
      _found[endpoint.name] = endpoint;
    }
    _updates.add(List.unmodifiable(_found.values));
  }
}
