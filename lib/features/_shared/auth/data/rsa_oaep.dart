import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// RSA public key (modulus n, exponent e) parsed from a DER
/// SubjectPublicKeyInfo, as exported by the Android Keystore key.
class RsaPublicKey {
  const RsaPublicKey(this.n, this.e);
  final BigInt n;
  final BigInt e;

  int get byteLength => (n.bitLength + 7) ~/ 8;

  /// Parses base64 or raw DER SubjectPublicKeyInfo.
  static RsaPublicKey fromSpki(Uint8List der) {
    final spki = _Der(der).read(0x30);
    final seq = _Der(spki);
    seq.read(0x30); // AlgorithmIdentifier
    final bits = seq.read(0x03); // BIT STRING
    final rsa = _Der(Uint8List.sublistView(bits, 1)); // skip unused-bits byte
    final inner = _Der(rsa.read(0x30));
    final n = _bigInt(inner.read(0x02));
    final e = _bigInt(inner.read(0x02));
    return RsaPublicKey(n, e);
  }
}

BigInt _bigInt(Uint8List b) {
  var r = BigInt.zero;
  for (final x in b) {
    r = (r << 8) | BigInt.from(x);
  }
  return r;
}

class _Der {
  _Der(this._b);
  final Uint8List _b;
  int _p = 0;

  Uint8List read(int tag) {
    if (_p >= _b.length || _b[_p] != tag) {
      throw const FormatException('bad DER');
    }
    _p++;
    var len = _b[_p++];
    if (len & 0x80 != 0) {
      final n = len & 0x7f;
      len = 0;
      for (var i = 0; i < n; i++) {
        len = (len << 8) | _b[_p++];
      }
    }
    final out = Uint8List.sublistView(_b, _p, _p + len);
    _p += len;
    return out;
  }
}

Uint8List _mgf1Sha1(Uint8List seed, int length) {
  final out = BytesBuilder();
  var counter = 0;
  while (out.length < length) {
    final c = Uint8List(4)
      ..buffer.asByteData().setUint32(0, counter++, Endian.big);
    out.add(sha1.convert([...seed, ...c]).bytes);
  }
  return Uint8List.fromList(out.toBytes().sublist(0, length));
}

/// RSA-OAEP encryption as the Android Keystore decrypts it: SHA-256 as the
/// main digest, SHA-1 as the MGF1 digest, empty label. [random] is injectable
/// for tests only.
Uint8List rsaOaepEncrypt(
  RsaPublicKey key,
  Uint8List message, {
  Random? random,
}) {
  const hLen = 32;
  final k = key.byteLength;
  if (message.length > k - 2 * hLen - 2) {
    throw ArgumentError('message too long');
  }
  final rnd = random ?? Random.secure();
  final lHash = Uint8List.fromList(sha256.convert(const <int>[]).bytes);
  final ps = Uint8List(k - message.length - 2 * hLen - 2);
  final db = Uint8List.fromList([...lHash, ...ps, 0x01, ...message]);
  final seed = Uint8List.fromList(List.generate(hLen, (_) => rnd.nextInt(256)));
  final dbMask = _mgf1Sha1(seed, k - hLen - 1);
  final maskedDb = Uint8List(db.length);
  for (var i = 0; i < db.length; i++) {
    maskedDb[i] = db[i] ^ dbMask[i];
  }
  final seedMask = _mgf1Sha1(maskedDb, hLen);
  final maskedSeed = Uint8List(hLen);
  for (var i = 0; i < hLen; i++) {
    maskedSeed[i] = seed[i] ^ seedMask[i];
  }
  final em = Uint8List.fromList([0x00, ...maskedSeed, ...maskedDb]);
  final c = _bigInt(em).modPow(key.e, key.n);
  final out = Uint8List(k);
  var v = c;
  for (var i = k - 1; i >= 0; i--) {
    out[i] = (v & BigInt.from(0xff)).toInt();
    v = v >> 8;
  }
  return out;
}
