import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/financial/domain/entities/admin_financial_entities.dart';
import 'package:delwaqty/features/admin/financial/domain/repositories/admin_financial_repository.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_commission_topups_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _FakeRepo implements AdminFinancialRepository {
  List<AdminCommissionTopup> items = const [];
  Map<String, dynamic>? reviewed;
  Map<String, dynamic> reviewResult = {'ok': true, 'status': 'approved'};
  String? uploadedFor;

  @override
  Future<List<AdminCommissionTopup>> listCommissionTopups(
    String? status,
  ) async => items.where((e) => status == null || e.status == status).toList();

  @override
  Future<Map<String, dynamic>> reviewCommissionTopup(
    String topupId, {
    required bool approve,
    String? reason,
    num? approvedAmount,
    String? reviewProofPath,
  }) async {
    reviewed = {
      'id': topupId,
      'approve': approve,
      'reason': reason,
      'approvedAmount': approvedAmount,
      'reviewProofPath': reviewProofPath,
    };
    return reviewResult;
  }

  @override
  Future<String> commissionTopupProofUrl(String path) async =>
      'https://example.invalid/$path';

  @override
  Future<String> uploadCommissionTopupReply({
    required String topupId,
    required Uint8List bytes,
    required String contentType,
  }) async {
    uploadedFor = topupId;
    return 'owner-uid/replies/$topupId.jpg';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(_FakeRepo repo, {String locale = 'en', String? filter}) =>
    ProviderScope(
      overrides: [
        adminFinancialRepositoryProvider.overrideWithValue(repo),
        if (filter != null)
          adminCommissionTopupStatusFilterProvider.overrideWith(
            (ref) => filter,
          ),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale(locale),
        home: const AdminCommissionTopupsPage(),
      ),
    );

AdminCommissionTopup _topup({
  String id = 't1',
  String status = 'pending',
  double amount = 100,
  double? approvedAmount,
  String? reviewReason,
  String? proofPath,
  List<Map<String, dynamic>> priorClaims = const [],
}) => AdminCommissionTopup(
  id: id,
  merchantId: 'm1',
  merchantName: 'Topup One',
  amount: amount,
  reference: 'IP-12345',
  proofPath: proofPath,
  status: status,
  createdAt: '2026-11-30T10:00:00+02:00',
  approvedAmount: approvedAmount,
  reviewReason: reviewReason,
  priorClaims: priorClaims,
);

void main() {
  testWidgets(
    'pending rows show prior-claim warning and approve sends the credited amount',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _FakeRepo()
        ..items = [
          _topup(
            priorClaims: [
              {
                'id': 't0',
                'status': 'approved',
                'amount': 100,
                'approved_amount': 100,
              },
            ],
          ),
        ];
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      expect(find.text('Commission top-ups'), findsWidgets);
      expect(find.text('Topup One'), findsOneWidget);
      expect(find.textContaining('earlier reviewed request'), findsOneWidget);
      await tester.ensureVisible(find.text('Approve'));
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      // requested amount is prefilled; confirm without changes
      expect(find.text('Approve top-up'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
      await tester.pumpAndSettle();
      // the money action needs the explicit confirm step first
      expect(find.text('Confirm the review'), findsOneWidget);
      expect(repo.reviewed, isNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();
      expect(repo.reviewed?['approve'], true);
      expect(repo.reviewed?['approvedAmount'], 100);
      expect(repo.reviewed?['reviewProofPath'], isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('partial credit without a reason is refused client-side', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeRepo()..items = [_topup()];
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Approve'));
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '80');
    await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('reason'), findsWidgets);
    expect(repo.reviewed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'server INVALID_PROOF is shown as a retryable error, nothing lost',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _FakeRepo()
        ..items = [_topup()]
        ..reviewResult = {'ok': false, 'code': 'INVALID_PROOF'};
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Approve'));
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();
      // Known server codes show plain copy, never the raw code.
      expect(
        find.textContaining("The reply screenshot couldn't be verified"),
        findsOneWidget,
      );
      expect(find.textContaining('INVALID_PROOF'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reviewed rows show credited-versus-requested and the reason', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeRepo()
      ..items = [
        _topup(
          status: 'approved',
          approvedAmount: 80,
          reviewReason: 'received less',
        ),
      ];
    await tester.pumpWidget(_app(repo, filter: 'approved'));
    await tester.pumpAndSettle();
    expect(find.textContaining('80.00'), findsWidgets);
    expect(find.textContaining('Note: received less'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final locale in ['en', 'ar']) {
    testWidgets(
      'review dialog at 320x568, scale 2, 300dp inset ($locale): full rule, reachable buttons',
      (tester) async {
        tester.view.physicalSize = const Size(640, 1136);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final repo = _FakeRepo()..items = [_topup()];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              adminFinancialRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale(locale),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: const AdminCommissionTopupsPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(AdminCommissionTopupsPage)),
        );
        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.approve));
        await tester.pumpAndSettle();
        // Simulated keyboard inset (widget tests cannot open a real one).
        tester.view.viewInsets = const FakeViewPadding(bottom: 600);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byType(TextField).last,
          80,
          scrollable: find
              .descendant(
                of: find.byType(AlertDialog),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.enterText(find.byType(TextField).last, 'x');
        await tester.pumpAndSettle();
        final hint = find.text(l10n.commissionTopupReasonHint);
        expect(hint, findsOneWidget);
        // The rule is allowed 4 lines and shares no row with a counter, so
        // it is never ellipsized (real-font fit is checked in the renders).
        final field = tester.widget<TextField>(find.byType(TextField).last);
        expect(field.decoration?.helperMaxLines, 4);
        expect(field.buildCounter, isNotNull);
        final confirm = find.widgetWithText(FilledButton, l10n.approve).last;
        await tester.ensureVisible(confirm);
        await tester.pumpAndSettle();
        final r = tester.getRect(confirm);
        expect(r.bottom <= 568 - 300 + 0.5, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'proof viewer is not nested in a scroll view and has a bounded height',
    (tester) async {
      tester.view.physicalSize = const Size(640, 1136);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final repo = _FakeRepo()..items = [_topup(proofPath: 'merchant/p.jpg')];
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('View proof'));
      await tester.tap(find.text('View proof'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      final viewer = find.byType(InteractiveViewer);
      expect(viewer, findsOneWidget);
      expect(
        find.ancestor(of: viewer, matching: find.byType(SingleChildScrollView)),
        findsNothing,
      );
      expect(
        tester
                .getSize(
                  find
                      .ancestor(of: viewer, matching: find.byType(Column))
                      .first,
                )
                .height <=
            568 * 0.85 + 1,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
