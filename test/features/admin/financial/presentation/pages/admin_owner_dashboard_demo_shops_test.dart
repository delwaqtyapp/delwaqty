import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/data/demo_shop_removal_api.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_owner_dashboard_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../../helpers/golden_harness.dart';

/// Fake demo-shop store: the 726 RPCs do not exist on master yet, and the
/// hide/restore RPCs live only in the NNN migration proposal, so the
/// section is tested against this fake. The first list call returns two
/// demo shops; hiding moves one to the hidden list (counter decrements,
/// mockup screen 7); restoring returns it; purging removes it.
class _FakeDemoStore {
  final List<Map<String, dynamic>> shops = [
    {'id': 'd1', 'name': 'متجر تجريبي ١', 'is_demo': true},
    {'id': 'd2', 'name': 'متجر تجريبي ٢', 'is_demo': true},
  ];
  final List<String> hideCalls = [];
  final List<String> restoreCalls = [];
  final List<(String, String)> purgeCalls = [];

  Future<Object?> call(String name, Map<String, dynamic> params) async {
    if (name == 'admin_list_merchants') {
      return List<Map<String, dynamic>>.from(shops);
    }
    if (name == 'admin_hide_demo_merchant') {
      final id = params['p_merchant_id'] as String;
      hideCalls.add(id);
      shops.firstWhere((s) => s['id'] == id)['is_demo_hidden'] = true;
      return {'ok': true, 'code': 'OK'};
    }
    if (name == 'admin_restore_demo_merchant') {
      final id = params['p_merchant_id'] as String;
      restoreCalls.add(id);
      shops.firstWhere((s) => s['id'] == id)['is_demo_hidden'] = false;
      return {'ok': true, 'code': 'OK'};
    }
    if (name == 'admin_purge_demo_merchant') {
      final id = params['p_merchant_id'] as String;
      final confirm = params['p_confirm_name'] as String;
      purgeCalls.add((id, confirm));
      shops.removeWhere((s) => s['id'] == id);
      return {'ok': true, 'code': 'OK'};
    }
    throw StateError('unexpected rpc $name');
  }
}

const _emptyAudit = <String, dynamic>{
  'summary': <String, dynamic>{},
  'by_region': <dynamic>[],
  'rows': <dynamic>[],
};

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  Future<void> pumpPage(WidgetTester tester, _FakeDemoStore store) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminIsOwnerProvider.overrideWithValue(const AsyncValue.data(true)),
          platformCollectionAuditProvider.overrideWithValue(
            const AsyncValue.data(_emptyAudit),
          ),
          platformSettlementAuditProvider.overrideWithValue(
            const AsyncValue.data(_emptyAudit),
          ),
          demoShopRemovalApiProvider.overrideWithValue(
            DemoShopRemovalApi(call: store.call),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const AdminOwnerDashboardPage(),
          builder: (context, child) => RepaintBoundary(
            key: const ValueKey('capture'),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Opens the removal sheet for the first visible shop row.
  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('إزالة').first);
    await tester.pumpAndSettle();
    expect(find.text('إزالة المتجر التجريبي'), findsOneWidget);
    expect(find.text('إخفاء'), findsOneWidget);
    expect(find.text('حذف نهائي'), findsOneWidget);
  }

  /// Hides the first visible shop via the sheet; the snackbar is left
  /// showing (callers that need a clean screen dismiss it themselves).
  Future<void> hideFirstShop(WidgetTester tester, _FakeDemoStore store) async {
    await openSheet(tester);
    await tester.tap(find.text('إخفاء'));
    await tester.pumpAndSettle();
    expect(store.hideCalls, ['d1']);
    expect(find.text('عدد المتاجر التجريبية: 1'), findsOneWidget);
    expect(find.text('مخفية: 1'), findsOneWidget);
    expect(find.text('المتاجر المخفية'), findsOneWidget);
    expect(find.text('تم إخفاء المتجر التجريبي'), findsOneWidget);
  }

  testWidgets('demo section lists shops with a live counter', (tester) async {
    final store = _FakeDemoStore();
    await pumpPage(tester, store);
    expect(find.text('المتاجر التجريبية'), findsOneWidget);
    expect(find.text('عدد المتاجر التجريبية: 2'), findsOneWidget);
    expect(find.text('متجر تجريبي ١'), findsOneWidget);
    expect(find.text('متجر تجريبي ٢'), findsOneWidget);
    expect(find.text('إزالة'), findsNWidgets(2));
    expect(find.text('المتاجر المخفية'), findsNothing);
    expect(find.text('مخفية: 1'), findsNothing);
  });

  testWidgets('removal sheet offers both hide and delete', (tester) async {
    final store = _FakeDemoStore();
    await pumpPage(tester, store);
    await openSheet(tester);
    // Delete confirm stays disabled until the exact name is typed.
    final confirm = find.widgetWithText(FilledButton, 'حذف نهائي');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    // Cancel closes with no change and no RPC call.
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(find.text('إزالة المتجر التجريبي'), findsNothing);
    expect(store.hideCalls, isEmpty);
    expect(store.purgeCalls, isEmpty);
    expect(find.text('عدد المتاجر التجريبية: 2'), findsOneWidget);
  });

  testWidgets('hide moves the shop to the hidden list', (tester) async {
    final store = _FakeDemoStore();
    await pumpPage(tester, store);
    await hideFirstShop(tester, store);
    // The hidden shop stays listed, under the hidden sub-section, with a
    // restore button; it is NOT purged.
    expect(find.text('متجر تجريبي ١'), findsOneWidget);
    expect(find.text('متجر تجريبي ٢'), findsOneWidget);
    expect(find.text('استعادة'), findsNWidgets(2));
    expect(store.purgeCalls, isEmpty);
  });

  testWidgets('restore from the hidden list returns the shop', (tester) async {
    final store = _FakeDemoStore();
    await pumpPage(tester, store);
    await hideFirstShop(tester, store);
    await tester.tap(find.widgetWithText(OutlinedButton, 'استعادة'));
    await tester.pumpAndSettle();
    expect(store.restoreCalls, ['d1']);
    expect(find.text('عدد المتاجر التجريبية: 2'), findsOneWidget);
    expect(find.text('المتاجر المخفية'), findsNothing);
    expect(find.text('تمت استعادة المتجر التجريبي'), findsOneWidget);
  });

  testWidgets('restore from the hide snackbar action', (tester) async {
    final store = _FakeDemoStore();
    await pumpPage(tester, store);
    await hideFirstShop(tester, store);
    await tester.tap(find.widgetWithText(SnackBarAction, 'استعادة'));
    await tester.pumpAndSettle();
    expect(store.restoreCalls, ['d1']);
    expect(find.text('عدد المتاجر التجريبية: 2'), findsOneWidget);
    expect(find.text('المتاجر المخفية'), findsNothing);
    expect(find.text('تمت استعادة المتجر التجريبي'), findsOneWidget);
  });

  testWidgets('purge needs the typed name and updates the counter', (
    tester,
  ) async {
    final store = _FakeDemoStore();
    await pumpPage(tester, store);
    await openSheet(tester);
    expect(find.text('اكتب اسم المتجر'), findsOneWidget);
    final confirm = find.widgetWithText(FilledButton, 'حذف نهائي');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'متجر تجريبي ١');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(store.purgeCalls, [('d1', 'متجر تجريبي ١')]);
    expect(find.text('عدد المتاجر التجريبية: 1'), findsOneWidget);
    expect(find.text('متجر تجريبي ١'), findsNothing);
    expect(find.text('المتاجر المخفية'), findsNothing);
    expect(find.text('تم حذف المتجر التجريبي نهائيًا'), findsOneWidget);
  });

  testWidgets('non-owner never sees the demo section', (tester) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminIsOwnerProvider.overrideWithValue(const AsyncValue.data(false)),
          platformCollectionAuditProvider.overrideWithValue(
            const AsyncValue.data(_emptyAudit),
          ),
          platformSettlementAuditProvider.overrideWithValue(
            const AsyncValue.data(_emptyAudit),
          ),
          demoShopRemovalApiProvider.overrideWithValue(
            DemoShopRemovalApi(call: _FakeDemoStore().call),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const AdminOwnerDashboardPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('المتاجر التجريبية'), findsNothing);
  });

  testWidgets('owner dashboard demo section golden (Arabic, light)', (
    tester,
  ) async {
    final store = _FakeDemoStore();
    await pumpPage(tester, store);
    // Hide one shop so the golden shows the hidden sub-section, then let
    // the hide snackbar dismiss and open the sheet on the remaining shop
    // so it shows both options (hide + delete).
    await hideFirstShop(tester, store);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await openSheet(tester);
    await expectLater(
      find.byKey(const ValueKey('capture')),
      matchesGoldenFile(
        'goldens/admin_owner_dashboard_demo_shops_ar_light.png',
      ),
    );
  });
}
