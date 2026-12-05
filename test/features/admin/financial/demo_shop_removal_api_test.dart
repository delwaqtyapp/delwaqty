import 'package:delwaqty/features/admin/financial/data/demo_shop_removal_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DemoShopRemovalApi', () {
    test('list keeps only demo shops', () async {
      final api = DemoShopRemovalApi(
        call: (name, _) async {
          expect(name, 'admin_list_merchants');
          return [
            {'id': 'd1', 'name': 'متجر تجريبي', 'is_demo': true},
            {'id': 'r1', 'name': 'متجر حقيقي', 'is_demo': false},
            {'id': 'r2', 'name': 'متجر بلا علم'},
          ];
        },
      );
      final shops = await api.listDemoShops();
      expect(shops.map((s) => s['id']), ['d1']);
    });

    test('hide sends the id to the hide RPC', () async {
      String? called;
      Map<String, dynamic>? params;
      final api = DemoShopRemovalApi(
        call: (name, p) async {
          called = name;
          params = p;
          return {'ok': true, 'code': 'OK'};
        },
      );
      await api.hideDemoMerchant(merchantId: 'd1');
      expect(called, 'admin_hide_demo_merchant');
      expect(params, {'p_merchant_id': 'd1'});
    });

    test('hide refusal throws the server code', () async {
      final api = DemoShopRemovalApi(
        call: (_, _) async => {'ok': false, 'code': 'ALREADY_HIDDEN'},
      );
      expect(
        api.hideDemoMerchant(merchantId: 'd1'),
        throwsA(
          isA<StateError>().having((e) => e.message, 'code', 'ALREADY_HIDDEN'),
        ),
      );
    });

    test('restore sends the id to the restore RPC', () async {
      String? called;
      Map<String, dynamic>? params;
      final api = DemoShopRemovalApi(
        call: (name, p) async {
          called = name;
          params = p;
          return {'ok': true, 'code': 'OK'};
        },
      );
      await api.restoreDemoMerchant(merchantId: 'd1');
      expect(called, 'admin_restore_demo_merchant');
      expect(params, {'p_merchant_id': 'd1'});
    });

    test('restore refusal throws the server code', () async {
      final api = DemoShopRemovalApi(
        call: (_, _) async => {'ok': false, 'code': 'NOT_HIDDEN'},
      );
      expect(
        api.restoreDemoMerchant(merchantId: 'd1'),
        throwsA(
          isA<StateError>().having((e) => e.message, 'code', 'NOT_HIDDEN'),
        ),
      );
    });

    test('purge sends the id and the typed confirm name', () async {
      String? called;
      Map<String, dynamic>? params;
      final api = DemoShopRemovalApi(
        call: (name, p) async {
          called = name;
          params = p;
          return {'ok': true, 'code': 'OK'};
        },
      );
      await api.purgeDemoMerchant(merchantId: 'd1', confirmName: 'متجر تجريبي');
      expect(called, 'admin_purge_demo_merchant');
      expect(params, {'p_merchant_id': 'd1', 'p_confirm_name': 'متجر تجريبي'});
    });

    test('purge refusal throws the server code', () async {
      final api = DemoShopRemovalApi(
        call: (_, _) async => {'ok': false, 'code': 'NOT_DEMO'},
      );
      expect(
        api.purgeDemoMerchant(merchantId: 'r1', confirmName: 'x'),
        throwsA(isA<StateError>().having((e) => e.message, 'code', 'NOT_DEMO')),
      );
    });

    test('non-list response throws', () async {
      final api = DemoShopRemovalApi(call: (_, _) async => {'ok': true});
      expect(api.listDemoShops(), throwsStateError);
    });
  });
}
