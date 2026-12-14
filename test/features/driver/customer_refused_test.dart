import 'package:delwaqty/features/customer/delivery/domain/entities/customer_refused_result.dart';
import 'package:delwaqty/features/driver/presentation/widgets/customer_refused_button.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
  locale: locale,
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: Scaffold(body: Center(child: child)),
);

const _ok = CustomerRefusedResult(
  code: 'OK',
  recorded: true,
  feeCollected: true,
  deliveryFeeKept: 15,
  captainCompensation: 15,
);
const _already = CustomerRefusedResult(
  code: 'ALREADY_REPORTED',
  alreadyReported: true,
);
const _proven = CustomerRefusedResult(
  code: 'DELIVERY_PROVEN',
  deliveryProven: true,
);
// 1344: the trip is recorded and the fee waits on a decision. Nothing was paid.
const _held = CustomerRefusedResult(
  code: 'OK',
  recorded: true,
  feeCollected: true,
  deliveryFeeKept: 15,
  captainCompensation: 15,
  captainFeeHeld: true,
);
const _paid = CustomerRefusedResult(
  code: 'OK',
  recorded: true,
  feeCollected: true,
  deliveryFeeKept: 15,
  captainCompensation: 15,
  captainFeePaid: true,
);

void main() {
  testWidgets('the note is sent and the recorded answer stays on the screen', (
    tester,
  ) async {
    String? sent;
    var calls = 0;
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(
          onReport: (note) async {
            calls++;
            sent = note;
            return _ok;
          },
        ),
      ),
    );

    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(
      find.byType(TextField),
      '  customer shut the door  ',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(sent, 'customer shut the door');
    expect(find.textContaining('Recorded.'), findsOneWidget);
    // The answer replaces the button, so a second tap is not offered.
    expect(find.text('Customer refused the delivery'), findsNothing);
  });

  testWidgets('an empty note is sent as null, not as an empty string', (
    tester,
  ) async {
    String? sent = 'not called';
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(
          onReport: (note) async {
            sent = note;
            return _ok;
          },
        ),
      ),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(sent, isNull);
  });

  testWidgets('backing out sends nothing', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(
          onReport: (note) async {
            calls++;
            return _ok;
          },
        ),
      ),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('Customer refused the delivery'), findsOneWidget);
  });

  testWidgets('already reported reads as done, not as a failure', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(CustomerRefusedButton(onReport: (note) async => _already)),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already reported'), findsOneWidget);
    expect(find.textContaining('Could not'), findsNothing);
  });

  testWidgets('delivery proven says the delivery stands and offers no retry', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(CustomerRefusedButton(onReport: (note) async => _proven)),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(find.textContaining('counts as delivered'), findsOneWidget);
    expect(find.text('Customer refused the delivery'), findsNothing);
  });

  testWidgets('a refused report keeps the button and says so', (tester) async {
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(
          onReport: (note) async =>
              const CustomerRefusedResult(code: 'FORBIDDEN'),
        ),
      ),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not record'), findsOneWidget);
    expect(find.text('Customer refused the delivery'), findsOneWidget);
  });

  testWidgets('Arabic labels render', (tester) async {
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(onReport: (note) async => _ok),
        locale: const Locale('ar'),
      ),
    );
    expect(find.text('العميل رفض الاستلام'), findsOneWidget);
    await tester.tap(find.text('العميل رفض الاستلام'));
    await tester.pumpAndSettle();
    expect(find.text('تأكيد'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'تأكيد'));
    await tester.pumpAndSettle();
    expect(find.textContaining('اتسجل'), findsOneWidget);
  });

  testWidgets('a held fee promises nothing the platform may not pay', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(CustomerRefusedButton(onReport: (note) async => _held)),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(find.textContaining('held pending a decision'), findsOneWidget);
    // The defect this guards: the paid sentence says the fee is counted and the
    // platform pays it. On a held fee that is a promise the platform has not
    // made, and the captain only learns otherwise when the money is missing.
    // "is counted for you", not "counted for you": the held sentence itself
    // says the fee is *not* counted yet, and the finder has to tell them apart.
    expect(find.textContaining('is counted for you'), findsNothing);
    expect(find.textContaining('the platform pays it'), findsNothing);
    // The report still reads as done, and is not offered again.
    expect(find.text('Customer refused the delivery'), findsNothing);
    expect(find.textContaining('Could not'), findsNothing);
  });

  testWidgets('a paid fee keeps the sentence that is true', (tester) async {
    await tester.pumpWidget(
      _app(CustomerRefusedButton(onReport: (note) async => _paid)),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(find.textContaining('counted for you'), findsOneWidget);
    expect(find.textContaining('held pending a decision'), findsNothing);
  });

  testWidgets(
    'an answer with neither flag keeps the old line (pinned default)',
    (tester) async {
      // Until 1344 is installed the server sends neither flag. That path is
      // unchanged on purpose: this case stays green under the control that turns
      // the held case red, so it pins the default rather than proving the fix.
      await tester.pumpWidget(
        _app(
          CustomerRefusedButton(
            onReport: (note) async => const CustomerRefusedResult(
              code: 'OK',
              recorded: true,
              captainCompensation: 15,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Customer refused the delivery'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();
      expect(find.textContaining('counted for you'), findsOneWidget);
    },
  );

  testWidgets('a held fee reads as held in Arabic too', (tester) async {
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(onReport: (note) async => _held),
        locale: const Locale('ar'),
      ),
    );
    await tester.tap(find.text('العميل رفض الاستلام'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'تأكيد'));
    await tester.pumpAndSettle();
    expect(find.textContaining('متحجّزة'), findsOneWidget);
    expect(find.textContaining('بتتحسب لك والمنصة بتدفعها'), findsNothing);
  });

  group('the answer row carries the two flags', () {
    test('captain_fee_held is a state, not an amount', () {
      final held = CustomerRefusedResult.fromRow(const {
        'ok': true,
        'code': 'OK',
        'captain_compensation': 15,
        'captain_fee_paid': false,
        'captain_fee_held': true,
      });
      expect(held.captainFeeHeld, isTrue);
      expect(held.captainFeePaid, isFalse);
      expect(held.recorded, isTrue);
    });

    test('captain_fee_paid is read, and an absent pair stays false', () {
      final paid = CustomerRefusedResult.fromRow(const {
        'ok': true,
        'code': 'OK',
        'captain_fee_paid': true,
        'captain_fee_held': false,
      });
      expect(paid.captainFeePaid, isTrue);
      expect(paid.captainFeeHeld, isFalse);

      final old = CustomerRefusedResult.fromRow(const {
        'ok': true,
        'code': 'OK',
        'captain_compensation': 15,
      });
      expect(old.captainFeePaid, isFalse);
      expect(old.captainFeeHeld, isFalse);
    });
  });
}
