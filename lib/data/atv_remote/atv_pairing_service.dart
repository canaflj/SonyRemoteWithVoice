import 'dart:async';

import 'package:crypto/crypto.dart';

import '../../domain/entities/tv_device.dart';
import '../../domain/services.dart';
import '../../domain/tv_exception.dart';
import '../platform/secure_transport.dart';
import 'framed_channel.dart';
import 'pairing_secret.dart';
import 'proto/pairing_messages.dart';
import 'proto/proto_wire.dart';
import 'transport_errors.dart';
import 'x509_rsa.dart';

/// Pairing over the Android TV Remote "polo" protocol (TCP 6467).
///
/// Handshake: request → option → configuration (TV shows a 6-hex-character
/// code) → secret. The pairing port is reached without certificate pinning
/// because the TV is not known yet; the TV's key is authenticated instead by
/// the pairing secret, which hashes both public keys with the on-screen code.
class AtvPairingService implements TvPairingService {
  AtvPairingService({
    required this._transport,
    required this._identity,
    required this._clientName,
    this._clock = DateTime.now,
  });

  final SecureTransport _transport;
  final ClientIdentity _identity;
  final String _clientName;
  final DateTime Function() _clock;

  /// Identifies this client to the TV's remote service.
  static const String serviceName = 'atvremote';
  static const PairingEncoding encoding = PairingEncoding(
    PairingEncodingType.hexadecimal,
    pairingCodeLength,
  );
  static const Duration replyTimeout = Duration(seconds: 10);

  @override
  Future<PairingSession> beginPairing(TvEndpoint endpoint) async {
    final clientCert = await _identity.certificate();
    final SecureConnection connection;
    try {
      connection = await _transport.connect(host: endpoint.host, port: endpoint.pairingPort);
    } on TransportException catch (e) {
      throw _pairingTransportError(e);
    }
    final channel = FramedChannel(connection);
    try {
      final serverKey = rsaPublicKeyFromCertificate(connection.peerCertificate);
      final clientKey = rsaPublicKeyFromCertificate(clientCert);

      final ack = await _exchange(
        channel,
        OutboundPairingMessage.request(serviceName: serviceName, clientName: _clientName),
        PairingMessageKind.requestAck,
      );
      await _exchange(channel, OutboundPairingMessage.option(encoding), PairingMessageKind.option);
      await _exchange(
        channel,
        OutboundPairingMessage.configuration(encoding),
        PairingMessageKind.configurationAck,
      );
      return _AtvPairingSession(
        channel: channel,
        endpoint: endpoint,
        clientKey: clientKey,
        serverKey: serverKey,
        serverCertSha256: sha256.convert(connection.peerCertificate).toString(),
        tvName: ack.serverName,
        clock: _clock,
      );
    } catch (e) {
      await channel.close();
      throw _asTvException(e);
    }
  }
}

Future<InboundPairingMessage> _exchange(
  FramedChannel channel,
  OutboundPairingMessage message,
  PairingMessageKind expected,
) async {
  await channel.send(message);
  final reply = InboundPairingMessage.decode(await channel.receive(AtvPairingService.replyTimeout));
  if (reply.status == PairingStatus.badSecret) {
    throw const TvException(TvErrorKind.invalidCode);
  }
  if (reply.status != PairingStatus.ok) {
    throw TvException(TvErrorKind.pairingRejected, 'TV status ${reply.status.name}');
  }
  if (reply.kind != expected) {
    throw TvException(TvErrorKind.protocol, 'expected ${expected.name}, got ${reply.kind.name}');
  }
  return reply;
}

TvException _asTvException(Object e) => switch (e) {
  TvException() => e,
  TransportException() => _pairingTransportError(e),
  ProtoFormatException() ||
  CertificateFormatException() => TvException(TvErrorKind.protocol, e.toString()),
  _ => TvException(TvErrorKind.protocol, e.runtimeType.toString()),
};

/// On the pairing port the TV accepts any client certificate, so a TLS
/// failure here is a connection problem, never "not paired".
TvException _pairingTransportError(TransportException e) => e.error == TransportError.tlsRejected
    ? TvException(TvErrorKind.secureConnectionFailed, e.detail)
    : tvExceptionFromTransport(e);

class _AtvPairingSession implements PairingSession {
  _AtvPairingSession({
    required this.channel,
    required this.endpoint,
    required this.clientKey,
    required this.serverKey,
    required this.serverCertSha256,
    required this.tvName,
    required this.clock,
  });

  final FramedChannel channel;
  final TvEndpoint endpoint;
  final RsaPublicKey clientKey;
  final RsaPublicKey serverKey;
  final String serverCertSha256;
  final DateTime Function() clock;
  bool _closed = false;

  @override
  final String? tvName;

  @override
  Future<TvDevice> submitCode(String code) async {
    if (_closed) throw const TvException(TvErrorKind.cancelled);
    final result = derivePairingSecret(
      client: clientKey,
      server: serverKey,
      code: code.trim().toUpperCase(),
    );
    if (result.check != PairingCodeCheck.valid) {
      // Rejected locally: nothing was sent, so the TV keeps showing the code.
      throw const TvException(TvErrorKind.invalidCode);
    }
    try {
      await _exchange(
        channel,
        OutboundPairingMessage.secret(result.secret!),
        PairingMessageKind.secretAck,
      );
    } catch (e) {
      await cancel();
      throw _asTvException(e);
    }
    await cancel();
    final name = tvName?.isNotEmpty == true ? tvName! : endpoint.name;
    return TvDevice(
      name: name,
      host: endpoint.host,
      pairingPort: endpoint.pairingPort,
      remotePort: endpoint.remotePort,
      certificateSha256: serverCertSha256,
      pairedAt: clock(),
    );
  }

  @override
  Future<void> cancel() async {
    if (_closed) return;
    _closed = true;
    await channel.close();
  }
}
