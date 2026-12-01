/// A network endpoint where a TV's remote service can be reached.
class TvEndpoint {
  const TvEndpoint({
    required this.name,
    required this.host,
    this.pairingPort = defaultPairingPort,
    this.remotePort = defaultRemotePort,
  });

  /// Android TV Remote Service v2 well-known ports. Discovery reports the
  /// remote port; pairing is conventionally remote port + 1.
  static const int defaultRemotePort = 6466;
  static const int defaultPairingPort = 6467;

  final String name;
  final String host;
  final int pairingPort;
  final int remotePort;
}

/// A TV this phone has paired with.
///
/// [certificateSha256] is the SHA-256 of the TV's TLS certificate, captured
/// during the authenticated pairing handshake. It is the TV's identity: the
/// host may change (DHCP) but the certificate does not, so it doubles as [id].
class TvDevice {
  const TvDevice({
    required this.name,
    required this.host,
    required this.pairingPort,
    required this.remotePort,
    required this.certificateSha256,
    required this.pairedAt,
    this.lastConnectedAt,
  });

  final String name;
  final String host;
  final int pairingPort;
  final int remotePort;
  final String certificateSha256;
  final DateTime pairedAt;
  final DateTime? lastConnectedAt;

  String get id => certificateSha256;

  TvEndpoint get endpoint =>
      TvEndpoint(name: name, host: host, pairingPort: pairingPort, remotePort: remotePort);

  TvDevice copyWith({String? host, String? name, DateTime? lastConnectedAt}) => TvDevice(
    name: name ?? this.name,
    host: host ?? this.host,
    pairingPort: pairingPort,
    remotePort: remotePort,
    certificateSha256: certificateSha256,
    pairedAt: pairedAt,
    lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
  );
}
