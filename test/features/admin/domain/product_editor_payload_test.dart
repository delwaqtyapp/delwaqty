import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/domain/product_editor_payload.dart';

/// The stock field is the only reason this payload is a function instead of an
/// inline map. `admin_upsert_product` wrote `COALESCE(p_stock_quantity, 0)` and
/// defaulted the argument to 0, so a caller that sent nothing zeroed the
/// product's stock, and since 983 that zeroing is recorded as a count
/// adjustment. These tests pin the two cases that mattered: an untouched field
/// must send nothing, and a deliberate 0 must still send 0.
void main() {
  group('adminProductStockToSend', () {
    test('a new product always sends a number, and a blank box means zero', () {
      expect(
        adminProductStockToSend(
          stockText: '',
          originalStock: null,
          isNew: true,
        ),
        0,
      );
      expect(
        adminProductStockToSend(
          stockText: '7',
          originalStock: null,
          isNew: true,
        ),
        7,
      );
    });

    test('an untouched field sends nothing', () {
      expect(
        adminProductStockToSend(stockText: '5', originalStock: 5, isNew: false),
        isNull,
      );
      // Whitespace around the same value is still the same value.
      expect(
        adminProductStockToSend(
          stockText: ' 5 ',
          originalStock: 5,
          isNew: false,
        ),
        isNull,
      );
    });

    test('an untouched NULL stock sends nothing', () {
      // The live defect: a NULL stock is an untracked product. The field opens
      // empty, and a rename that sends 0 there is not a no-op - 986 turns a 0
      // written over NULL into an opening batch, so the rename would start
      // tracking the product at zero. Nothing typed, nothing sent.
      expect(
        adminProductStockToSend(
          stockText: '',
          originalStock: null,
          isNew: false,
        ),
        isNull,
      );
    });

    test('starting to track an untracked product sends the number typed', () {
      expect(
        adminProductStockToSend(
          stockText: '4',
          originalStock: null,
          isNew: false,
        ),
        4,
      );
    });

    test('a deliberate zero still sends zero', () {
      expect(
        adminProductStockToSend(stockText: '0', originalStock: 5, isNew: false),
        0,
      );
    });

    test('a changed value sends the new number', () {
      expect(
        adminProductStockToSend(
          stockText: '12',
          originalStock: 5,
          isNew: false,
        ),
        12,
      );
    });

    test('clearing the box on an existing product sends zero', () {
      expect(
        adminProductStockToSend(stockText: '', originalStock: 5, isNew: false),
        0,
      );
    });
  });

  group('buildAdminProductPayload', () {
    test('a rename of an untouched product carries no stock key', () {
      final payload = buildAdminProductPayload(
        id: 'p1',
        merchantId: 'm1',
        name: 'Renamed',
        price: 12.5,
        isAvailable: true,
        stockText: '5',
        originalStock: 5,
      );
      expect(payload.containsKey('stock_quantity'), isFalse);
      expect(payload['id'], 'p1');
      expect(payload['merchant_id'], 'm1');
      expect(payload['name'], 'Renamed');
      expect(payload['price'], 12.5);
    });

    test('a new product carries the stock key', () {
      final payload = buildAdminProductPayload(
        merchantId: 'm1',
        name: 'New',
        price: 1,
        isAvailable: false,
        stockText: '3',
        originalStock: null,
      );
      expect(payload['stock_quantity'], 3);
      expect(payload.containsKey('id'), isFalse);
    });

    test('a deliberate zero survives into the payload', () {
      final payload = buildAdminProductPayload(
        id: 'p1',
        merchantId: 'm1',
        name: 'Sold out',
        price: 1,
        isAvailable: true,
        stockText: '0',
        originalStock: 9,
      );
      expect(payload['stock_quantity'], 0);
    });
  });
  group('adminProductStockError', () {
    test('accepts what the integer column accepts', () {
      expect(adminProductStockError(''), isNull);
      expect(adminProductStockError('0'), isNull);
      expect(adminProductStockError('12'), isNull);
      expect(adminProductStockError('2147483647'), isNull);
      // A whole number written with a zero fraction is still a whole number.
      expect(adminProductStockError('2.000'), isNull);
    });

    test('refuses a fraction, because the column is integer', () {
      expect(adminProductStockError('2.5'), 'not_whole');
      expect(adminProductStockError('1.5'), 'not_whole');
      expect(adminProductStockError('1.2345'), 'not_whole');
      expect(adminProductStockError('0.001'), 'not_whole');
    });

    test('refuses what is not a number', () {
      expect(adminProductStockError('abc'), 'not_a_number');
      expect(adminProductStockError('1,5'), 'not_a_number');
      expect(adminProductStockError('-1'), 'not_a_number');
      expect(adminProductStockError('1e3'), 'not_a_number');
    });

    test('refuses more than int4 can hold', () {
      expect(adminProductStockError('2147483648'), 'too_large');
      expect(adminProductStockError('1000000000'), isNull);
    });
  });

  group('a stock value', () {
    test('is sent as an integer when it is whole', () {
      expect(
        adminProductStockToSend(stockText: '7', originalStock: 1, isNew: false),
        7,
      );
      expect(
        adminProductStockToSend(
          stockText: '7.000',
          originalStock: 1,
          isNew: false,
        ),
        7,
      );
    });

    test('a fraction sends nothing rather than a rounded number', () {
      expect(
        adminProductStockToSend(
          stockText: '2.5',
          originalStock: 1,
          isNew: false,
        ),
        isNull,
      );
      expect(
        adminProductStockToSend(
          stockText: '2.5',
          originalStock: null,
          isNew: true,
        ),
        isNull,
      );
    });

    test('unusable text sends nothing rather than zero', () {
      expect(
        adminProductStockToSend(
          stockText: 'abc',
          originalStock: 1,
          isNew: false,
        ),
        isNull,
      );
    });
  });

  group('adminProductStockUnchanged', () {
    test('an untouched box counts as unchanged, a retyped value does not', () {
      expect(
        adminProductStockUnchanged(
          stockText: '1000000000',
          originalStock: 1000000000,
          isNew: false,
        ),
        isTrue,
      );
      expect(
        adminProductStockUnchanged(
          stockText: '5',
          originalStock: 5,
          isNew: false,
        ),
        isTrue,
      );
      expect(
        adminProductStockUnchanged(
          stockText: '6',
          originalStock: 5,
          isNew: false,
        ),
        isFalse,
      );
      // A new product has nothing to be unchanged from.
      expect(
        adminProductStockUnchanged(
          stockText: '',
          originalStock: null,
          isNew: true,
        ),
        isFalse,
      );
    });
  });
}
