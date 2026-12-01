import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'x509_rsa.dart';

/// The TV displays 6 hexadecimal characters during pairing.
const int pairingCodeLength = 6;

final RegExp _hexCode = RegExp(r'^[0-9A-Fa-f]{6}$');

bool isWellFormedPairingCode(String code) => _hexCode.hasMatch(code);

enum PairingCodeCheck { valid, malformed, mismatch }

/// Result of deriving the pairing secret from the code on the TV screen.
class PairingSecretResult {
  const PairingSecretResult._(this.check, this.secret);

  final PairingCodeCheck check;

  /// SHA-256 digest to send as `pairing_secret`; only set when [check] is
  /// [PairingCodeCheck.valid].
  final Uint8List? secret;
}

/// Derives the pairing secret.
///
/// secret = SHA-256(clientModulus ‖ clientExponent ‖ serverModulus ‖
///                  serverExponent ‖ codeBytes[1..2])
///
/// The first byte of the code is a check byte that must equal secret[0]. This
/// lets the client reject a mistyped code locally, and binds the pairing to
/// both TLS keys: a man-in-the-middle presenting a different server key
/// produces a secret the real TV rejects.
PairingSecretResult derivePairingSecret({
  required RsaPublicKey client,
  required RsaPublicKey server,
  required String code,
}) {
  if (!isWellFormedPairingCode(code)) {
    return const PairingSecretResult._(PairingCodeCheck.malformed, null);
  }
  final codeBytes = _hexToBytes(code);
  final input = BytesBuilder(copy: false)
    ..add(client.modulus)
    ..add(client.exponent)
    ..add(server.modulus)
    ..add(server.exponent)
    ..add(codeBytes.sublist(1));
  final digest = Uint8List.fromList(sha256.convert(input.takeBytes()).bytes);
  if (digest[0] != codeBytes[0]) {
    return const PairingSecretResult._(PairingCodeCheck.mismatch, null);
  }
  return PairingSecretResult._(PairingCodeCheck.valid, digest);
}

/// Computes the code a TV would show for the 2 random [nonce] bytes.
/// Used by the mock TV; real TVs generate this themselves.
String pairingCodeForNonce({
  required RsaPublicKey client,
  required RsaPublicKey server,
  required List<int> nonce,
}) {
  final input = BytesBuilder(copy: false)
    ..add(client.modulus)
    ..add(client.exponent)
    ..add(server.modulus)
    ..add(server.exponent)
    ..add(nonce);
  final check = sha256.convert(input.takeBytes()).bytes[0];
  return [check, ...nonce].map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
}

Uint8List _hexToBytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
]);
