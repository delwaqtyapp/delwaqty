// Render-only goldens for the two pages that show the handoff section, because
// the section's framing is scope-dependent and a widget that reads correctly on
// the page it was built for can be wrong on the other one.
//
// What these two images pin:
//  - unscoped (the captain's own list): the captain's heading and note, no amber
//    frame, no total, and the driver-only report action intact;
//  - shop-scoped (a shop's wallet): the shop's heading and note inside the amber
//    frame, and no total either - the section lists delivery fees, and the only
//    server sum available here belongs to different money, so it is not shown.
//
// Fixtures name the role and the scope they seed: merchant-role rows on the shop
// page, driver-role rows on the captain's page. A render seeded with the wrong
// role looks exactly like a copy bug, so the seed is part of the test's name.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/pending_handoffs.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';

Map<String, dynamic> _rows(String role) => {
  'ok': true,
  'items': [
    {
      'order_id': 'o-1',
      'order_ref': 'ABCD1234',
      'amount': 20,
      'state': 'pending',
      'role': role,
      'my_confirmed': false,
      'merchant_id': 'm1',
      'merchant_name': 'Alpha Mart',
    },
    {
      'order_id': 'o-2',
      'order_ref': 'EF567890',
      'amount': 35.5,
      'state': 'complaint',
      'role': role,
      'my_confirmed': false,
      'merchant_id': 'm1',
      'merchant_name': 'Alpha Mart',
    },
    {
      'order_id': 'o-3',
      'order_ref': 'GH246810',
      'amount': 10,
      'state': 'pending',
      'role': role,
      'my_confirmed': true,
      'merchant_id': 'm1',
      'merchant_name': 'Alpha Mart',
    },
  ],
};

Widget _app(DirectPaymentsApi api, Widget child) => ProviderScope(
  overrides: [directPaymentsApiProvider.overrideWithValue(api)],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme(),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('handoffs, shop-scoped page, merchant-role rows', (tester) async {
    await loadGoldenFonts(cairoWeights: const [400, 700]);
    setGoldenViewport(tester, size: const Size(390, 844));
    final api = DirectPaymentsApi(call: (n, p) async => _rows('merchant'));
    await tester.pumpWidget(
      _app(api, const PendingHandoffsSection(merchantId: 'm1')),
    );
    await tester.pumpAndSettle();
    await expectGoldenMatches(
      tester,
      find.byType(MaterialApp),
      'goldens/pending_handoffs_shop_ar.png',
    );
  });

  testWidgets('handoffs, unscoped page, driver-role rows', (tester) async {
    await loadGoldenFonts(cairoWeights: const [400, 700]);
    setGoldenViewport(tester, size: const Size(390, 844));
    final api = DirectPaymentsApi(call: (n, p) async => _rows('driver'));
    await tester.pumpWidget(_app(api, const PendingHandoffsSection()));
    await tester.pumpAndSettle();
    await expectGoldenMatches(
      tester,
      find.byType(MaterialApp),
      'goldens/pending_handoffs_driver_ar.png',
    );
  });
}
