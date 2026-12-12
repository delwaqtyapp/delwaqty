import 'package:delwaqty/features/customer/driver/domain/entities/driver_stats.dart';
import 'package:delwaqty/features/driver/presentation/widgets/daily_target_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

DriverEarning _e(String type, double amount, DateTime at) => DriverEarning(
  id: '$type$amount${at.hour}',
  type: type,
  amount: amount,
  currency: 'EGP',
  createdAt: at,
);

void main() {
  test('todayEarnings sums only positive earned types from today', () {
    final now = DateTime(2026, 11, 30, 15);
    final rows = [
      _e('trip', 40, DateTime(2026, 11, 30, 9)),
      _e('tip', 10, DateTime(2026, 11, 30, 12)),
      _e('bonus', 5, DateTime(2026, 11, 30, 13)),
      _e('incentive', 7, DateTime(2026, 11, 30, 13)),
      _e('withdrawal', -100, DateTime(2026, 11, 30, 14)),
      _e('adjustment', 20, DateTime(2026, 11, 30, 14)),
      _e('trip', 99, DateTime(2026, 11, 29, 23)),
    ];
    // 30 trip + 5 bonus + 10 trip = 45. The 10 'tip' row is NOT
    // counted: a tip is cash hand-to-hand outside the platform and
    // is never recorded (Founder correction 2026-12-12).
    expect(todayEarnings(rows, now), 45);
  });

  test('todayEarnings is zero with no rows', () {
    expect(todayEarnings(const [], DateTime(2026, 11, 30)), 0);
  });

  test('a whole amount prints whole, a fraction prints two decimals', () {
    // This test used to be named "formatEgp always carries the piastres" and
    // asserted '120.00'. That is the rule the owner repealed at 17:21 and
    // replaced at 17:25 with per-amount precision: a whole amount prints with
    // no decimal point, an amount with any fraction prints exactly two, and
    // the two shapes coexist on one receipt on purpose. The name was the
    // misleading half - a test whose name says the opposite of what it checks
    // is worse than a failing one - so it is renamed and inverted, not
    // refreshed.
    expect(formatEgp(120), '120');
    expect(formatEgp(120.5), '120.50');
    expect(formatEgp(33.4), '33.40');
  });

  Widget host(String driverId) => ProviderScope(
    overrides: [todayEarningsProvider.overrideWith((ref, id) async => 100.0)],
    child: MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: DailyTargetCard(driverId: driverId)),
    ),
  );

  testWidgets('target is scoped by driver and the dialog guards input', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'driver_daily_target_egp_a': 500.0,
    });
    await tester.pumpWidget(host('a'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Edit target'), findsOneWidget);
    expect(find.textContaining('of'), findsWidgets);

    await tester.pumpWidget(host('b'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Set a target'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dailyTargetEdit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    FilledButton save() =>
        tester.widget<FilledButton>(find.byKey(const Key('dailyTargetSave')));
    expect(save().onPressed, isNull);
    expect(find.byKey(const Key('dailyTargetClear')), findsNothing);
    await tester.enterText(find.byKey(const Key('dailyTargetField')), 'abc');
    await tester.pump();
    expect(save().onPressed, isNull);
    await tester.enterText(find.byKey(const Key('dailyTargetField')), '250.5');
    await tester.pump();
    expect(save().onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('dailyTargetSave')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('dailyTargetField')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
