import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/auth/data/rsa_oaep.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';

// Public key generated with Python cryptography (RSA-2048). The same OAEP
// scheme (SHA-256 main digest, SHA-1 MGF1) was decrypted with the matching
// private key in Python when this test was written.
const _spki =
    'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAwT3r9n53HIqdtQpq5Qx4N+5giCvBqbUH3Ex03CenssXW8ly7dDNVHxhJZEhCiCcfx+zUi+/WdniqFrNFLPm7uDHk2uwPgG9dfJ6CL2DhZCJFURjiKE46jOUZ4IsO6FHcIlYQNuntsi4pGm6kqCe75V4orfsZmpswnDkw0Q+WrVdWYxzJxgrl0iHAL0Cty4txpIwfY9Nwnnv3QmfQSoBib10Dwb0ML3u1kKAGgO75VenV7UYd1WFlwCyoUETL2/k2Itx4SvNdqCKTiOOFhz0ulkubZ+itg9eg8ipR9AmSGYH50pcxuCGeJOcqUAuKBzGpptgh38I04sa3ripq6JgebQIDAQAB';

void main() {
  test('parses an SPKI public key and encrypts to a 256 byte block', () {
    final key = RsaPublicKey.fromSpki(base64.decode(_spki));
    expect(key.byteLength, 256);
    final ct = rsaOaepEncrypt(key, Uint8List.fromList(utf8.encode('abc123')));
    expect(ct.length, 256);
    final ct2 = rsaOaepEncrypt(key, Uint8List.fromList(utf8.encode('abc123')));
    expect(base64.encode(ct), isNot(base64.encode(ct2))); // random seed
  });

  test('rejects an over long message', () {
    final key = RsaPublicKey.fromSpki(base64.decode(_spki));
    expect(
      () => rsaOaepEncrypt(key, Uint8List(200)),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('saved account json round trip never carries a token', () {
    const a = SavedLoginAccount(userId: 'u1', label: 'elmasry');
    final j = a.toJson();
    expect(j.keys.toSet(), {'id', 'label', 'needsSignIn'});
    expect(SavedLoginAccount.fromJson(j)!.initial, 'e');
  });
}
