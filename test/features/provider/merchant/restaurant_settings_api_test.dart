import 'package:delwaqty/features/provider/merchant/data/restaurant_settings_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('autoAcceptOrders reads the flag from the RPC', () async {
    final api = RestaurantSettingsApi(
      call: (name, params) async {
        expect(name, 'get_my_restaurant_settings');
        return {'ok': true, 'auto_accept_orders': true};
      },
    );
    expect(await api.autoAcceptOrders(), isTrue);
  });

  test('autoAcceptOrders defaults to false when the flag is missing', () async {
    final api = RestaurantSettingsApi(
      call: (name, params) async => {'ok': true},
    );
    expect(await api.autoAcceptOrders(), isFalse);
  });

  test(
    'setAutoAcceptOrders sends the value and reads back the saved one',
    () async {
      String? seenName;
      Map<String, dynamic>? seenParams;
      final api = RestaurantSettingsApi(
        call: (name, params) async {
          seenName = name;
          seenParams = params;
          return {'ok': true, 'auto_accept_orders': false};
        },
      );
      expect(await api.setAutoAcceptOrders(true), isFalse);
      expect(seenName, 'set_my_restaurant_settings');
      expect(seenParams, {'p_auto_accept_orders': true});
    },
  );

  test('a refused RPC throws with the server code', () async {
    final api = RestaurantSettingsApi(
      call: (name, params) async => {'ok': false, 'code': 'NO_MERCHANT'},
    );
    expect(
      () => api.autoAcceptOrders(),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', 'NO_MERCHANT'),
      ),
    );
  });
}
