import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/customer/id_verification/data/id_verification_repository.dart';

/// The upload must always send an explicit contentType: uploadBinary
/// otherwise defaults to application/octet-stream, which the
/// identity-documents bucket refuses. Only jpeg/png/webp/pdf are accepted.
void main() {
  group('IdVerificationRepository.idCardContentType', () {
    test('maps the allowed extensions to their MIME types', () {
      expect(IdVerificationRepository.idCardContentType('a.jpg'), 'image/jpeg');
      expect(
        IdVerificationRepository.idCardContentType('a.jpeg'),
        'image/jpeg',
      );
      expect(IdVerificationRepository.idCardContentType('a.png'), 'image/png');
      expect(
        IdVerificationRepository.idCardContentType('a.webp'),
        'image/webp',
      );
      expect(
        IdVerificationRepository.idCardContentType('a.pdf'),
        'application/pdf',
      );
    });

    test('is case-insensitive on the extension', () {
      expect(
        IdVerificationRepository.idCardContentType('photo.JPG'),
        'image/jpeg',
      );
      expect(
        IdVerificationRepository.idCardContentType('scan.PnG'),
        'image/png',
      );
      expect(
        IdVerificationRepository.idCardContentType('ID.PDF'),
        'application/pdf',
      );
    });

    test('rejects unsupported and missing extensions', () {
      expect(IdVerificationRepository.idCardContentType('a.gif'), isNull);
      expect(IdVerificationRepository.idCardContentType('a.heic'), isNull);
      expect(IdVerificationRepository.idCardContentType('a.txt'), isNull);
      expect(IdVerificationRepository.idCardContentType('a.jpg.exe'), isNull);
      expect(IdVerificationRepository.idCardContentType('noext'), isNull);
      expect(IdVerificationRepository.idCardContentType(''), isNull);
    });
  });
}
