import 'package:delwaqty/features/driver/presentation/pages/driver_direct_orders_page.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;

/// The captain's direct-offer screen reads `directPaymentsApiProvider`, and the
/// API takes an injectable RPC, so its states can be driven with no Supabase
/// client at all. What matters on a money screen: an empty answer says there is
/// nothing to collect rather than showing nothing, and a failed answer says so
/// and can be retried - it must never read as "no offers".
void main() {
  Future<void> pump(WidgetTester tester, List<Override> overrides) async {
    // A tall viewport: the obligations and handoff sections sit above the list,
    // and a lazily built ListView never builds what is below the fold.
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        // Riverpod 3 retries a failed provider by default; without this the
        // error state never appears and the test sits on a spinner.
        retry: (count, error) => null,
        overrides: overrides,
        child: const MaterialApp(
          locale: Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: DriverDirectOrdersPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  DirectPaymentsApi api(
    Future<Object?> Function(String, Map<String, dynamic>) call,
  ) => DirectPaymentsApi(call: call, userId: () => 'captain-1');

  testWidgets('no offers says so instead of showing an empty page', (
    tester,
  ) async {
    await pump(tester, [
      directPaymentsApiProvider.overrideWithValue(
        // directResult() rejects any answer without ok: true, so the fake has
        // to speak the same envelope the real RPC does.
        api(
          (name, _) async => name == 'driver_direct_orders'
              ? {'ok': true, 'orders': []}
              : {'ok': true},
        ),
      ),
    ]);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(DriverDirectOrdersPage)),
    );
    expect(find.text(l10n.directNoOffers), findsOneWidget);
  });

  testWidgets('a failed read is an error with a retry, not "no offers"', (
    tester,
  ) async {
    await pump(tester, [
      directPaymentsApiProvider.overrideWithValue(
        api((name, _) async {
          if (name == 'driver_direct_orders') throw Exception('offline');
          return {'ok': true};
        }),
      ),
    ]);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(DriverDirectOrdersPage)),
    );
    expect(find.text(l10n.directNoOffers), findsNothing);
    expect(find.text(l10n.retry), findsOneWidget);
  });

  testWidgets('an offer is shown as a card, keyed by its order id', (
    tester,
  ) async {
    await pump(tester, [
      directPaymentsApiProvider.overrideWithValue(
        api((name, _) async {
          if (name == 'driver_direct_orders') {
            return {
              'ok': true,
              'orders': [
                {'order_id': 'order-77'},
              ],
            };
          }
          return {'ok': true};
        }),
      ),
    ]);
    expect(find.byKey(const ValueKey('order-77')), findsOneWidget);
  });
}
