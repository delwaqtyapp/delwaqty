// The owner's follow-up screen: a row in each state the function can return,
// and a close that actually calls the owner function.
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
      'complaint_reason': 'السواق مش رد على التليفون',
      'delivered_at': '2026-12-07T10:00:00Z',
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
    setGoldenViewport(tester, size: const Size(390, 844));
    final api = HandoffFollowupsApi(call: (_, _) async => _list());
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    // The three states 533's function can hand back: a complaint, a handoff one
    // side confirmed and the other left, and one nobody touched.
    expect(find.text('طلب aaaaaaaa'), findsOneWidget);
    expect(find.text('طلب bbbbbbbb'), findsOneWidget);
    expect(find.text('طلب cccccccc'), findsOneWidget);
    expect(find.text('السواق مش رد على التليفون'), findsOneWidget);
    // The owner reads a sentence, never the server's own state name.
    expect(find.textContaining('merchant_confirmed'), findsNothing);
    expect(find.textContaining('التاجر أكد، مستنيين السواق'), findsOneWidget);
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

    // The row is still there: a refusal does not close anything.
    expect(find.text('طلب aaaaaaaa'), findsOneWidget);
    expect(find.text('إغلاق المتابعة'), findsWidgets);
  });
}
