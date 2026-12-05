import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/provider/merchant/data/shop_discount_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_discount_settings_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

/// Fake backing store for the settings page: the RPCs do not exist on
/// master yet (migration TBD), so the page is tested against this fake.
class _FakeDiscountStore {
  double? percent = 10;
  final List<double?> setCalls = [];
  int clearCalls = 0;

  Future<Object?> call(String name, Map<String, dynamic> params) async {
    if (name == 'get_my_shop_discount') {
      return {'ok': true, 'discount_percent': percent};
    }
    if (name == 'set_my_shop_discount') {
      final value = params['p_discount_percent'] as num?;
      if (value == null) {
        clearCalls++;
        percent = null;
      } else {
        setCalls.add(value.toDouble());
        percent = value.toDouble();
      }
      return {'ok': true, 'discount_percent': percent};
    }
    throw StateError('unexpected rpc $name');
  }
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: const [400, 500, 600, 700, 800], materialIcons: true);
  });

  Future<void> pumpPage(WidgetTester tester, _FakeDiscountStore store) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shopDiscountApiProvider.overrideWithValue(
            ShopDiscountApi(call: store.call),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const MerchantDiscountSettingsPage(),
          builder: (context, child) => RepaintBoundary(
            key: const ValueKey('capture'),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the saved percent and the live preview', (tester) async {
    final store = _FakeDiscountStore();
    await pumpPage(tester, store);
    expect(find.text('خصم 10%'), findsWidgets);
    expect(find.text('مثال: 100 ج.م تصبح 90 ج.م بعد الخصم'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    for (final quick in ['5%', '10%', '15%', '20%', '25%', '50%']) {
      expect(find.text(quick), findsWidgets);
    }
  });

  testWidgets('quick button updates the preview, save persists it', (
    tester,
  ) async {
    final store = _FakeDiscountStore();
    await pumpPage(tester, store);
    await tester.tap(find.text('25%').first);
    await tester.pumpAndSettle();
    expect(find.text('مثال: 100 ج.م تصبح 75 ج.م بعد الخصم'), findsOneWidget);
    await tester.tap(find.text('حفظ التغييرات'));
    await tester.pumpAndSettle();
    expect(store.setCalls, [25.0]);
    expect(store.percent, 25.0);
  });

  testWidgets('clear removes the discount', (tester) async {
    final store = _FakeDiscountStore();
    await pumpPage(tester, store);
    await tester.tap(find.text('إلغاء الخصم'));
    await tester.pumpAndSettle();
    expect(store.clearCalls, 1);
    expect(store.percent, isNull);
    expect(find.text('بدون خصم'), findsWidgets);
  });

  testWidgets('discount settings golden (Arabic, light)', (tester) async {
    final store = _FakeDiscountStore()..percent = 15;
    await pumpPage(tester, store);
    await expectLater(
      find.byKey(const ValueKey('capture')),
      matchesGoldenFile('goldens/merchant_discount_settings_ar_light.png'),
    );
  });
}
