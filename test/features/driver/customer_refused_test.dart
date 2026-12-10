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
    expect(find.text('Refusal recorded.'), findsOneWidget);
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

  testWidgets('a held response maps to zero paid and never promises payment', (
    tester,
  ) async {
    final result = CustomerRefusedResult.fromRow({
      'ok': true,
      'code': 'OK',
      'captain_compensation': 0,
      'captain_fee_paid': false,
      'captain_fee_held': true,
    });
    expect(result.recorded, isTrue);
    expect(result.captainCompensation, 0);
    expect(result.captainFeeHeld, isTrue);
    await tester.pumpWidget(
      _app(CustomerRefusedButton(onReport: (note) async => result)),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(
      find.text('Refusal recorded. The delivery fee is under review.'),
      findsOneWidget,
    );
    expect(find.textContaining('the platform pays'), findsNothing);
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
}
