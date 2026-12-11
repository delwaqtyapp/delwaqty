// What the complaint action has to be there for, and what it must not do.
//
// 1122's whole point is a captain who confirmed the handoff and was not paid,
// and a merchant stuck the same way. The action used to be driver-only and
// used to disappear the moment the driver confirmed, so the one person the
// case exists for could not reach it. And it called the driver's function, so
// a merchant who did reach it got NOT_FOUND. Both are asserted here against
// the server's own rule: a settled handoff refuses a complaint.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/pending_handoffs.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

const _complain = 'بلّغ عن مشكلة';

Map<String, dynamic> _one(
  String role, {
  required String state,
  bool mine = true,
}) => {
  'ok': true,
  'items': [
    {
      'order_id': 'o-1',
      'order_ref': 'ABCD1234',
      'amount': 20,
      'state': state,
      'role': role,
      'my_confirmed': mine,
      'merchant_id': 'm1',
      'merchant_name': 'Alpha Mart',
    },
  ],
};

Widget _app(DirectPaymentsApi api, {bool scoped = true}) => ProviderScope(
  overrides: [directPaymentsApiProvider.overrideWithValue(api)],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme(),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: scoped
            ? const PendingHandoffsSection(merchantId: 'm1')
            : const PendingHandoffsSection(),
      ),
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a merchant who confirmed can still report a problem', (
    tester,
  ) async {
    final api = DirectPaymentsApi(
      call: (_, _) async => _one('merchant', state: 'merchant_confirmed'),
    );
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    expect(find.text(_complain), findsOneWidget);
  });

  testWidgets('a captain who confirmed can still report a problem', (
    tester,
  ) async {
    final api = DirectPaymentsApi(
      call: (_, _) async => _one('driver', state: 'driver_confirmed'),
    );
    await tester.pumpWidget(_app(api, scoped: false));
    await tester.pumpAndSettle();

    // The row says it is waiting for the other side; the report stays reachable
    // because waiting is exactly the state a captain gets stuck in.
    expect(find.text(_complain), findsOneWidget);
  });

  testWidgets(
    'a settled handoff offers no report, because the server refuses',
    (tester) async {
      final api = DirectPaymentsApi(
        call: (_, _) async => _one('merchant', state: 'both_confirmed'),
      );
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();

      expect(find.text(_complain), findsNothing);
    },
  );

  testWidgets('a merchant complaint calls the merchant function', (
    tester,
  ) async {
    final names = <String>[];
    final api = DirectPaymentsApi(
      call: (name, _) async {
        names.add(name);
        return _one('merchant', state: 'merchant_confirmed');
      },
    );
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    await tester.tap(find.text(_complain));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'السواق مش رد');
    await tester.tap(find.widgetWithText(FilledButton, _complain));
    await tester.pumpAndSettle();

    expect(names, contains('merchant_file_handoff_complaint'));
    expect(
      names,
      isNot(contains('driver_file_handoff_complaint')),
      reason: 'the driver function answers a merchant with NOT_FOUND',
    );
  });
}
