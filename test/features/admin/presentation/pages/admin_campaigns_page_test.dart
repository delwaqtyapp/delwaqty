import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/_shared/campaigns/domain/entities/campaign.dart';
import 'package:delwaqty/features/_shared/campaigns/domain/entities/managed_campaign.dart';
import 'package:delwaqty/features/_shared/campaigns/presentation/campaign_providers.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_campaigns_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

void main() {
  final pendingCampaign = ManagedCampaign(
    id: 'camp-pending',
    code: 'prv_banner_1',
    campaignType: CampaignType.promotion,
    priority: CampaignPriority.normal,
    nameAr: 'خصم المطعم',
    status: CampaignStatus.pendingReview,
    regionId: 'region-cairo',
    regionNameAr: 'القاهرة',
    createdAt: DateTime(2026, 12, 4),
  );
  final approvedCampaign = ManagedCampaign(
    id: 'camp-approved',
    code: 'adm_banner_1',
    campaignType: CampaignType.promotion,
    priority: CampaignPriority.normal,
    nameAr: 'عرض الجمعة',
    status: CampaignStatus.approved,
    createdAt: DateTime(2026, 12, 4),
  );

  Map<String, dynamic> pendingRequestFor(String campaignId) =>
      <String, dynamic>{
        'id': 'req-1',
        'request_type': 'campaign_approve',
        'entity_type': 'campaign',
        'entity_id': campaignId,
        'payload': {'campaign_id': campaignId, 'name_ar': 'خصم المطعم'},
        'requested_by': 'merchant-user',
        'state': 'pending',
        'created_at': '2026-12-04T10:00:00Z',
      };

  Future<void> pumpPage(WidgetTester tester) async {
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
          adminCampaignsProvider.overrideWith(
            (ref) async => [pendingCampaign, approvedCampaign],
          ),
          pendingApprovalsProvider.overrideWith(
            (ref) async => [pendingRequestFor('camp-pending')],
          ),
          campaignMediaUrlProvider.overrideWith((ref, path) async => null),
          supabaseClientProvider.overrideWithValue(client),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: AdminCampaignsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders campaign titles with status badges', (tester) async {
    await pumpPage(tester);

    expect(find.text('خصم المطعم'), findsOneWidget);
    expect(find.text('عرض الجمعة'), findsOneWidget);
    expect(find.text('Pending review'), findsOneWidget);
  });

  testWidgets(
    'pending-review campaign shows approve/reject (mockup screen 5)',
    (tester) async {
      await pumpPage(tester);

      expect(find.text('Approve banner'), findsOneWidget);
      expect(find.text('Reject banner'), findsOneWidget);
      // The approved campaign offers Publish now instead of approve.
      expect(find.text('Publish Now'), findsOneWidget);
    },
  );

  testWidgets('reject opens a reason dialog before any decision', (
    tester,
  ) async {
    await pumpPage(tester);

    await tester.tap(find.text('Reject banner'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Rejection requires a reason'), findsOneWidget);
  });

  testWidgets('approve opens the confirm dialog', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.text('Approve banner'));
    await tester.pumpAndSettle();

    // ConfirmDialog confirm button carries the approveRequest label.
    expect(find.text('Approve'), findsOneWidget);
  });

  testWidgets('offers-queue entry point is present', (tester) async {
    await pumpPage(tester);

    expect(find.byTooltip('Offers approvals'), findsOneWidget);
    expect(find.byIcon(Icons.fact_check_outlined), findsOneWidget);
  });

  group('pendingCampaignApprovalRequest', () {
    test('matches by entity_id', () {
      final found = pendingCampaignApprovalRequest([
        pendingRequestFor('camp-pending'),
      ], 'camp-pending');
      expect(found?['id'], 'req-1');
    });

    test('matches by payload campaign_id when entity_id differs', () {
      final request = pendingRequestFor('camp-pending')
        ..['entity_id'] = 'something-else';
      final found = pendingCampaignApprovalRequest([request], 'camp-pending');
      expect(found?['id'], 'req-1');
    });

    test('skips decided requests and other types', () {
      final decided = pendingRequestFor('camp-pending')..['state'] = 'approved';
      final other = pendingRequestFor('camp-pending')
        ..['request_type'] = 'offer_approve';
      expect(
        pendingCampaignApprovalRequest([decided, other], 'camp-pending'),
        isNull,
      );
    });

    test('returns null when nothing matches', () {
      expect(
        pendingCampaignApprovalRequest([
          pendingRequestFor('camp-pending'),
        ], 'camp-other'),
        isNull,
      );
    });
  });
}
