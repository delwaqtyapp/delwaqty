import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/sanctions/data/merchant_penalties_admin_api.dart';
import 'package:delwaqty/features/admin/sanctions/presentation/pages/admin_merchant_penalties_page.dart';
import 'package:delwaqty/features/driver/data/captain_penalty_claims_api.dart';
import 'package:delwaqty/features/driver/presentation/widgets/captain_compensations_section.dart';
import 'package:delwaqty/features/provider/financial/data/merchant_penalties_api.dart';
import 'package:delwaqty/features/provider/financial/domain/entities/merchant_penalty.dart';
import 'package:delwaqty/features/provider/financial/presentation/pages/merchant_penalties_page.dart';
import 'package:delwaqty/features/provider/financial/presentation/widgets/merchant_penalty_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Widget penaltyTestApp(Widget home, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme(),
        home: home,
      ),
    );

MerchantPenalty penaltyWith({
  String state = 'pending_ack',
  DateTime? ackDeadlineAt,
}) => MerchantPenalty(
  id: 'pen-1',
  orderId: 'ord-42',
  kind: 'cancel_after_arrival',
  amount: 150,
  currency: 'EGP',
  state: state,
  createdAt: DateTime(2026, 12, 12, 10),
  ackDeadlineAt: ackDeadlineAt,
);

void main() {
  testWidgets(
    'escalated fine: objection stays reachable, acknowledgement does not',
    (tester) async {
      String? objectedNote;
      await tester.pumpWidget(
        penaltyTestApp(
          Scaffold(
            body: MerchantPenaltyCard(
              penalty: penaltyWith(state: 'escalated'),
              onAck: (_) async =>
                  const MerchantPenaltyActionResult(ok: true, code: 'EXECUTED'),
              onObject: (_, note) async {
                objectedNote = note;
                return const MerchantPenaltyActionResult(
                  ok: true,
                  code: 'ESCALATED_OBJECTION_RECORDED',
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('قيد مراجعة الإدارة بعد انتهاء مهلة التأكيد'),
        findsOneWidget,
      );
      // The decision is the admin's now: no acknowledgement affordance.
      expect(find.text('تأكيد الغرامة'), findsNothing);
      // But the merchant's objection is recorded on the row being
      // decided (1384), so the objection action must stay reachable.
      expect(find.text('اعتراض'), findsOneWidget);
      await tester.tap(find.text('اعتراض'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'الكابتن ما وصلش');
      await tester.tap(find.text('إرسال الاعتراض'));
      await tester.pumpAndSettle();
      expect(objectedNote, 'الكابتن ما وصلش');
      expect(find.text('اتسجّل اعتراضك وهيتراجع مع التصعيد'), findsOneWidget);
    },
  );

  testWidgets('pending fine shows remaining ack time', (tester) async {
    final deadline = DateTime(2026, 12, 14, 10);
    await tester.pumpWidget(
      penaltyTestApp(
        Scaffold(
          body: MerchantPenaltyCard(
            penalty: penaltyWith(ackDeadlineAt: deadline),
            now: DateTime(2026, 12, 14, 4, 30),
            onAck: (_) async =>
                const MerchantPenaltyActionResult(ok: true, code: 'EXECUTED'),
            onObject: (_, _) async =>
                const MerchantPenaltyActionResult(ok: true, code: 'DISPUTED'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('متبقي 5 ساعة و30 دقيقة للتأكيد أو الاعتراض'),
      findsOneWidget,
    );
    expect(find.text('مستنية تأكيدك'), findsOneWidget);
  });

  testWidgets('confirm button calls merchant_ack_merchant_penalty', (
    tester,
  ) async {
    final calls = <(String, Map<String, dynamic>)>[];
    final api = MerchantPenaltiesApi(
      call: (name, params) async {
        calls.add((name, params));
        if (name == 'merchant_my_penalties') {
          return [
            {
              'id': 'pen-1',
              'order_id': 'ord-42',
              'kind': 'cancel_after_arrival',
              'amount': 150,
              'currency': 'EGP',
              'state': 'pending_ack',
              'created_at': '2026-12-12T10:00:00Z',
              'ack_deadline_at': '2027-01-01T10:00:00Z',
            },
          ];
        }
        return {'ok': true, 'code': 'EXECUTED'};
      },
    );

    await tester.pumpWidget(
      penaltyTestApp(
        const MerchantPenaltiesPage(),
        overrides: [merchantPenaltiesApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('تأكيد الغرامة'));
    await tester.pumpAndSettle();
    // Confirmation dialog: its confirm button carries the same label.
    await tester.tap(find.text('تأكيد الغرامة').last);
    await tester.pumpAndSettle();

    expect(
      calls.where((c) => c.$1 == 'merchant_ack_merchant_penalty'),
      hasLength(1),
    );
    expect(
      calls
          .firstWhere((c) => c.$1 == 'merchant_ack_merchant_penalty')
          .$2['p_penalty_id'],
      'pen-1',
    );
    expect(find.text('اتنفذت الغرامة'), findsOneWidget);
  });

  testWidgets('captain section shows escalated compensation state', (
    tester,
  ) async {
    final api = CaptainPenaltyClaimsApi(
      call: (name, params) async {
        expect(name, 'captain_my_penalty_claims');
        return [
          {
            'id': 'claim-1',
            'order_id': 'ord-42',
            'kind': 'cancel_after_arrival',
            'amount': 105,
            'currency': 'EGP',
            'state': 'escalated',
            'created_at': '2026-12-12T10:00:00Z',
            'escalated_at': '2026-12-12T22:00:00Z',
          },
        ];
      },
    );

    await tester.pumpWidget(
      penaltyTestApp(
        const Scaffold(body: CaptainCompensationsSection()),
        overrides: [captainPenaltyClaimsApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('تعويضات إلغاء بعد وصولك'), findsOneWidget);
    expect(
      find.text('قيد مراجعة الإدارة بعد انتهاء مهلة تأكيد التاجر'),
      findsOneWidget,
    );
    expect(find.textContaining('105'), findsOneWidget);
  });

  testWidgets('admin queue shows escalation evidence and decides', (
    tester,
  ) async {
    final calls = <(String, Map<String, dynamic>)>[];
    final api = MerchantPenaltiesAdminApi(
      call: (name, params) async {
        calls.add((name, params));
        if (name == 'admin_list_merchant_penalties') {
          return [
            {
              'id': 'pen-9',
              'order_id': 'ord-42',
              'merchant_name': 'محل النور',
              'reason': 'merchant_cancelled',
              'accepted_distance_km': 1.2,
              'arrival_distance_m': 40,
              'state': 'escalated',
              'amount': 150,
              'captain_share': 105,
              'platform_share': 45,
              'currency': 'EGP',
              'created_at': '2026-12-12T10:00:00Z',
              'ack_deadline_at': '2026-12-12T22:00:00Z',
              'escalated_at': '2026-12-12T22:05:00Z',
              'escalation_evidence': {
                'order_id': 'ord-42',
                'amount': 150,
                'ack_deadline_at': '2026-12-12T22:00:00Z',
                'notifications': [
                  {'event': 'cancel_after_arrival'},
                  {'event': 'cancel_after_arrival_escalated'},
                ],
              },
            },
          ];
        }
        // Server contract (1384): a recorded accept answers EXECUTED.
        return {'ok': true, 'code': 'EXECUTED'};
      },
      readAckTimeoutHours: () async => 12,
    );

    await tester.pumpWidget(
      penaltyTestApp(
        const AdminMerchantPenaltiesPage(),
        overrides: [merchantPenaltiesAdminApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('المهلة الحالية: 12 ساعة'), findsOneWidget);

    await tester.tap(find.text('مصعّدة'));
    await tester.pumpAndSettle();
    expect(
      calls.any(
        (c) =>
            c.$1 == 'admin_list_merchant_penalties' &&
            c.$2['p_state'] == 'escalated',
      ),
      isTrue,
    );
    expect(find.text('أدلة التصعيد'), findsOneWidget);
    // The admin decides knowing which shop, why, and how close the
    // captain was - and the evidence reads labeled, not as a raw dump.
    expect(find.text('محل النور'), findsOneWidget);
    expect(find.text('40 متر'), findsOneWidget);
    expect(find.text('إجمالي الغرامة'), findsWidgets);
    expect(
      find.text('cancel_after_arrival، cancel_after_arrival_escalated'),
      findsOneWidget,
    );
    expect(find.text('cancel_after_arrival: 12'), findsNothing);

    await tester.ensureVisible(find.text('قبول الغرامة').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('قبول الغرامة').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();

    final decide = calls.firstWhere(
      (c) => c.$1 == 'admin_decide_merchant_penalty',
    );
    expect(decide.$2['p_penalty_id'], 'pen-9');
    expect(decide.$2['p_decision'], 'accept');
    expect(find.text('اتسجّل القرار'), findsOneWidget);
  });
}
