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

  group('chatAttachmentContentType', () {
    test('maps every type the chat_attachments bucket allows', () {
      expect(chatAttachmentContentType('a.jpg'), 'image/jpeg');
      expect(chatAttachmentContentType('a.jpeg'), 'image/jpeg');
      expect(chatAttachmentContentType('b.PNG'), 'image/png');
      expect(chatAttachmentContentType('c.WebP'), 'image/webp');
      expect(chatAttachmentContentType('d.gif'), 'image/gif');
      expect(chatAttachmentContentType('e.mp4'), 'video/mp4');
      expect(chatAttachmentContentType('f.webm'), 'video/webm');
      expect(chatAttachmentContentType('g.mp3'), 'audio/mpeg');
      expect(chatAttachmentContentType('h.m4a'), 'audio/mp4');
      expect(chatAttachmentContentType('i.ogg'), 'audio/ogg');
      expect(chatAttachmentContentType('j.pdf'), 'application/pdf');
      expect(chatAttachmentContentType('k.TXT'), 'text/plain');
    });

    test('never returns application/octet-stream', () {
      // R4-04: storage answers 415 for octet-stream, so the detector must
      // refuse the file instead of producing that type.
      expect(
        chatAttachmentContentType('a.txt'),
        isNot('application/octet-stream'),
      );
      expect(
        chatAttachmentContentType('a.pdf'),
        isNot('application/octet-stream'),
      );
      expect(chatAttachmentContentType('a.zip'), isNull);
      expect(chatAttachmentContentType('a.docx'), isNull);
      expect(chatAttachmentContentType('a.heic'), isNull);
      expect(chatAttachmentContentType('a.exe'), isNull);
      expect(chatAttachmentContentType('noext'), isNull);
      expect(chatAttachmentContentType('a.pdf.exe'), isNull);
    });
  });
}
