import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_api.dart';

void main() {
  test('only bounded image formats reach upload', () {
    expect(proofImageExtension(Uint8List.fromList([255, 216, 255, 0])), 'jpg');
    expect(
      proofImageExtension(
        Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
      ),
      'png',
    );
    expect(
      () => proofImageExtension(Uint8List(0)),
      throwsA(isA<DeliveryProofException>()),
    );
    expect(
      () => proofImageExtension(Uint8List(10485761)),
      throwsA(isA<DeliveryProofException>()),
    );
    expect(
      () => proofImageExtension(Uint8List.fromList([60, 104, 116, 109, 108])),
      throwsA(isA<DeliveryProofException>()),
    );
  });
  test('admin read model never needs or stores a handoff code', () {
    final p = DeliveryProof.fromJson({
      'proof_method': 'photo_no_code',
      'no_code_reason': 'Fixture reason',
      'photo_path': 'ride/user/fixture.jpg',
      'delivered_at': '2026-11-30T12:00:00Z',
    });
    expect(p.method, 'photo_no_code');
    expect(p.photoPath, 'ride/user/fixture.jpg');
    expect(p.codeVerifiedAt, isNull);
  });
}
