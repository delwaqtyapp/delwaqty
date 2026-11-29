import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_settings_menu_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/shared/widgets/count_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SharedPreferencesService prefs;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    prefs = SharedPreferencesService(await SharedPreferences.getInstance());
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      anonKey: 'anon',
      authOptions: FlutterAuthClientOptions(
        localStorage: const EmptyLocalStorage(),
        pkceAsyncStorage: _MemStorage(),
      ),
    );
  });

  Future<void> pump(
    WidgetTester tester,
    Locale locale, {
    required int active,
    required int pending,
  }) async {
    tester.view.physicalSize = const Size(
      960,
      12000,
    ); // 320dp wide at 3x, tall enough to build the whole list
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final overrides = <Override>[
      sharedPreferencesProvider.overrideWith((ref) => prefs),
      adminOrderCountsProvider.overrideWith(
        (ref) async => AdminOrderCounts(
          total: active,
          active: active,
          cancelled: 0,
          today: 0,
        ),
      ),
      adminMerchantsProvider.overrideWith(
        (ref, q) async => q.status == 'pending'
            ? List.generate(pending, (i) => <String, dynamic>{'id': '$i'})
            : <Map<String, dynamic>>[],
      ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, c) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: c!,
          ),
          home: const AdminSettingsMenuPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    final lang = locale.languageCode;

    testWidgets('real counts show on the Orders and Merchants tiles ($lang)', (
      tester,
    ) async {
      await pump(tester, locale, active: 3, pending: 120);
      final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
      expect(find.byType(CountBadge), findsWidgets);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('99+'), findsOneWidget);
      expect(_labelled(l10n.adminActiveOrdersBadge(3)), findsOneWidget);
      expect(_labelled(l10n.adminPendingMerchantsBadge(120)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('zero counts render no badge, never a fake number ($lang)', (
      tester,
    ) async {
      await pump(tester, locale, active: 0, pending: 0);
      expect(find.text('0'), findsNothing);
      expect(find.byType(CountBadge), findsWidgets);
      final pills = tester.widgetList<CountBadge>(find.byType(CountBadge));
      expect(pills.where((b) => b.count > 0), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('CountBadge: hidden at zero, 99+ cap, label replaces number', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              CountBadge(count: 0),
              CountBadge(count: 7, semanticsLabel: 'seven things'),
              CountBadge(count: 100),
            ],
          ),
        ),
      ),
    );
    expect(find.text('0'), findsNothing);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('99+'), findsOneWidget);
    expect(_labelled('seven things'), findsOneWidget);
  });
}

/// The badge carries the spoken label (a Semantics node that replaces the
/// bare number for screen readers).
Finder _labelled(String label) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == label && w.excludeSemantics,
);

class _MemStorage extends GotrueAsyncStorage {
  final _m = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => _m[key];
  @override
  Future<void> removeItem({required String key}) async => _m.remove(key);
  @override
  Future<void> setItem({required String key, required String value}) async =>
      _m[key] = value;
}
