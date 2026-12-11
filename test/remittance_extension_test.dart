// The one-hour remittance extension (749) on 854's obligation lists: the
// captain asks, the shop grants, and every refusal is a sentence - never
// a success message. The server owns the rules (pending request only,
// before the deadline, once a day); these tests pin that the client sends
// the right RPC with the obligation id and reads the answer honestly.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/remittance_extensions.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Map<String, dynamic> _row({
  String nameKey = 'captain_name',
  String state = 'awaiting_handover',
  int minutes = 95,
  String? requestedAt,
}) => {
  'obligation_id': 'ob-1',
  'order_id': 'o-1',
  'order_ref': 'ABCD1234',
  nameKey: nameKey == 'captain_name' ? 'كابتن سامى' : 'محل النور',
  'amount': 250,
  'currency': 'EGP',
  'owed_to': 'merchant',
  'status': 'open',
  'state': state,
  'minutes_until_due': minutes,
  'due_at': '2026-12-11T21:00:00+02:00',
  'driver_confirmed_at': null,
  'merchant_confirmed_at': null,
  'extension_requested_at': requestedAt,
};

Widget _app(DirectPaymentsApi api, Widget child) => ProviderScope(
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
        child: child,
      ),
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('obligation rows parse both name columns and the pending flag', () {
    final shop = OpenObligation.fromRow(
      _row(requestedAt: '2026-12-11T19:30:00+02:00'),
      nameKey: 'captain_name',
    );
    expect(shop.counterpartName, 'كابتن سامى');
    expect(shop.extensionPending, isTrue);
    expect(shop.overdue, isFalse);
    final captain = OpenObligation.fromRow(
      _row(nameKey: 'merchant_name', state: 'overdue_captain', minutes: -5),
      nameKey: 'merchant_name',
    );
    expect(captain.counterpartName, 'محل النور');
    expect(captain.extensionPending, isFalse);
    expect(captain.overdue, isTrue);
  });

  test('a non-list obligations answer is a failure, not an empty list', () {
    final api = DirectPaymentsApi(call: (n, p) async => {'ok': true});
    expect(
      api.merchantObligations(merchantId: 'm1'),
      throwsA(
        isA<DirectPaymentException>().having(
          (e) => e.code,
          'code',
          'INVALID_RESPONSE',
        ),
      ),
    );
    expect(api.captainObligations(), throwsA(isA<DirectPaymentException>()));
  });

  testWidgets('shop grants a pending request; the new deadline reloads', (
    tester,
  ) async {
    final calls = <String>[];
    var granted = false;
    final api = DirectPaymentsApi(
      userId: () => 'u1',
      call: (name, params) async {
        calls.add(name);
        if (name == 'merchant_list_open_obligations') {
          expect(params, {'p_merchant_id': 'm1'});
          return [
            _row(
              requestedAt: granted ? null : '2026-12-11T19:30:00+02:00',
              minutes: granted ? 155 : 95,
            ),
          ];
        }
        if (name == 'merchant_grant_remittance_extension') {
          expect(params, {'p_obligation_id': 'ob-1'});
          granted = true;
          return {'ok': true, 'new_due_at': '2026-12-11T22:00:00+02:00'};
        }
        return {'ok': true};
      },
    );
    await tester.pumpWidget(
      _app(
        api,
        const RemittanceObligationsSection(
          actor: RemittanceActor.merchant,
          merchantId: 'm1',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('الكابتن طلب ساعة زيادة على الميعاد ده.'), findsOneWidget);
    await tester.tap(find.text('الموافقة على تمديد ساعة'));
    await tester.pumpAndSettle();
    // The confirm dialog names the money before anything is sent.
    expect(calls, isNot(contains('merchant_grant_remittance_extension')));
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();
    expect(calls, contains('merchant_grant_remittance_extension'));
    expect(find.textContaining('اتمددت المهلة ساعة'), findsOneWidget);
    // Reloaded from the server: no pending request, 155 minutes left.
    expect(
      find.text('الكابتن ما طلبش تمديد على الالتزام ده.'),
      findsOneWidget,
    );
    expect(find.textContaining('باقى 155 دقيقة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shop sees no grant button without a pending request', (
    tester,
  ) async {
    final api = DirectPaymentsApi(
      userId: () => 'u1',
      call: (name, params) async => [_row()],
    );
    await tester.pumpWidget(
      _app(
        api,
        const RemittanceObligationsSection(
          actor: RemittanceActor.merchant,
          merchantId: 'm1',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('الموافقة على تمديد ساعة'), findsNothing);
    expect(
      find.text('الكابتن ما طلبش تمديد على الالتزام ده.'),
      findsOneWidget,
    );
  });

  testWidgets('captain asks; a refusal is a sentence, never success', (
    tester,
  ) async {
    var asked = false;
    final api = DirectPaymentsApi(
      userId: () => 'u2',
      call: (name, params) async {
        if (name == 'captain_open_obligations') {
          return [_row(nameKey: 'merchant_name')];
        }
        if (name == 'driver_request_remittance_extension') {
          expect(params, {'p_obligation_id': 'ob-1'});
          asked = true;
          return {
            'ok': false,
            'code': 'EXTENSION_ALREADY_REQUESTED_TODAY',
          };
        }
        return {'ok': true};
      },
    );
    await tester.pumpWidget(
      _app(
        api,
        const RemittanceObligationsSection(actor: RemittanceActor.driver),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('المحل: محل النور'), findsOneWidget);
    await tester.tap(find.text('طلب تمديد ساعة من المحل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();
    expect(asked, isTrue);
    expect(find.textContaining('طلبت تمديد النهاردة خلاص'), findsOneWidget);
    expect(find.textContaining('اتبعت الطلب للمحل'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('captain with a pending request waits, no second ask', (
    tester,
  ) async {
    final api = DirectPaymentsApi(
      userId: () => 'u2',
      call: (name, params) async => [
        _row(
          nameKey: 'merchant_name',
          requestedAt: '2026-12-11T19:30:00+02:00',
        ),
      ],
    );
    await tester.pumpWidget(
      _app(
        api,
        const RemittanceObligationsSection(actor: RemittanceActor.driver),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('طلب تمديد ساعة من المحل'), findsNothing);
    expect(find.textContaining('مستنى موافقة المحل'), findsOneWidget);
  });

  testWidgets('overdue obligation offers no extension on either side', (
    tester,
  ) async {
    for (final actor in RemittanceActor.values) {
      final api = DirectPaymentsApi(
        userId: () => 'u3',
        call: (name, params) async => [
          _row(
            nameKey: actor == RemittanceActor.merchant
                ? 'captain_name'
                : 'merchant_name',
            state: 'overdue_captain',
            minutes: -30,
            requestedAt: '2026-12-11T18:00:00+02:00',
          ),
        ],
      );
      await tester.pumpWidget(
        _app(api, RemittanceObligationsSection(actor: actor, merchantId: 'm1')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FilledButton), findsNothing);
      expect(find.textContaining('الميعاد عدى'), findsWidgets);
    }
  });

  testWidgets('a failed load is a retry line, not an empty list', (
    tester,
  ) async {
    var fail = true;
    final api = DirectPaymentsApi(
      userId: () => 'u1',
      call: (name, params) async {
        if (fail) throw const DirectPaymentException('INVALID_RESPONSE');
        return [_row(requestedAt: '2026-12-11T19:30:00+02:00')];
      },
    );
    await tester.pumpWidget(
      _app(
        api,
        const RemittanceObligationsSection(
          actor: RemittanceActor.merchant,
          merchantId: 'm1',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('معرفناش نحمّل التزامات تسليم الكاش.'),
      findsOneWidget,
    );
    fail = false;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.text('الموافقة على تمديد ساعة'), findsOneWidget);
  });

  testWidgets('no obligations renders nothing', (tester) async {
    final api = DirectPaymentsApi(
      userId: () => 'u1',
      call: (name, params) async => const [],
    );
    await tester.pumpWidget(
      _app(
        api,
        const RemittanceObligationsSection(
          actor: RemittanceActor.merchant,
          merchantId: 'm1',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
