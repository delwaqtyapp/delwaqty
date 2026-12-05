import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_offers_approval_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

import '../../../../helpers/golden_harness.dart';

void main() {
  Map<String, dynamic> offerRequest({
    required String id,
    required String type,
    required String offerId,
    required String title,
    String? merchantName,
    String? regionNameAr,
    String? regionId,
  }) => <String, dynamic>{
    'id': id,
    'request_type': type,
    'entity_type': 'offer',
    'entity_id': offerId,
    'payload': {
      'offer_id': offerId,
      'title': title,
      if (merchantName != null) 'merchant_name': merchantName,
      if (regionNameAr != null) 'region_name_ar': regionNameAr,
      if (regionId != null) 'region_id': regionId,
    },
    'requested_by': 'merchant-user',
    'state': 'pending',
    'created_at': '2026-12-04T10:00:00Z',
  };

  final approveRequest = offerRequest(
    id: 'req-offer-1',
    type: 'offer_approve',
    offerId: 'offer-1',
    title: 'خصم 20% على البيتزا',
    merchantName: 'مطعم النور',
    regionNameAr: 'القاهرة',
    regionId: 'region-cairo',
  );
  final publishRequest = offerRequest(
    id: 'req-offer-2',
    type: 'offer_publish',
    offerId: 'offer-2',
    title: 'اشترِ 1 واحصل على 1',
    merchantName: 'سوبر ماركت السلام',
    regionNameAr: 'الجيزة',
    regionId: 'region-giza',
  );
  final campaignRequest = <String, dynamic>{
    'id': 'req-camp-1',
    'request_type': 'campaign_approve',
    'entity_type': 'campaign',
    'entity_id': 'camp-1',
    'payload': {'campaign_id': 'camp-1', 'name_ar': 'حملة إعلانية'},
    'requested_by': 'merchant-user',
    'state': 'pending',
    'created_at': '2026-12-04T10:00:00Z',
  };

  Future<void> pumpPage(
    WidgetTester tester, {
    required List<Map<String, dynamic>> requests,
    Locale locale = const Locale('en'),
  }) async {
    // Dummy client with token auto-refresh OFF: GoTrue would otherwise
    // start a periodic timer that stays pending at post-test verification.
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pendingApprovalsProvider.overrideWith((ref) async => requests),
          supabaseClientProvider.overrideWithValue(client),
        ],
        child: MaterialApp(
          // App theme with Cairo as the ambient family (P5 pattern): the
          // golden must render real Arabic, and the page's theme-based
          // title/label styles only carry Cairo via this theme.
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: const AdminOffersApprovalPage(),
        ),
      ),
    );
    // Bounded pumps, not pumpAndSettle: the empty state bounces forever
    // (AppEmptyState repeats its animation), so pumpAndSettle would time
    // out on the empty queue. Three pumps resolve the async providers and
    // render the list/empty state.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('shows only offer requests, with region and merchant', (
    tester,
  ) async {
    await pumpPage(
      tester,
      requests: [approveRequest, publishRequest, campaignRequest],
    );

    expect(find.text('خصم 20% على البيتزا'), findsOneWidget);
    expect(find.text('اشترِ 1 واحصل على 1'), findsOneWidget);
    expect(find.text('مطعم النور'), findsOneWidget);
    expect(find.text('القاهرة'), findsOneWidget);
    expect(find.text('الجيزة'), findsOneWidget);
    // Campaign requests stay in the generic approvals center.
    expect(find.text('حملة إعلانية'), findsNothing);
    // Every card carries the exact pending state (SPEC §3.3).
    expect(find.text('Awaiting admin approval'), findsWidgets);
  });

  testWidgets('approve/reject actions are present per offer', (tester) async {
    await pumpPage(tester, requests: [approveRequest]);

    expect(find.text('Approve'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);
  });

  testWidgets('reject opens a reason dialog before any decision', (
    tester,
  ) async {
    await pumpPage(tester, requests: [approveRequest]);

    await tester.tap(find.text('Reject'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Rejection requires a reason'), findsOneWidget);
  });

  testWidgets('empty queue shows the no-offers state', (tester) async {
    await pumpPage(tester, requests: [campaignRequest]);

    expect(find.text('No offers awaiting approval'), findsOneWidget);
  });

  testWidgets('offers queue golden (Arabic)', (tester) async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
    setGoldenViewport(tester, size: const Size(800, 1200));

    await pumpPage(
      tester,
      requests: [approveRequest, publishRequest],
      locale: const Locale('ar'),
    );

    await expectLater(
      find.byType(AdminOffersApprovalPage),
      matchesGoldenFile('goldens/admin_offers_approval_ar.png'),
    );
  });

  group('offer request helpers', () {
    test('isOfferApprovalRequest filters types and states', () {
      expect(isOfferApprovalRequest(approveRequest), isTrue);
      expect(isOfferApprovalRequest(publishRequest), isTrue);
      expect(isOfferApprovalRequest(campaignRequest), isFalse);
      final decided = Map<String, dynamic>.from(approveRequest)
        ..['state'] = 'approved';
      expect(isOfferApprovalRequest(decided), isFalse);
    });

    test('offerRequestTitle falls back to code then short id', () {
      expect(offerRequestTitle(approveRequest), 'خصم 20% على البيتزا');
      final noTitle = Map<String, dynamic>.from(approveRequest)
        ..['payload'] = {'offer_id': 'offer-1', 'code': 'OFF20'};
      expect(offerRequestTitle(noTitle), 'OFF20');
      final bare = Map<String, dynamic>.from(approveRequest)
        ..['payload'] = {}
        ..['entity_id'] = 'offer-123456789';
      expect(offerRequestTitle(bare), 'offer-12');
    });

    test('offerRequestRegionId reads region_id then targets', () {
      expect(offerRequestRegionId(approveRequest), 'region-cairo');
      final viaTargets = Map<String, dynamic>.from(approveRequest)
        ..['payload'] = {
          'targets': ['region-giza'],
        };
      expect(offerRequestRegionId(viaTargets), 'region-giza');
      final none = Map<String, dynamic>.from(approveRequest)..['payload'] = {};
      expect(offerRequestRegionId(none), isNull);
    });
  });
}
