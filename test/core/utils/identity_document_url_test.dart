import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/utils/identity_document_url.dart';

void main() {
  group('resolveIdentityDocumentValue', () {
    test('passes legacy http URLs through untouched', () async {
      const url = 'http://example.com/x.jpg';
      final result = await resolveIdentityDocumentValue(
        url,
        (_, _) => throw StateError('must not sign a URL'),
      );
      expect(result, url);
    });

    test('passes legacy https URLs through untouched', () async {
      const url =
          'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/u/documents/id.jpg';
      final result = await resolveIdentityDocumentValue(
        url,
        (_, _) => throw StateError('must not sign a URL'),
      );
      expect(result, url);
    });

    test('signs a storage path with the 300 second viewer lifetime', () async {
      final signed = await resolveIdentityDocumentValue(
        'uid-1/documents/id_card.jpg',
        (path, expiresInSeconds) =>
            Future.value('signed:$path?expiresIn=$expiresInSeconds'),
      );
      expect(signed, 'signed:uid-1/documents/id_card.jpg?expiresIn=300');
      expect(identityDocumentSignedUrlSeconds, 300);
    });
  });
}
