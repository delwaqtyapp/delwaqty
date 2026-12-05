import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/provider/merchant/data/shop_discount_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ShopDiscountApi', () {
    test('current returns null when no discount is set', () async {
      final api = ShopDiscountApi(
        call: (_, _) async => {'ok': true, 'discount_percent': null},
      );
      expect(await api.currentDiscountPercent(), isNull);
    });

    test('current returns the set percent', () async {
      final api = ShopDiscountApi(
        call: (_, _) async => {'ok': true, 'discount_percent': 15},
      );
      expect(await api.currentDiscountPercent(), 15.0);
    });

    test('set sends the percent and returns the stored value', () async {
      String? called;
      Map<String, dynamic>? params;
      final api = ShopDiscountApi(
        call: (name, p) async {
          called = name;
          params = p;
          return {'ok': true, 'discount_percent': 25};
        },
      );
      expect(await api.setDiscountPercent(25), 25.0);
      expect(called, 'set_my_shop_discount');
      expect(params, {'p_discount_percent': 25});
    });

    test('clear sends null', () async {
      Map<String, dynamic>? params;
      final api = ShopDiscountApi(
        call: (_, p) async {
          params = p;
          return {'ok': true, 'discount_percent': null};
        },
      );
      await api.clearDiscount();
      expect(params, {'p_discount_percent': null});
    });

    test('non-ok response throws the server code', () async {
      final api = ShopDiscountApi(
        call: (_, _) async => {'ok': false, 'code': 'FORBIDDEN'},
      );
      expect(
        api.currentDiscountPercent(),
        throwsA(
          isA<StateError>().having((e) => e.message, 'code', 'FORBIDDEN'),
        ),
      );
    });

    test('set rejects out-of-range percents client-side', () async {
      final api = ShopDiscountApi(
        call: (_, _) async => {'ok': true, 'discount_percent': 1},
      );
      expect(api.setDiscountPercent(0), throwsArgumentError);
      expect(api.setDiscountPercent(101), throwsArgumentError);
    });
  });

  group('formatDiscountPercent', () {
    test('trims trailing zeros', () {
      expect(formatDiscountPercent(15), '15');
      expect(formatDiscountPercent(7.5), '7.5');
      expect(formatDiscountPercent(12.25), '12.25');
      expect(formatDiscountPercent(0), '0');
    });
  });
}
