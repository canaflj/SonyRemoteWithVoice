import 'dart:typed_data';

/// RSA public key components as unsigned big-endian bytes (no leading zeros).
class RsaPublicKey {
  const RsaPublicKey({required this.modulus, required this.exponent});

  final Uint8List modulus;
  final Uint8List exponent;
}

class CertificateFormatException implements Exception {
  CertificateFormatException(this.message);

  final String message;

  @override
  String toString() => 'CertificateFormatException: $message';
}

/// Extracts the RSA public key from a DER-encoded X.509 certificate.
///
/// Only the structure needed for this is parsed:
/// Certificate → tbsCertificate → subjectPublicKeyInfo → RSAPublicKey.
/// Both the phone's and the TV's remote-service certificates are RSA.
RsaPublicKey rsaPublicKeyFromCertificate(Uint8List der) {
  final certificate = _Der(der).readSequence();
  final tbs = certificate.readSequence();
  if (tbs.peekTag() == _tagContextVersion) tbs.skip();
  tbs
    ..skip() // serialNumber
    ..skip() // signature AlgorithmIdentifier
    ..skip() // issuer
    ..skip() // validity
    ..skip(); // subject
  final spki = tbs.readSequence();
  final algorithm = spki.readSequence().readOid();
  if (!_listEquals(algorithm, _oidRsaEncryption)) {
    throw CertificateFormatException('certificate key is not RSA');
  }
  final bitString = spki.readElement(_tagBitString);
  if (bitString.isEmpty || bitString[0] != 0) {
    throw CertificateFormatException('unexpected unused bits in key');
  }
  final rsa = _Der(Uint8List.sublistView(bitString, 1)).readSequence();
  return RsaPublicKey(
    modulus: _stripLeadingZeros(rsa.readElement(_tagInteger)),
    exponent: _stripLeadingZeros(rsa.readElement(_tagInteger)),
  );
}

const int _tagInteger = 0x02;
const int _tagBitString = 0x03;
const int _tagOid = 0x06;
const int _tagSequence = 0x30;
const int _tagContextVersion = 0xa0;
// 1.2.840.113549.1.1.1
const List<int> _oidRsaEncryption = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01];

Uint8List _stripLeadingZeros(Uint8List bytes) {
  var start = 0;
  while (start < bytes.length - 1 && bytes[start] == 0) {
    start++;
  }
  return Uint8List.fromList(bytes.sublist(start));
}

bool _listEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class _Der {
  _Der(this._data);

  final Uint8List _data;
  int _pos = 0;

  int peekTag() {
    if (_pos >= _data.length) throw CertificateFormatException('unexpected end');
    return _data[_pos];
  }

  _Der readSequence() => _Der(readElement(_tagSequence));

  Uint8List readOid() => readElement(_tagOid);

  void skip() => _readAny();

  Uint8List readElement(int expectedTag) {
    final (tag, content) = _readAny();
    if (tag != expectedTag) {
      throw CertificateFormatException(
        'expected tag 0x${expectedTag.toRadixString(16)}, got 0x${tag.toRadixString(16)}',
      );
    }
    return content;
  }

  (int, Uint8List) _readAny() {
    final tag = peekTag();
    _pos++;
    final length = _readLength();
    if (_pos + length > _data.length) {
      throw CertificateFormatException('element overruns certificate');
    }
    final content = Uint8List.sublistView(_data, _pos, _pos + length);
    _pos += length;
    return (tag, content);
  }

  int _readLength() {
    if (_pos >= _data.length) throw CertificateFormatException('missing length');
    final first = _data[_pos++];
    if (first < 0x80) return first;
    final count = first & 0x7f;
    // Certificates are a few KB; 4 length bytes is far beyond any real value.
    if (count == 0 || count > 4) {
      throw CertificateFormatException('unsupported length encoding');
    }
    var length = 0;
    for (var i = 0; i < count; i++) {
      if (_pos >= _data.length) throw CertificateFormatException('truncated length');
      length = (length << 8) | _data[_pos++];
    }
    return length;
  }
}
