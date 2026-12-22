import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/financial/presentation/pages/admin_delivery_pricing_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  group('parseManualFee', () {
    test('accepts fees at or above the 15 EGP floor', () {
      expect(parseManualFee('15'), 15.0);
      expect(parseManualFee('25.5'), 25.5);
      expect(parseManualFee('500'), 500.0);
    });

    test('rejects below the floor, above the cap and non-numbers', () {
      expect(parseManualFee('14.99'), isNull);
      expect(parseManualFee('0'), isNull);
      expect(parseManualFee('501'), isNull);
      expect(parseManualFee('-20'), isNull);
      expect(parseManualFee('abc'), isNull);
      expect(parseManualFee(''), isNull);
      expect(parseManualFee('NaN'), isNull);
    });

    test('comma is a decimal only as the single separator with 1-2 digits', () {
      expect(parseManualFee('20,5'), 20.5);
      expect(parseManualFee('1,500'), isNull);
      expect(parseManualFee('1,5,5'), isNull);
      expect(parseManualFee('1.5,5'), isNull);
    });

    test('accepts Arabic-Indic digits and separators', () {
      expect(parseManualFee('٢٥'), 25.0);
      expect(parseManualFee('٢٠٫٥'), 20.5);
      expect(parseManualFee('٢٠،٥'), 20.5);
    });
  });

  group('parseAutoRate', () {
    test('accepts the food_delivery rate within caps', () {
      final r = parseAutoRate(baseFee: '10', perKm: '4')!;
      expect(r.baseFee, 10.0);
      expect(r.perKm, 4.0);
      expect(parseAutoRate(baseFee: '500', perKm: '50'), isNotNull);
      expect(parseAutoRate(baseFee: '0', perKm: '0'), isNotNull);
    });

    test('rejects negatives, non-numbers and values above the caps', () {
      expect(parseAutoRate(baseFee: '-1', perKm: '4'), isNull);
      expect(parseAutoRate(baseFee: '501', perKm: '4'), isNull);
      expect(parseAutoRate(baseFee: '10', perKm: '51'), isNull);
      expect(parseAutoRate(baseFee: '10', perKm: 'x'), isNull);
      expect(parseAutoRate(baseFee: '', perKm: '4'), isNull);
    });
  });

  group('autoDeliveryFare', () {
    test('applies base + per_km x km', () {
      expect(autoDeliveryFare(baseFee: 10, perKm: 4, km: 5), 30.0);
      expect(autoDeliveryFare(baseFee: 10, perKm: 4, km: 2.5), 20.0);
    });

    test('never drops below the 15 EGP floor', () {
      expect(autoDeliveryFare(baseFee: 0, perKm: 1, km: 3), 15.0);
      expect(autoDeliveryFare(baseFee: 5, perKm: 0, km: 0), 15.0);
      expect(autoDeliveryFare(baseFee: 15, perKm: 0, km: 0), 15.0);
    });

    test('rounds to two decimals', () {
      expect(autoDeliveryFare(baseFee: 10, perKm: 3.333, km: 3), 20.0);
    });
  });

  group('DeliveryPricingRule', () {
    test('fromJson coerces numeric amounts and reads both scopes', () {
      final shop = DeliveryPricingRule.fromJson({
        'id': 'r1',
        'scope_type': 'shop',
        'merchant_id': 'm1',
        'merchant_name': 'Shop A',
        'region_id': null,
        'region_name_ar': null,
        'region_type': null,
        'amount': 30,
        'is_active': true,
      });
      expect(shop.isShop, isTrue);
      expect(shop.amount, 30.0);
      expect(shop.displayName, 'Shop A');

      final region = DeliveryPricingRule.fromJson({
        'id': 'r2',
        'scope_type': 'region',
        'merchant_id': null,
        'merchant_name': null,
        'region_id': 'g1',
        'region_name_ar': 'القاهرة',
        'region_type': 'governorate',
        'amount': 25.5,
        'is_active': false,
      });
      expect(region.isShop, isFalse);
      expect(region.isActive, isFalse);
      expect(region.displayName, 'القاهرة');
    });

    test('sorts by precedence: shop, village, city, governorate', () {
      DeliveryPricingRule rule(String id, String scope, String? type) =>
          DeliveryPricingRule(
            id: id,
            scopeType: scope,
            amount: 20,
            isActive: true,
            merchantName: scope == 'shop' ? id : null,
            regionNameAr: scope == 'region' ? id : null,
            regionType: type,
          );
      final sorted = sortRulesByPrecedence([
        rule('gov', 'region', 'governorate'),
        rule('village', 'region', 'village'),
        rule('shop', 'shop', null),
        rule('city', 'region', 'city'),
      ]);
      // Depth decides, not the alphabet: the village rule outranks the
      // city rule the way the resolver's deepest-region walk does.
      expect(sorted.map((r) => r.id), ['shop', 'village', 'city', 'gov']);
    });

    test('ranks every region type by depth band', () {
      DeliveryPricingRule rule(String id, String? type) => DeliveryPricingRule(
        id: id,
        scopeType: 'region',
        amount: 20,
        isActive: true,
        regionNameAr: id,
        regionType: type,
      );
      expect(rulePrecedenceRank(rule('v', 'village')), 1);
      expect(rulePrecedenceRank(rule('a', 'area')), 1);
      expect(rulePrecedenceRank(rule('e', 'ezba')), 1);
      expect(rulePrecedenceRank(rule('n', 'nagaa')), 1);
      expect(rulePrecedenceRank(rule('c', 'city')), 2);
      expect(rulePrecedenceRank(rule('d', 'district')), 2);
      expect(rulePrecedenceRank(rule('nc', 'new_city')), 2);
      expect(rulePrecedenceRank(rule('m', 'markaz')), 2);
      expect(rulePrecedenceRank(rule('g', 'governorate')), 3);
      expect(rulePrecedenceRank(rule('ct', 'country')), 4);
      expect(rulePrecedenceRank(rule('u', null)), 4);
      final sorted = sortRulesByPrecedence([
        rule('gov', 'governorate'),
        rule('markaz', 'markaz'),
        rule('ezba', 'ezba'),
        rule('area', 'area'),
        rule('newCity', 'new_city'),
      ]);
      expect(sorted.map((r) => r.id), [
        'area',
        'ezba',
        'markaz',
        'newCity',
        'gov',
      ]);
    });
  });

  // ---------------------------------------------------------------- widgets

  final calls = <String>[];
  final searchQueries = <String>[];

  DeliveryPricingActions fakeActions({
    bool failSetMode = false,
    bool failAutoRate = false,
  }) {
    return DeliveryPricingActions(
      setMode: (mode, price) async {
        calls.add('setMode:$mode:$price');
        if (failSetMode) throw Exception('denied');
      },
      upsertRule:
          ({required scopeType, merchantId, regionId, required amount}) async {
            calls.add('upsert:$scopeType:$merchantId:$regionId:$amount');
          },
      deleteRule: (id) async => calls.add('delete:$id'),
      searchMerchants: (q) async {
        searchQueries.add('shop:$q');
        return [const PricingTargetOption(id: 'm1', name: 'Shop A')];
      },
      searchRegions: (q) async {
        searchQueries.add('region:$q');
        return [
          const PricingTargetOption(
            id: 'g1',
            name: 'القاهرة',
            regionType: 'governorate',
            parentNameAr: 'مصر',
          ),
        ];
      },
      setAutoRate: (base, km) async {
        calls.add('auto:$base:$km');
        if (failAutoRate) throw Exception('denied');
      },
    );
  }

  Future<void> pump(
    WidgetTester tester, {
    required bool canEdit,
    DeliveryPricingActions? actions,
    String mode = kPricingModeManual,
    Locale locale = const Locale('en'),
  }) async {
    calls.clear();
    searchQueries.clear();
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminCanEditDeliveryPricingProvider.overrideWith(
            (ref) async => canEdit,
          ),
          adminDeliveryPricingConfigProvider.overrideWith(
            (ref) async => DeliveryPricingConfig(
              mode: mode,
              manualPrice: 20,
              baseFee: 10,
              perKm: 4,
              minimumFee: 15,
            ),
          ),
          adminDeliveryPricingRulesProvider.overrideWith(
            (ref) async => [
              const DeliveryPricingRule(
                id: 'r1',
                scopeType: 'shop',
                amount: 30,
                isActive: true,
                merchantId: 'm1',
                merchantName: 'Shop A',
              ),
              const DeliveryPricingRule(
                id: 'r2',
                scopeType: 'region',
                amount: 25,
                isActive: true,
                regionId: 'g1',
                regionNameAr: 'القاهرة',
                regionType: 'governorate',
              ),
            ],
          ),
          deliveryPricingActionsProvider.overrideWithValue(
            actions ?? fakeActions(),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: const AdminDeliveryPricingPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  SegmentedButton<String> modeButton(WidgetTester tester) =>
      tester.widget<SegmentedButton<String>>(
        find.byType(SegmentedButton<String>).first,
      );

  testWidgets('shows mode, rules with precedence and live auto preview', (
    tester,
  ) async {
    await pump(tester, canEdit: true);
    expect(find.text('Delivery pricing'), findsOneWidget);
    expect(modeButton(tester).selected, {kPricingModeManual});
    expect(find.textContaining('Priority: specific shop'), findsOneWidget);
    expect(find.text('Shop A'), findsOneWidget);
    expect(find.text('القاهرة'), findsOneWidget);
    expect(find.text('30 EGP'), findsOneWidget);
    // base 10 + 4 x 5 km = 30.
    expect(find.textContaining('Fare for 5 km: 30.00'), findsOneWidget);
  });

  testWidgets('non country admins are read-only everywhere', (tester) async {
    await pump(tester, canEdit: false);
    expect(find.textContaining('Only country-level admins'), findsOneWidget);
    expect(modeButton(tester).onSelectionChanged, isNull);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.text('Add rule'), findsNothing);
    for (final button in tester.widgetList<FilledButton>(
      find.byType(FilledButton),
    )) {
      expect(button.onPressed, isNull);
    }
    // The example-distance preview stays usable for reading.
    expect(find.textContaining('Fare for 5 km: 30.00'), findsOneWidget);
  });

  testWidgets('switching to automatic saves through the RPC', (tester) async {
    await pump(tester, canEdit: true);
    await tester.tap(find.text('Automatic (road distance)'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Save'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, ['setMode:google_auto:20.0']);
    expect(find.text('Pricing saved'), findsOneWidget);
  });

  testWidgets('failed mode switch reverts to the saved mode', (tester) async {
    await pump(tester, canEdit: true, actions: fakeActions(failSetMode: true));
    await tester.tap(find.text('Automatic (road distance)'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Save'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(modeButton(tester).selected, {kPricingModeManual});
    expect(find.text('Pricing saved'), findsNothing);
  });

  testWidgets('adds a shop rule via merchant search', (tester) async {
    await pump(tester, canEdit: true);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search shops by name'),
      'Shop',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Shop A').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.widgetWithText(TextField, 'Delivery fee (EGP)'),
      '35',
    );
    await tester.tap(find.text('Add rule'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, ['upsert:shop:m1:null:35.0']);
    expect(find.text('Rule saved'), findsOneWidget);
  });

  testWidgets('adds a region rule via region search with its type', (
    tester,
  ) async {
    await pump(tester, canEdit: true);
    await tester.tap(find.text('Region'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.widgetWithText(TextField, 'Search regions by name'),
      'قاه',
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Governorate'), findsWidgets);
    await tester.tap(find.text('القاهرة').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.widgetWithText(TextField, 'Delivery fee (EGP)'),
      '٤٠',
    );
    await tester.tap(find.text('Add rule'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, ['upsert:region:null:g1:40.0']);
  });

  testWidgets('deleting a rule asks first, then deletes', (tester) async {
    await pump(tester, canEdit: true);
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Delete this rule?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Delete'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, ['delete:r1']);
    expect(find.text('Rule deleted'), findsOneWidget);
  });

  testWidgets('auto preview follows edits and floors at 15', (tester) async {
    await pump(tester, canEdit: true, mode: kPricingModeGoogleAuto);
    await tester.enterText(find.widgetWithText(TextField, 'Per km'), '0');
    await tester.pump(const Duration(milliseconds: 300));
    // base 10 + 0 x 5 = 10, floored to 15.
    expect(find.textContaining('Fare for 5 km: 15.00'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Example distance (km)'),
      '10',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Per km'), '2');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Fare for 10 km: 30.00'), findsOneWidget);
  });

  testWidgets('failed auto save reverts the fields', (tester) async {
    await pump(
      tester,
      canEdit: true,
      mode: kPricingModeGoogleAuto,
      actions: fakeActions(failAutoRate: true),
    );
    await tester.enterText(find.widgetWithText(TextField, 'Base fee'), '99');
    await tester.tap(find.text('Save').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Save'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, ['auto:99.0:4.0']);
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Base fee'))
          .controller!
          .text,
      '10',
    );
    expect(find.text('Pricing saved'), findsNothing);
  });

  testWidgets('deleting the selected chip restores the same search', (
    tester,
  ) async {
    await pump(tester, canEdit: true);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search shops by name'),
      'Shop',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Shop A').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(InputChip), findsOneWidget);
    expect(searchQueries, ['shop:Shop']);

    // The chip's delete icon is its last Icon (the first is the avatar).
    await tester.tap(
      find
          .descendant(of: find.byType(InputChip), matching: find.byType(Icon))
          .last,
    );
    await tester.pump(const Duration(milliseconds: 400));

    // Back on the same search: the field keeps the query, the hits are
    // on screen again, and no false "no results" ever shows.
    expect(find.byType(InputChip), findsNothing);
    expect(
      tester
          .widget<TextField>(
            find.widgetWithText(TextField, 'Search shops by name'),
          )
          .controller!
          .text,
      'Shop',
    );
    expect(find.text('No results'), findsNothing);
    expect(
      find.descendant(of: find.byType(ListTile), matching: find.text('Shop A')),
      findsWidgets,
    );
    // The same query ran again to refresh the restored hits.
    expect(searchQueries, ['shop:Shop', 'shop:Shop']);
  });

  testWidgets('arabic locale renders the pricing page in Arabic', (
    tester,
  ) async {
    await pump(tester, canEdit: true, locale: const Locale('ar'));
    expect(find.text('تسعير التوصيل'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.byType(AdminDeliveryPricingPage))),
      TextDirection.rtl,
    );
    expect(modeButton(tester).selected, {kPricingModeManual});
    expect(find.text('يدوي'), findsWidgets);
    expect(find.textContaining('الأسبقية'), findsOneWidget);
    expect(find.text('Shop A'), findsOneWidget);
    expect(find.text('القاهرة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
