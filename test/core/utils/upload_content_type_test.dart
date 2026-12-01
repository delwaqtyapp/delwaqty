import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/utils/upload_content_type.dart';

void main() {
  group('uploadContentType', () {
    test('maps the image extensions, case-insensitively', () {
      expect(uploadContentType('a.jpg'), 'image/jpeg');
      expect(uploadContentType('a.jpeg'), 'image/jpeg');
      expect(uploadContentType('b.PNG'), 'image/png');
      expect(uploadContentType('c.WebP'), 'image/webp');
    });

    test('rejects non-images by default', () {
      expect(uploadContentType('a.pdf'), isNull);
      expect(uploadContentType('a.gif'), isNull);
      expect(uploadContentType('a.heic'), isNull);
      expect(uploadContentType('a.txt'), isNull);
      expect(uploadContentType('noext'), isNull);
      expect(uploadContentType('a.jpg.exe'), isNull);
    });

    test('maps pdf only when allowPdf is set', () {
      expect(uploadContentType('a.pdf', allowPdf: true), 'application/pdf');
      expect(uploadContentType('a.PDF', allowPdf: true), 'application/pdf');
    });
  });
}
