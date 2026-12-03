import 'package:delwaqty/data/datasources/remote/supabase_product_images_data_source.dart';
import 'package:delwaqty/features/provider/merchant/domain/product_images_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('reorderImages', () {
    test('moves an image forward and backward', () {
      expect(reorderImages(['a', 'b', 'c'], 0, 2), ['b', 'c', 'a']);
      expect(reorderImages(['a', 'b', 'c'], 2, 0), ['c', 'a', 'b']);
    });
    test('same or out-of-range index leaves the order alone', () {
      expect(reorderImages(['a', 'b'], 1, 1), ['a', 'b']);
      expect(reorderImages(['a', 'b'], 5, 0), ['a', 'b']);
      expect(reorderImages(['a', 'b'], 0, -1), ['a', 'b']);
    });
    test('does not mutate its input', () {
      final src = ['a', 'b', 'c'];
      reorderImages(src, 0, 2);
      expect(src, ['a', 'b', 'c']);
    });
  });

  group('removeImageAt', () {
    test('removing the first makes the next one the main image', () {
      expect(removeImageAt(['a', 'b', 'c'], 0).first, 'b');
    });
    test('out of range is a no-op', () {
      expect(removeImageAt(['a'], 3), ['a']);
    });
  });

  group('appendImages', () {
    test('drops blanks and duplicates', () {
      expect(appendImages(['a'], ['a', ' ', 'b'], 8), ['a', 'b']);
    });
    test('never exceeds the max', () {
      final out = appendImages(['1', '2', '3'], ['4', '5', '6'], 5);
      expect(out, ['1', '2', '3', '4', '5']);
    });
    test('the app cap matches the database cap of 8', () {
      expect(maxProductImages, 8);
    });
  });

  group('urlsFromRows', () {
    test('orders by sort_order and skips empty urls', () {
      final rows = [
        {'url': 'c', 'sort_order': 2},
        {'url': 'a', 'sort_order': 0},
        {'url': '', 'sort_order': 1},
        {'url': 'b', 'sort_order': 1},
      ];
      expect(urlsFromRows(rows), ['a', 'b', 'c']);
    });
  });

  group('galleryEditable', () {
    test('a new product is always editable', () {
      expect(galleryEditable(editing: false, loaded: false), isTrue);
    });

    test('an existing product needs a successful read first', () {
      expect(galleryEditable(editing: true, loaded: false), isFalse);
      expect(galleryEditable(editing: true, loaded: true), isTrue);
    });
  });

  group('shouldWriteGallery', () {
    test('writes when the merchant edited the gallery', () {
      expect(
        shouldWriteGallery(dirty: true, loaded: false, images: const []),
        isTrue,
      );
      expect(
        shouldWriteGallery(dirty: true, loaded: true, images: const ['a']),
        isTrue,
      );
    });

    test('writes an unedited gallery only when it was read first', () {
      expect(
        shouldWriteGallery(dirty: false, loaded: true, images: const ['a']),
        isTrue,
      );
      // Nothing read, nothing edited: an empty write would wipe the gallery.
      expect(
        shouldWriteGallery(dirty: false, loaded: false, images: const []),
        isFalse,
      );
    });

    test('never writes from a failed read, even with a placeholder image', () {
      // The form falls back to the single image_url when fetchMine throws; a
      // write from that state would replace the saved gallery with one image.
      expect(
        shouldWriteGallery(dirty: false, loaded: false, images: const ['a']),
        isFalse,
      );
    });
  });

  test('newProductId is a valid v4 uuid and unique', () {
    final re = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    final a = newProductId();
    final b = newProductId();
    expect(re.hasMatch(a), isTrue);
    expect(a, isNot(b));
  });
}
