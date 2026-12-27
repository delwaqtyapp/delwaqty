import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/radar/data/radar_api.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_common.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Widget _app({required bool owner, required RadarOverview overview}) {
  return ProviderScope(
    overrides: [
      adminIsOwnerProvider.overrideWith((ref) async => owner),
      radarOverviewProvider.overrideWith((ref) async => overview),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: const RadarPage(),
    ),
  );
}

void main() {
  test('age label: minutes under 60, hours under 48h, else days', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    final ar = await AppLocalizations.delegate.load(const Locale('ar'));
    expect(radarAgeLabel(en, 42), '42 minutes');
    expect(radarAgeLabel(en, 60), '1 hour');
    expect(radarAgeLabel(en, 47 * 60), '47 hours');
    expect(radarAgeLabel(en, 14372), '9 days');
    expect(radarAgeLabel(ar, 120), 'ساعتان');
    expect(radarAgeLabel(ar, 3 * 24 * 60), '3 أيام');
    expect(radarStatusLabel(ar, 'pending'), 'قيد الانتظار');
    expect(radarStatusLabel(en, 'weird'), 'weird');
    expect(radarWhereLabel(ar, 'unknown / place'), isNull);
  });

  test('overview parses levels, class, trend and thresholds', () {
    final o = RadarOverview.fromJson({
      'overall_level': 'red',
      'signals': [
        {
          'key': 'push_failed',
          'value': 12,
          'unit': 'pushes',
          'level': 'amber',
          'threshold_amber': 5,
          'threshold_red': 20,
          'trend_vs_prev_window': 7,
          'class': 'code',
          'where': 'notifications / push',
          'suggested_action_en': 'Check push',
          'suggested_action_ar': 'راجع',
        },
        {
          'key': 'order_prep_late',
          'value': 0,
          'level': 'green',
          'trend_vs_prev_window': null,
        },
      ],
    });
    expect(o.overall, RadarLevel.red);
    expect(o.signals.first.radarClass, RadarClass.code);
    expect(o.signals.first.trend, 7);
    expect(o.signals.last.level, RadarLevel.green);
    expect(o.signals.last.trend, isNull);
    expect(o.signals.last.radarClass, RadarClass.ops);
  });

  testWidgets('non-owner sees the owner-only message and no signals', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        owner: false,
        overview: const RadarOverview(overall: RadarLevel.red, signals: []),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('This screen is for the owner only.'), findsOneWidget);
    expect(find.text('Something is broken'), findsNothing);
  });

  testWidgets('owner sees overall light, signal name, class and action', (
    tester,
  ) async {
    const overview = RadarOverview(
      overall: RadarLevel.red,
      signals: [
        RadarSignal(
          key: 'order_pending_unconfirmed',
          value: 4,
          unit: 'orders',
          level: RadarLevel.red,
          amber: 1,
          red: 3,
          trend: null,
          radarClass: RadarClass.ops,
          where: 'orders / merchant confirm',
          actionEn: 'Call the merchant.',
          actionAr: 'اتصل بالتاجر.',
        ),
      ],
    );
    await tester.pumpWidget(_app(owner: true, overview: overview));
    await tester.pump();
    await tester.pump();
    expect(find.text('Something is broken'), findsOneWidget);
    expect(find.text('Orders waiting for the merchant'), findsOneWidget);
    expect(find.text('Operations'), findsWidgets);
    expect(find.textContaining('Call the merchant.'), findsOneWidget);
    expect(find.byIcon(Icons.error_rounded), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  // #1583 follow-up: adminIsOwnerProvider fails closed to false and
  // sets adminOwnerCheckFailedProvider, so a network/server failure
  // used to render "This screen is for the owner only." — a permission
  // verdict for what is really an error. On the pre-fix page the first
  // test finds the owner-only text and no Retry, so it fails there.
  testWidgets('failed owner check shows error and Retry, retry recovers', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminIsOwnerProvider.overrideWith((ref) async {
            attempts++;
            // Mirror the real provider: the flag is set after the
            // awaited read fails, and cleared when a read succeeds.
            await Future<void>.value();
            if (attempts == 1) {
              ref.read(adminOwnerCheckFailedProvider.notifier).state = true;
              return false;
            }
            ref.read(adminOwnerCheckFailedProvider.notifier).state = false;
            return true;
          }),
          radarOverviewProvider.overrideWith(
            (ref) async =>
                const RadarOverview(overall: RadarLevel.green, signals: []),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const RadarPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Could not verify'), findsOneWidget);
    expect(find.text('This screen is for the owner only.'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(attempts, 2);
    expect(find.textContaining('Could not verify'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  // The other two doors out of a failed owner check, which #2250's approach
  // kept for the flag branch and dropped for these two: the provider throwing
  // left an error state with no action, and refresh re-ran only the overview.
  testWidgets('a thrown owner check offers a retry that re-runs it', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          adminIsOwnerProvider.overrideWith((ref) async {
            attempts++;
            if (attempts == 1) throw Exception('offline');
            return true;
          }),
          radarOverviewProvider.overrideWith(
            (ref) async =>
                const RadarOverview(overall: RadarLevel.green, signals: []),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const RadarPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(attempts, 2, reason: 'the retry must re-run the owner check');
    expect(find.text('Retry'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('refresh re-runs the owner check too', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminIsOwnerProvider.overrideWith((ref) async {
            attempts++;
            return true;
          }),
          radarOverviewProvider.overrideWith(
            (ref) async =>
                const RadarOverview(overall: RadarLevel.green, signals: []),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const RadarPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(attempts, 1);
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pump();
    await tester.pump();
    expect(
      attempts,
      2,
      reason:
          'a refresh that leaves a failed owner check on screen looks like '
          'a button that does nothing (#1583)',
    );
  });

  testWidgets('checked non-owner still sees owner-only and no Retry', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        owner: false,
        overview: const RadarOverview(overall: RadarLevel.green, signals: []),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('This screen is for the owner only.'), findsOneWidget);
    expect(find.textContaining('Could not verify'), findsNothing);
    expect(find.text('Retry'), findsNothing);
  });
}
