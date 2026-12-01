import 'dart:typed_data';

/// A mutually-authenticated TLS connection to a TV.
abstract interface class SecureConnection {
  /// DER-encoded certificate the TV presented.
  Uint8List get peerCertificate;

  /// Bytes received, in arbitrary chunks. Completes when the TV closes the
  /// connection and emits a [TransportException] if it fails.
  Stream<Uint8List> get input;

  Future<void> write(Uint8List data);
  Future<void> close();
}

enum TransportError {
  unreachable,
  timeout,

  /// The TLS handshake failed: on the remote port this means the TV rejected
  /// the client certificate (not paired).
  tlsRejected,

  /// The server certificate did not match the pinned fingerprint.
  certificateMismatch,
  closed,
  io,
}

class TransportException implements Exception {
  const TransportException(this.error, [this.detail]);

  final TransportError error;
  final String? detail;

  @override
  String toString() => 'TransportException(${error.name}${detail == null ? '' : ': $detail'})';
}

/// Opens TLS connections that present this phone's client certificate.
abstract interface class SecureTransport {
  /// When [pinnedSha256] is given, the connection fails with
  /// [TransportError.certificateMismatch] unless the server certificate's
  /// SHA-256 matches, before any application data is exchanged.
  Future<SecureConnection> connect({
    required String host,
    required int port,
    Uint8List? pinnedSha256,
    Duration timeout = const Duration(seconds: 6),
  });
}

/// The phone's long-lived client identity (RSA key + self-signed cert).
///
/// The private key never leaves the platform keystore; only the public
/// certificate is exposed so the pairing secret can be computed.
abstract interface class ClientIdentity {
  /// DER certificate, generating the key pair on first use.
  Future<Uint8List> certificate();

  /// Destroys the key pair. Every paired TV must be paired again.
  Future<void> reset();
}
