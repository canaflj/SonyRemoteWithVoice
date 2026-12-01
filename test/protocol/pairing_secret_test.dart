import 'dart:typed_data';

import 'package:bravia_remote/data/atv_remote/pairing_secret.dart';
import 'package:bravia_remote/data/atv_remote/x509_rsa.dart';
import 'package:bravia_remote/data/mock/mock_certificates.dart';
import 'package:flutter_test/flutter_test.dart';

String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final client = rsaPublicKeyFromCertificate(mockClientCertificate);
  final server = rsaPublicKeyFromCertificate(mockServerCertificate);

  test('extracts RSA-2048 modulus and exponent from DER certificates', () {
    expect(client.modulus.length, 256);
    expect(hex(client.modulus).substring(0, 22), 'c32c8bbeae00ee79ab6d15');
    expect(hex(server.modulus).substring(0, 22), 'f3e7e2ae8e42573cc05ad5');
    expect(client.exponent, [0x01, 0x00, 0x01]);
  });

  test('rejects data that is not a certificate', () {
    expect(
      () => rsaPublicKeyFromCertificate(Uint8List.fromList([0x30, 0x03, 0x02, 0x01, 0x00])),
      throwsA(isA<CertificateFormatException>()),
    );
  });

  // Test vector computed independently with Python hashlib over the
  // openssl-reported moduli: SHA-256(cM ‖ 010001 ‖ sM ‖ 010001 ‖ BEEF).
  const vectorCode = '40BEEF';
  const vectorSecret = '4001ccc4870417e4cbfb69136a5707e9777888277dab70a201110af2240f5145';

  test('derives the pairing secret matching an independent implementation', () {
    final result = derivePairingSecret(client: client, server: server, code: vectorCode);
    expect(result.check, PairingCodeCheck.valid);
    expect(hex(result.secret!), vectorSecret);
  });

  test('accepts lowercase codes', () {
    final result = derivePairingSecret(client: client, server: server, code: '40beef');
    expect(result.check, PairingCodeCheck.valid);
  });

  test('detects a mistyped code via the check byte', () {
    final result = derivePairingSecret(client: client, server: server, code: '41BEEF');
    expect(result.check, PairingCodeCheck.mismatch);
    expect(result.secret, isNull);
  });

  test('rejects malformed codes', () {
    for (final code in ['', '12345', '1234567', '12345G', '12 345']) {
      expect(
        derivePairingSecret(client: client, server: server, code: code).check,
        PairingCodeCheck.malformed,
        reason: code,
      );
    }
  });

  test('swapping keys (a man-in-the-middle) changes the code', () {
    final mitm = derivePairingSecret(client: client, server: client, code: vectorCode);
    expect(mitm.check, isNot(PairingCodeCheck.valid));
  });

  test('mock TV code generation agrees with derivation', () {
    expect(pairingCodeForNonce(client: client, server: server, nonce: [0xbe, 0xef]), vectorCode);
  });
}
