import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/merchant/domain/cashier_pricing.dart';

void main() {
  Map<String, dynamic> catalogJson() => {
    'plans': [
      {
        'plan': 'core_monthly',
        'label_ar': 'شهر واحد',
        'months': 1,
        'price_egp': 100,
      },
      {
        'plan': 'core_bimonthly',
        'label_ar': 'شهرين',
        'months': 2,
        'price_egp': 180,
      },
      {
        'plan': 'core_quarterly',
        'label_ar': '3 أشهر',
        'months': 3,
        'price_egp': 250,
      },
      {
        'plan': 'core_semiannual',
        'label_ar': '6 أشهر',
        'months': 6,
        'price_egp': null,
      },
      {
        'plan': 'core_annual',
        'label_ar': '12 شهر',
        'months': 12,
        'price_egp': null,
      },
      {
        'plan': 'core_lifetime',
        'label_ar': 'مدى الحياة',
        'months': null,
        'price_egp': 3999,
      },
    ],
    'config': {'sync_every_days': '3'},
    'server_now': '2026-12-03T08:00:00+00:00',
  };

  test('prices come from the catalog, not from the client', () {
    final catalog = CashierPlanCatalog.fromJson(catalogJson());
    expect(catalog.priceEgpFor('core_monthly'), 100);
    expect(catalog.priceEgpFor('core_bimonthly'), 180);
    expect(catalog.priceEgpFor('core_quarterly'), 250);
    expect(catalog.priceEgpFor('core_lifetime'), 3999);
  });

  test(
    'an unpriced plan answers null so the screen says the price is coming',
    () {
      final catalog = CashierPlanCatalog.fromJson(catalogJson());
      expect(catalog.priceEgpFor('core_semiannual'), isNull);
      expect(catalog.priceEgpFor('core_annual'), isNull);
    },
  );

  test('unknown and trial plans have no price', () {
    final catalog = CashierPlanCatalog.fromJson(catalogJson());
    expect(catalog.priceEgpFor('trial'), isNull);
    expect(catalog.priceEgpFor('nope'), isNull);
  });

  test('labels and months survive the parse', () {
    final catalog = CashierPlanCatalog.fromJson(catalogJson());
    final annual = catalog.planFor('core_annual');
    expect(annual?.labelAr, '12 شهر');
    expect(annual?.months, 12);
    expect(annual?.hasPrice, isFalse);
  });

  test('every plan the catalog publishes is priced or explicitly unpriced', () {
    final catalog = CashierPlanCatalog.fromJson(catalogJson());
    for (final plan in catalog.plans) {
      // A null price is the server saying "not priced yet", which the screen
      // renders as the price coming soon; a number is the server's price.
      expect(
        plan.priceEgp == null || plan.priceEgp! > 0,
        isTrue,
        reason: plan.plan,
      );
    }
  });

  test('a fractional price is not truncated into a different number', () {
    final catalog = CashierPlanCatalog.fromJson({
      'plans': [
        {
          'plan': 'core_monthly',
          'label_ar': 'شهر واحد',
          'months': 1,
          'price_egp': 99.5,
        },
        {
          'plan': 'core_quarterly',
          'label_ar': '3 أشهر',
          'months': 3,
          'price_egp': 250,
        },
      ],
    });
    expect(catalog.priceEgpFor('core_monthly'), isNull);
    expect(catalog.priceEgpFor('core_quarterly'), 250);
  });

  test('a null config value is dropped, not shown as the string "null"', () {
    final catalog = CashierPlanCatalog.fromJson({
      'plans': [],
      'config': {'support_whatsapp': '01555570885', 'sync_every_days': null},
    });
    expect(catalog.config['support_whatsapp'], '01555570885');
    expect(catalog.config.containsKey('sync_every_days'), isFalse);
  });

  test('an empty or malformed payload is an empty catalog, never a price', () {
    expect(CashierPlanCatalog.fromJson({}).plans, isEmpty);
    expect(
      CashierPlanCatalog.fromJson({'plans': 'x'}).priceEgpFor('core_monthly'),
      isNull,
    );
    expect(CashierPlanCatalog.empty.priceEgpFor('core_lifetime'), isNull);
  });
}
