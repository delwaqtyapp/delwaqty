import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import "package:delwaqty/features/_shared/auth/data/rsa_oaep.dart";

void main() {
  final key = RsaPublicKey.fromSpki(
    base64.decode(File('/tmp/oaep_pub.b64').readAsStringSync()),
  );
  final ct = rsaOaepEncrypt(
    key,
    Uint8List.fromList(utf8.encode('refresh-token-abc123XYZ')),
  );
  File('/tmp/oaep_ct.b64').writeAsStringSync(base64.encode(ct));
}
