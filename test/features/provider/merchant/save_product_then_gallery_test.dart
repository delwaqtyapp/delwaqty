import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/provider/merchant/domain/product_images_logic.dart';

void main() {
  test(
    'create succeeds, the gallery throws: the count was announced',
    () async {
      final calls = <String>[];
      await expectLater(
        saveProductThenGallery(
          wasEditing: false,
          write: () async => calls.add('write'),
          onCreated: () => calls.add('created'),
          writeGallery: () async {
            calls.add('gallery');
            throw StateError('upload failed');
          },
        ),
        throwsStateError,
      );
      expect(calls, ['write', 'created', 'gallery']);
    },
  );

  test('the write itself failing announces nothing', () async {
    final calls = <String>[];
    await expectLater(
      saveProductThenGallery(
        wasEditing: false,
        write: () async => throw StateError('insert failed'),
        onCreated: () => calls.add('created'),
        writeGallery: () async => calls.add('gallery'),
      ),
      throwsStateError,
    );
    expect(calls, isEmpty);
  });

  test('an edit never announces a count change', () async {
    final calls = <String>[];
    await saveProductThenGallery(
      wasEditing: true,
      write: () async => calls.add('write'),
      onCreated: () => calls.add('created'),
      writeGallery: () async => calls.add('gallery'),
    );
    expect(calls, ['write', 'gallery']);
  });
}
