import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_settings_menu_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/services/admin/admin_service.dart';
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
      adminPendingMerchantsCountProvider.overrideWith((ref) async => pending),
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

  test('Arabic labels use the right plural form, never "1 طلبات"', () {
    final ar = lookupAppLocalizations(const Locale('ar'));
    expect(ar.adminActiveOrdersBadge(1), 'طلب نشط واحد');
    expect(ar.adminActiveOrdersBadge(2), 'طلبان نشطان');
    expect(ar.adminActiveOrdersBadge(3), '3 طلبات نشطة');
    expect(ar.adminActiveOrdersBadge(11), '11 طلبًا نشطًا');
    expect(ar.adminActiveOrdersBadge(100), '100 طلب نشط');
    expect(ar.adminPendingMerchantsBadge(1), 'تاجر واحد قيد المراجعة');
    expect(ar.adminPendingMerchantsBadge(2), 'تاجران قيد المراجعة');
    expect(ar.adminPendingMerchantsBadge(3), '3 تجار قيد المراجعة');
    expect(ar.adminPendingMerchantsBadge(11), '11 تاجرًا قيد المراجعة');
    final en = lookupAppLocalizations(const Locale('en'));
    expect(en.adminActiveOrdersBadge(1), '1 active order');
    expect(en.adminActiveOrdersBadge(5), '5 active orders');
    expect(en.adminPendingMerchantsBadge(1), '1 pending merchant');
  });

  test(
    'pending count refetches after invalidation (merchant status change)',
    () async {
      final service = _CountingService([1, 2, 3]);
      final container = ProviderContainer(
        overrides: [adminServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);
      final sub = container.listen(
        adminPendingMerchantsCountProvider,
        (_, _) {},
      );
      addTearDown(sub.close);
      expect(
        await container.read(adminPendingMerchantsCountProvider.future),
        3,
      );
      expect(service.pendingCalls, 1);
      service.rows = [1];
      // What the merchants page does after approve/reject/delete.
      container.invalidate(adminPendingMerchantsCountProvider);
      expect(
        await container.read(adminPendingMerchantsCountProvider.future),
        1,
      );
      expect(service.pendingCalls, 2);
      expect(service.lastStatus, 'pending');
    },
  );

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

class _CountingService implements AdminService {
  _CountingService(this.rows);
  List<Object> rows;
  int pendingCalls = 0;
  String? lastStatus;

  @override
  Future<List<Map<String, dynamic>>> getMerchants({
    String? search,
    String? status,
  }) async {
    pendingCalls++;
    lastStatus = status;
    return [
      for (final r in rows) <String, dynamic>{'id': '$r'},
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
