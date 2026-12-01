enum TvErrorKind {
  /// Nothing answered at the address (TV off, wrong IP, different network).
  unreachable,
  timeout,

  /// TLS handshake refused: the TV does not (or no longer) trust this phone.
  notPaired,

  /// The TV's certificate differs from the one recorded at pairing.
  identityMismatch,

  /// The code typed does not match the one on the TV.
  invalidCode,

  /// The TV ended pairing (cancelled on screen or rejected the request).
  pairingRejected,

  /// The encrypted connection could not be set up (on the pairing port this
  /// is not a pairing rejection).
  secureConnectionFailed,

  /// The TV sent something this app does not understand.
  protocol,
  notConnected,

  /// Text was sent while no text field on the TV had focus.
  noTextField,
  cancelled,
}

class TvException implements Exception {
  const TvException(this.kind, [this.detail]);

  final TvErrorKind kind;

  /// Diagnostic detail. Never contains codes, secrets or key material.
  final String? detail;

  @override
  String toString() => 'TvException(${kind.name}${detail == null ? '' : ': $detail'})';
}
