// The owner's follow-up screen: a row in each state the function can return,
// and a close that actually calls the owner function.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_handoff_followups_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../helpers/golden_harness.dart';

Map<String, dynamic> _list() => {
  'ok': true,
  'items': [
    {
      'order_id': 'aaaaaaaa-1111-4111-8111-111111111111',
      'amount': 120,
      'state': 'complaint',
      'complaint_reason': 'التاجر مش رد على التليفون',
      'complaint_side': 'driver',
      'delivered_at': '2026-12-07T10:00:00Z',
    },
    {
      'order_id': 'dddddddd-4444-4444-8444-444444444444',
      'amount': 75,
      'state': 'complaint',
      'complaint_reason': 'السواق مخدش الفلوس ومشي',
      'complaint_side': 'merchant',
      'delivered_at': '2026-12-07T11:00:00Z',
    },
    {
      'order_id': 'bbbbbbbb-2222-4222-8222-222222222222',
      'amount': 35.5,
      'state': 'merchant_confirmed',
      'delivered_at': '2026-12-06T09:00:00Z',
    },
    {
      'order_id': 'cccccccc-3333-4333-8333-333333333333',
      'amount': 20,
      'state': 'pending',
      'delivered_at': '2026-12-05T08:00:00Z',
    },
  ],
};

Widget _app(HandoffFollowupsApi api) => ProviderScope(
  overrides: [handoffFollowupsApiProvider.overrideWithValue(api)],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    // The AppBar title falls back to the test's box font without this; the app
    // ships Cairo, so a render without it is a render of the harness.
    theme: AppTheme.lightTheme().copyWith(
      appBarTheme: AppTheme.lightTheme().appBarTheme.copyWith(
        titleTextStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: Colors.black87,
        ),
      ),
    ),
    home: const AdminHandoffFollowupsPage(),
  ),
);

void main() {
  testWidgets('one row per state the function can return', (tester) async {
    await loadGoldenFonts(cairoWeights: const [400, 700]);
    // The engine answers a font registration with a 'fonts_change' system message, which schedules
    // a relayout frame on every paragraph. That message arrives on the real event loop, so it is
    // drained here while a tester can still pump; left alone it lands after the tree is disposed
    // and the scheduler reports an animation still running.
    await drainSystemFontsChange(tester);
    setGoldenViewport(tester);
    final api = HandoffFollowupsApi(call: (_, _) async => _list());
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    // The three states 533's function can hand back: a complaint, a handoff one
    // side confirmed and the other left, and one nobody touched.
    expect(find.text('طلب aaaaaaaa'), findsOneWidget);
    expect(find.text('طلب bbbbbbbb'), findsOneWidget);
    expect(find.text('طلب cccccccc'), findsOneWidget);
    expect(find.text('التاجر مش رد على التليفون'), findsOneWidget);
    // The owner reads a sentence, never the server's own state name.
    expect(find.textContaining('merchant_confirmed'), findsNothing);
    expect(find.textContaining('التاجر أكد، مستنيين السواق'), findsOneWidget);
  });

  testWidgets('each complaint names its side, and only its side', (
    tester,
  ) async {
    final api = HandoffFollowupsApi(call: (_, _) async => _list());
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    // Two complaints, two different reporters. Before 1395's list
    // returned the side, these two cards were identical but for the
    // reason text - the owner could not tell who was reporting whom.
    expect(find.text('الشكوى من الكابتن'), findsOneWidget);
    expect(find.text('الشكوى من التاجر'), findsOneWidget);
    expect(find.text('السواق مخدش الفلوس ومشي'), findsOneWidget);
    // The server's own side names never reach the screen.
    expect(find.textContaining('complaint_side'), findsNothing);
    expect(find.text('driver'), findsNothing);
    expect(find.text('merchant'), findsNothing);
    // Exactly one of each: the rows with no complaint (bbbbbbbb,
    // cccccccc) name no side.
    expect(find.textContaining('الشكوى من'), findsNWidgets(2));
  });

  test('fromJson carries the complaining side, and its absence', () {
    final withSide = HandoffFollowup.fromJson({
      'order_id': 'aaaaaaaa-1111-4111-8111-111111111111',
      'state': 'complaint',
      'amount': 120,
      'complaint_reason': 'التاجر مش رد على التليفون',
      'complaint_side': 'driver',
    });
    expect(withSide.complaintSide, 'driver');

    // A row nobody complained about: the list returns the side as null,
    // and an older payload without the key reads the same way.
    final nullSide = HandoffFollowup.fromJson({
      'order_id': 'bbbbbbbb-2222-4222-8222-222222222222',
      'state': 'merchant_confirmed',
      'amount': 35.5,
      'complaint_side': null,
    });
    expect(nullSide.complaintSide, isNull);
    final noKey = HandoffFollowup.fromJson({
      'order_id': 'cccccccc-3333-4333-8333-333333333333',
      'state': 'pending',
      'amount': 20,
    });
    expect(noKey.complaintSide, isNull);
  });

  testWidgets('the follow-up list, as the owner sees it', (tester) async {
    await loadGoldenFonts(cairoWeights: const [400, 700]);
    await drainSystemFontsChange(tester);
    setGoldenViewport(tester);
    final api = HandoffFollowupsApi(call: (_, _) async => _list());
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    // The side line is the point of the render: both complaint cards
    // must say who complained, in the owner's language.
    expect(find.text('الشكوى من الكابتن'), findsOneWidget);
    expect(find.text('الشكوى من التاجر'), findsOneWidget);
    await expectLater(
      find.byType(AdminHandoffFollowupsPage),
      matchesGoldenFile('goldens/admin_handoff_followups_ar.png'),
    );
  });

  testWidgets('closing a row calls the owner function with the note', (
    tester,
  ) async {
    final calls = <String>[];
    final api = HandoffFollowupsApi(
      call: (name, params) async {
        calls.add(
          '$name ${params['p_order_id'] ?? ''} ${params['p_notes'] ?? ''}',
        );
        return name == 'owner_resolve_handoff' ? {'ok': true} : _list();
      },
    );
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    await tester.tap(find.text('إغلاق المتابعة').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'اتكلمنا مع الطرفين');
    await tester.tap(find.widgetWithText(FilledButton, 'تأكيد'));
    await tester.pumpAndSettle();

    expect(
      calls.any(
        (c) =>
            c.startsWith(
              'owner_resolve_handoff aaaaaaaa-1111-4111-8111-111111111111',
            ) &&
            c.contains('اتكلمنا مع الطرفين'),
      ),
      isTrue,
      reason: 'the close has to carry the row it closes and the note typed',
    );
  });

  testWidgets('an open obligation keeps the row and says why, in Arabic', (
    tester,
  ) async {
    const refusal =
        'الطلب عليه مستحقات مفتوحة. اقفل المستحق الأول وبعدين اقفل المتابعة.';
    final api = HandoffFollowupsApi(
      call: (name, _) async => name == 'owner_resolve_handoff'
          ? {
              'ok': false,
              'code': 'OBLIGATION_OPEN',
              'message_ar': refusal,
              'message_en': 'This order still has an open obligation.',
            }
          : _list(),
    );
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    await tester.tap(find.text('إغلاق المتابعة').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'حاولنا نقفل');
    await tester.tap(find.widgetWithText(FilledButton, 'تأكيد'));
    await tester.pumpAndSettle();

    // The server's own sentence, not a generic error.
    expect(find.text(refusal), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'تأكيد'));
    await tester.pumpAndSettle();

    expect(find.text('طلب aaaaaaaa'), findsOneWidget);
    expect(find.text('إغلاق المتابعة'), findsWidgets);
  });

  testWidgets('a refused list read shows retry, not an empty inbox', (
    tester,
  ) async {
    final refusal = Completer<Object?>();
    final api = HandoffFollowupsApi(call: (_, _) => refusal.future);
    await tester.pumpWidget(_app(api));
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AdminHandoffFollowupsPage)),
      listen: false,
    );
    refusal.complete({'ok': false, 'code': 'NOT_AUTHORIZED'});
    await tester.pump();
    final state = container.read(handoffFollowupsProvider);
    expect(state.hasError, isTrue);
    expect(state.isLoading, isFalse);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminHandoffFollowupsPage)),
    );
    expect(find.text(l10n.retry), findsOneWidget);
    expect(find.text(l10n.handoffFollowupsEmpty), findsNothing);
  });
}
