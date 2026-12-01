import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../domain/entities/tv_device.dart';
import '../../domain/services.dart';
import '../atv_remote/framing.dart';
import '../atv_remote/key_codes.dart';
import '../atv_remote/pairing_secret.dart';
import '../atv_remote/proto/pairing_messages.dart';
import '../atv_remote/proto/proto_wire.dart';
import '../atv_remote/proto/remote_messages.dart';
import '../atv_remote/x509_rsa.dart';
import '../platform/secure_transport.dart';
import 'mock_certificates.dart';

/// In-memory Android TV that speaks the server side of both protocols.
///
/// Used by automated tests and by the app when built with
/// `--dart-define=MOCK_TV=true`. It follows the protocol as documented by
/// open-source clients; it does NOT prove compatibility with a real X75H.
class MockTv {
  MockTv({
    this.name = 'Mock BRAVIA X75H',
    this.host = '192.168.0.50',
    this.pingInterval = const Duration(seconds: 5),
    this.fixedNonce,
    Uint8List? certificate,
  }) : certificate = certificate ?? mockServerCertificate;

  final String name;
  String host;
  final Duration pingInterval;

  /// When set, the displayed code is deterministic (useful for development).
  final List<int>? fixedNonce;
  final Uint8List certificate;

  final Set<String> _trustedClients = {};
  final List<_MockConnection> _connections = [];
  final List<int> receivedKeys = [];
  final List<String> launchedLinks = [];

  /// Link host or market package id → package the mock "opens".
  final Map<String, String> installedApps = {
    'www.youtube.com': 'com.google.android.youtube.tv',
    'www.netflix.com': 'com.netflix.ninja',
  };
  String? displayedCode;
  String? lastImeText;
  bool reachable = true;
  bool isOn = true;
  int volume = 10;
  bool muted = false;
  static const int maxVolume = 100;

  TvEndpoint get endpoint => TvEndpoint(name: name, host: host);
  String get certificateSha256 => sha256.convert(certificate).toString();
  bool trusts(Uint8List clientCert) =>
      _trustedClients.contains(sha256.convert(clientCert).toString());

  /// Simulates a network drop: every open connection closes.
  void dropConnections() {
    for (final c in List.of(_connections)) {
      c.closeFromServer();
    }
  }

  /// Simulates the user (or a factory reset) revoking this phone.
  void forgetClients() => _trustedClients.clear();

  /// Simulates a text field gaining focus on the TV.
  void focusTextField({String value = ''}) => _broadcast(
    _remote(
      RemoteField.imeShowRequest,
      RawProtoMessage(
        (w) => w.writeMessage(
          2,
          RawProtoMessage(
            (s) => s
              ..writeInt(1, 7)
              ..writeString(2, value),
          ),
        ),
      ),
    ),
  );

  /// Simulates an app coming to the foreground.
  void showApp(String package) => _broadcast(
    _remote(
      RemoteField.imeKeyInject,
      RawProtoMessage((w) => w.writeMessage(1, RawProtoMessage((a) => a.writeString(12, package)))),
    ),
  );

  /// Simulates the TV being turned on/off by its own remote.
  void setPower(bool on) {
    isOn = on;
    _broadcast(_powerMessage());
  }

  SecureConnection _open(int port, Uint8List clientCert) {
    final connection = _MockConnection(certificate, onClose: _connections.remove);
    _connections.add(connection);
    if (port == endpoint.pairingPort) {
      _PairingServer(this, connection, clientCert);
    } else {
      _RemoteServer(this, connection);
    }
    return connection;
  }

  void _broadcast(ProtoMessage message) {
    for (final c in _connections.where((c) => c.isRemote)) {
      c.sendFromServer(message);
    }
  }

  ProtoMessage _powerMessage() =>
      _remote(RemoteField.start, RawProtoMessage((w) => w.writeBool(1, isOn ? true : null)));

  ProtoMessage _volumeMessage() => _remote(
    RemoteField.setVolumeLevel,
    RawProtoMessage(
      (w) => w
        ..writeInt(6, maxVolume)
        ..writeInt(7, volume)
        ..writeBool(8, muted ? true : null),
    ),
  );
}

ProtoMessage _remote(int field, ProtoMessage payload) =>
    RawProtoMessage((w) => w.writeMessage(field, payload));

class _MockConnection implements SecureConnection {
  _MockConnection(this.peerCertificate, {required this.onClose});

  final void Function(_MockConnection) onClose;
  final StreamController<Uint8List> _toClient = StreamController<Uint8List>();
  final StreamController<Uint8List> _toServer = StreamController<Uint8List>();
  bool isRemote = false;
  bool _closed = false;

  @override
  final Uint8List peerCertificate;

  @override
  Stream<Uint8List> get input => _toClient.stream;

  Stream<Uint8List> get serverFrames => _toServer.stream.transform(const FrameDecoder());

  void sendFromServer(ProtoMessage message) {
    if (!_closed) _toClient.add(encodeFrame(message.toBytes()));
  }

  void closeFromServer() => unawaited(close());

  @override
  Future<void> write(Uint8List data) async {
    if (_closed) throw const TransportException(TransportError.closed);
    // Deliver asynchronously, like a real socket.
    scheduleMicrotask(() {
      if (!_closed) _toServer.add(data);
    });
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    onClose(this);
    // Not awaited: close() only completes once a (possibly paused) listener
    // has received the done event.
    unawaited(_toClient.close());
    unawaited(_toServer.close());
  }
}

class _PairingServer {
  _PairingServer(this.tv, this.connection, this.clientCert) {
    connection.serverFrames.listen(_onFrame);
  }

  final MockTv tv;
  final _MockConnection connection;
  final Uint8List clientCert;

  void _reply(int field, [ProtoMessage? payload]) => connection.sendFromServer(
    ServerPairingMessage(PairingStatus.ok, field, payload ?? RawProtoMessage((_) {})),
  );

  void _onFrame(Uint8List frame) {
    final msg = ClientPairingView.decode(frame);
    if (msg.isRequest) {
      _reply(
        ServerPairingMessage.requestAckField,
        RawProtoMessage((w) => w.writeString(1, tv.name)),
      );
    } else if (msg.isOption) {
      _reply(
        ServerPairingMessage.optionField,
        RawProtoMessage(
          (w) => w
            ..writeMessage(1, const PairingEncoding(PairingEncodingType.hexadecimal, 6))
            ..writeInt(3, PairingRole.input.code),
        ),
      );
    } else if (msg.isConfiguration) {
      final random = Random.secure();
      final nonce = tv.fixedNonce ?? [random.nextInt(256), random.nextInt(256)];
      tv.displayedCode = pairingCodeForNonce(
        client: rsaPublicKeyFromCertificate(clientCert),
        server: rsaPublicKeyFromCertificate(tv.certificate),
        nonce: nonce,
      );
      _reply(ServerPairingMessage.configurationAckField);
    } else if (msg.secret case final Uint8List secret) {
      final expected = derivePairingSecret(
        client: rsaPublicKeyFromCertificate(clientCert),
        server: rsaPublicKeyFromCertificate(tv.certificate),
        code: tv.displayedCode ?? '',
      ).secret;
      if (expected != null && _equal(secret, expected)) {
        tv._trustedClients.add(sha256.convert(clientCert).toString());
        _reply(ServerPairingMessage.secretAckField);
      } else {
        connection
          ..sendFromServer(const ServerPairingMessage(PairingStatus.badSecret))
          ..closeFromServer();
      }
      tv.displayedCode = null;
    }
  }

  static bool _equal(List<int> a, List<int> b) =>
      a.length == b.length && Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);
}

class _RemoteServer {
  _RemoteServer(this.tv, this.connection) {
    connection.isRemote = true;
    connection.serverFrames.listen(_onFrame, onDone: () => _ping?.cancel());
    connection.sendFromServer(
      _remote(
        RemoteField.configure,
        RawProtoMessage(
          (w) => w
            ..writeInt(1, 622)
            ..writeMessage(
              2,
              RawProtoMessage(
                (d) => d
                  ..writeString(1, 'KD-55X750H')
                  ..writeString(2, 'Sony'),
              ),
            ),
        ),
      ),
    );
  }

  final MockTv tv;
  final _MockConnection connection;
  Timer? _ping;
  int _pingCounter = 0;

  void _onFrame(Uint8List frame) {
    final f = ProtoFields.decode(frame);
    if (f.has(RemoteField.configure)) {
      connection.sendFromServer(_remote(RemoteField.setActive, RawProtoMessage((_) {})));
    } else if (f.has(RemoteField.setActive)) {
      connection
        ..sendFromServer(tv._powerMessage())
        ..sendFromServer(tv._volumeMessage());
      _ping = Timer.periodic(tv.pingInterval, (_) {
        connection.sendFromServer(
          _remote(RemoteField.pingRequest, RawProtoMessage((w) => w.writeInt(1, ++_pingCounter))),
        );
      });
    } else if (f.bytes(RemoteField.keyInject) case final Uint8List key) {
      _onKey(ProtoFields.decode(key).int32(1) ?? 0);
    } else if (f.bytes(RemoteField.appLinkLaunchRequest) case final Uint8List launch) {
      final link = ProtoFields.decode(launch).string(1) ?? '';
      tv.launchedLinks.add(link);
      final package =
          tv.installedApps[Uri.tryParse(link)?.host] ??
          tv.installedApps[Uri.tryParse(link)?.queryParameters['id']];
      if (package != null) tv.showApp(package);
    } else if (f.bytes(RemoteField.imeBatchEdit) case final Uint8List edit) {
      final info = ProtoFields.decode(edit).bytes(3);
      final status = info == null ? null : ProtoFields.decode(info).bytes(2);
      tv.lastImeText = status == null ? null : ProtoFields.decode(status).string(3);
    }
  }

  void _onKey(int code) {
    tv.receivedKeys.add(code);
    switch (code) {
      case AndroidKeyCode.power:
        tv.setPower(!tv.isOn);
      case AndroidKeyCode.volumeUp:
        tv.volume = min(MockTv.maxVolume, tv.volume + 1);
        tv._broadcast(tv._volumeMessage());
      case AndroidKeyCode.volumeDown:
        tv.volume = max(0, tv.volume - 1);
        tv._broadcast(tv._volumeMessage());
      case AndroidKeyCode.volumeMute:
        tv.muted = !tv.muted;
        tv._broadcast(tv._volumeMessage());
    }
  }
}

/// Routes connections to mock TVs by host, emulating TLS outcomes.
class MockSecureTransport implements SecureTransport {
  MockSecureTransport(this.tvs, {Uint8List? clientCertificate})
    : clientCertificate = clientCertificate ?? mockClientCertificate;

  final List<MockTv> tvs;
  final Uint8List clientCertificate;

  @override
  Future<SecureConnection> connect({
    required String host,
    required int port,
    Uint8List? pinnedSha256,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final tv = tvs.where((t) => t.host == host && t.reachable).firstOrNull;
    final isKnownPort =
        tv != null && (port == tv.endpoint.pairingPort || port == tv.endpoint.remotePort);
    if (tv == null || !isKnownPort) {
      throw const TransportException(TransportError.unreachable);
    }
    if (pinnedSha256 != null && sha256.convert(tv.certificate).toString() != _hex(pinnedSha256)) {
      throw const TransportException(TransportError.certificateMismatch);
    }
    if (port == tv.endpoint.remotePort && !tv.trusts(clientCertificate)) {
      throw const TransportException(TransportError.tlsRejected);
    }
    return tv._open(port, clientCertificate);
  }

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

class MockClientIdentity implements ClientIdentity {
  @override
  Future<Uint8List> certificate() async => mockClientCertificate;

  @override
  Future<void> reset() async {}
}

class MockDiscoveryService implements TvDiscoveryService {
  MockDiscoveryService(this.tvs);

  final List<MockTv> tvs;

  @override
  Stream<List<TvEndpoint>> discover() async* {
    yield [for (final tv in tvs.where((t) => t.reachable)) tv.endpoint];
  }
}
