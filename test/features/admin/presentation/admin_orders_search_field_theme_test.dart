import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_orders_page.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';
import '../../../helpers/input_field_fill.dart';

/// The orders page carried the same override the member list had: a local
/// `fillColor: Colors.white` and lavender borders on the search field, which
/// beat the theme in both modes. On the dark orders page it is a bright pill.
///
/// The two probes and why there are two are explained in the helper. The short
/// version: the mechanism probe sees the defect in both modes, the painted probe
/// sees it only in dark, and both are worth having.
Future<void> _pumpOrders(WidgetTester tester, {required bool dark}) async {
  setGoldenViewport(tester, size: const Size(1000, 720));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        adminOrdersProvider.overrideWith(
          (ref, q) async => <Map<String, dynamic>>[],
        ),
        adminOrderCountsProvider.overrideWith(
          (ref) async => const AdminOrderCounts(),
        ),
        adminCanProvider('ORDER_MANAGE').overrideWith((ref) async => false),
        adminCanProvider('ORDER_CANCEL').overrideWith((ref) async => false),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: dark
            ? AppTheme.darkTheme(fontFamily: 'Cairo')
            : AppTheme.lightTheme(fontFamily: 'Cairo'),
        home: const RepaintBoundary(
          key: ValueKey('capture'),
          child: AdminOrdersPage(),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  for (final dark in [false, true]) {
    testWidgets('orders search field fill is the theme token, dark=$dark', (
      tester,
    ) async {
      await _pumpOrders(tester, dark: dark);
      expectResolvedFillIsThemeToken(tester, dark: dark);
      expect(tester.takeException(), isNull);
    });

    testWidgets('orders search field paints the token, dark=$dark', (
      tester,
    ) async {
      await _pumpOrders(tester, dark: dark);
      await expectPaintedFillIsTokenOverSurface(
        tester,
        dark: dark,
        captureKey: const ValueKey('capture'),
      );
    });
  }
}
