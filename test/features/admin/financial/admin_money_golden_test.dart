import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/domain/entities/admin_financial_entities.dart';
import 'package:delwaqty/features/admin/financial/domain/repositories/admin_financial_repository.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_collections_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_commission_topups_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_delivery_pricing_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_grace_management_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_settlements_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_topup_requests_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';

/// P2 redesign goldens (Arabic, light theme): one render per money screen
/// whose data can be faked through [AdminFinancialRepository] or a provider
/// override. Payout / withdrawal / refund pages are NOT covered here — they
/// read through live Supabase RPCs (see admin_money_review_dialogs_test,
/// which drives them through a local HTTP server); their visuals are
/// reviewed in the app, not from a golden.
///
/// Regenerate with `flutter test --update-goldens` in a scratch project
/// built from the PR head (see admin-redesign IMPL_PLAN / GOLDEN.md) and
/// eyeball every PNG before it goes anywhere — a blind regen masks real
/// rendering bugs.
class _FakeRepo implements AdminFinancialRepository {
  @override
  Future<List<AdminCommissionTopup>> listCommissionTopups(
    String? status,
  ) async => [
    AdminCommissionTopup(
      id: 't1',
      merchantId: 'm1',
      merchantName: 'متجر الاختبار',
      amount: 1000,
      reference: 'IP-12345',
      proofPath: 'merchant/p.jpg',
      status: 'pending',
      createdAt: '2026-12-01T10:00:00+02:00',
    ),
    AdminCommissionTopup(
      id: 't2',
      merchantId: 'm2',
      merchantName: 'متجر النور',
      amount: 500,
      reference: 'IP-67890',
      status: 'pending',
      createdAt: '2026-12-01T11:00:00+02:00',
    ),
  ].where((e) => status == null || e.status == status).toList();

  @override
  Future<List<AdminTopupRequest>> listTopupRequests(String? status) async => [
    AdminTopupRequest(
      id: 'tr1',
      accountId: 'acc-1',
      amount: 2500,
      currency: 'EGP',
      status: 'pending',
      paymentMethod: 'instapay',
      transferReference: 'REF-1',
      message: 'شحن رصيد',
    ),
    AdminTopupRequest(
      id: 'tr2',
      accountId: 'acc-2',
      amount: 750,
      currency: 'EGP',
      status: 'approved',
      paymentMethod: 'bank_transfer',
      transferReference: 'REF-2',
    ),
  ].where((e) => status == null || e.status == status).toList();

  @override
  Future<CollectionSummary> collectionSummary() async => CollectionSummary(
    today: 1200,
    week: 8500,
    month: 32000,
    total: 150000,
    pending: 4200,
    approved: 90000,
    rejected: 1500,
    settled: 54000,
    outstanding: 4200,
  );

  @override
  Future<List<CollectionRecord>> listCollections() async => [
    CollectionRecord(
      id: 'c1',
      adminId: 'a1',
      accountId: 'acc-1',
      amount: 1200,
      currency: 'EGP',
      reference: 'COL-1',
      status: 'collected',
    ),
    CollectionRecord(
      id: 'c2',
      adminId: 'a1',
      accountId: 'acc-2',
      amount: 3400,
      currency: 'EGP',
      reference: 'COL-2',
      status: 'settled',
    ),
  ];

  @override
  Future<List<SettlementRecord>> listSettlements() async => [
    SettlementRecord(
      id: 's1',
      adminId: 'a1',
      amount: 5000,
      currency: 'EGP',
      paymentMethod: 'bank_transfer',
      reference: 'SET-1',
      status: 'pending',
      createdAt: '2026-12-01T10:00:00+02:00',
    ),
    SettlementRecord(
      id: 's2',
      adminId: 'a1',
      amount: 2200,
      currency: 'EGP',
      paymentMethod: 'instapay',
      reference: 'SET-2',
      status: 'rejected',
      createdAt: '2026-12-01T11:00:00+02:00',
      rejectionReason: 'حساب غير صحيح',
    ),
  ];

  @override
  Future<GraceAccount?> getGrace(String userId) async =>
      const GraceAccount(userId: 'user-1', graceLimit: 500, graceUsed: 120);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(800, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        adminFinancialRepositoryProvider.overrideWithValue(_FakeRepo()),
        adminDeliveryPricingRowsProvider.overrideWith(
          (ref) async => [
            {
              'service_type': 'courier',
              'base_fee': 15,
              'per_km': 5,
              'per_kg': 2,
              'minimum_fee': 20,
              'priority_multiplier': 1.2,
              'express_multiplier': 1.5,
              'currency': 'EGP',
              'is_active': true,
            },
          ],
        ),
        adminCanEditDeliveryPricingProvider.overrideWith((ref) async => true),
        graceTargetProvider.overrideWith((ref) => 'user-1'),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ar'),
        theme: _harnessTheme(),
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Harness-only theme (same pattern as work_requests_golden_test): production
/// resolves chip labels, the AppBar title and button labels to the platform
/// font (all built from raw AppTextStyles with no font family). Force Cairo
/// here so renders stay legible.
ThemeData _harnessTheme() {
  final base = AppTheme.lightTheme(fontFamily: 'Cairo');
  return base.copyWith(
    chipTheme: base.chipTheme.copyWith(
      labelStyle: base.chipTheme.labelStyle?.copyWith(fontFamily: 'Cairo'),
      secondaryLabelStyle: base.chipTheme.secondaryLabelStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: base.outlinedButtonTheme.style?.copyWith(
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Cairo')),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Cairo')),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: base.elevatedButtonTheme.style?.copyWith(
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Cairo')),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Cairo')),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Without this, Arabic renders as tofu: the engine font collection in
    // the test process needs the Cairo weights loaded explicitly (see
    // test/helpers/golden_harness.dart). Weights cover the styles the pages
    // use (400/500/600/700/800); MaterialIcons covers the AppBar/action
    // icons.
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  testWidgets('golden: collections (Arabic)', (tester) async {
    await _pump(tester, const AdminCollectionsPage());
    await expectLater(
      find.byType(AdminCollectionsPage),
      matchesGoldenFile('goldens/admin_money_collections_ar.png'),
    );
  });

  testWidgets('golden: commission top-ups (Arabic)', (tester) async {
    await _pump(tester, const AdminCommissionTopupsPage());
    await expectLater(
      find.byType(AdminCommissionTopupsPage),
      matchesGoldenFile('goldens/admin_money_commission_topups_ar.png'),
    );
  });

  testWidgets('golden: delivery pricing (Arabic)', (tester) async {
    await _pump(tester, const AdminDeliveryPricingPage());
    await expectLater(
      find.byType(AdminDeliveryPricingPage),
      matchesGoldenFile('goldens/admin_money_delivery_pricing_ar.png'),
    );
  });

  testWidgets('golden: grace management (Arabic)', (tester) async {
    await _pump(tester, const AdminGraceManagementPage());
    await expectLater(
      find.byType(AdminGraceManagementPage),
      matchesGoldenFile('goldens/admin_money_grace_ar.png'),
    );
  });

  testWidgets('golden: settlements (Arabic)', (tester) async {
    await _pump(tester, const AdminSettlementsPage());
    await expectLater(
      find.byType(AdminSettlementsPage),
      matchesGoldenFile('goldens/admin_money_settlements_ar.png'),
    );
  });

  testWidgets('golden: top-up requests (Arabic)', (tester) async {
    await _pump(tester, const AdminTopupRequestsPage());
    await expectLater(
      find.byType(AdminTopupRequestsPage),
      matchesGoldenFile('goldens/admin_money_topup_requests_ar.png'),
    );
  });
}
