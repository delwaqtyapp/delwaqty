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
  captainAmount: 15,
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
  testWidgets('the note and the fee answer are sent, and the answer stays', (
    tester,
  ) async {
    String? sent;
    bool? sentFee;
    var calls = 0;
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(
          onReport: (note, feeCollected) async {
            calls++;
            sent = note;
            sentFee = feeCollected;
            return _ok;
          },
        ),
      ),
    );

    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Did you collect the delivery fee in cash?'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField),
      '  customer shut the door  ',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Yes, I collected it'));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(sent, 'customer shut the door');
    expect(sentFee, isTrue);
    expect(find.textContaining('Recorded.'), findsOneWidget);
    // The answer replaces the button, so a second tap is not offered.
    expect(find.text('Customer refused the delivery'), findsNothing);
  });

  testWidgets('the fee was not collected: false is sent and the fee is the '
      'platform\'s', (tester) async {
    bool? sentFee;
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(
          onReport: (note, feeCollected) async {
            sentFee = feeCollected;
            return const CustomerRefusedResult(
              code: 'OK',
              recorded: true,
              captainAmount: 15,
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(OutlinedButton, 'No, they did not pay'),
    );
    await tester.pumpAndSettle();

    expect(sentFee, isFalse);
    expect(find.textContaining('the platform covers'), findsOneWidget);
  });

  testWidgets('an empty note is sent as null, not as an empty string', (
    tester,
  ) async {
    String? sent = 'not called';
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(
          onReport: (note, feeCollected) async {
            sent = note;
            return _ok;
          },
        ),
      ),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Yes, I collected it'));
    await tester.pumpAndSettle();
    expect(sent, isNull);
  });

  testWidgets('backing out sends nothing', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(
          onReport: (note, feeCollected) async {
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
      _app(CustomerRefusedButton(onReport: (note, feeCollected) async => _already)),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Yes, I collected it'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already reported'), findsOneWidget);
    expect(find.textContaining('Could not'), findsNothing);
  });

  testWidgets('delivery proven says the delivery stands and offers no retry', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(CustomerRefusedButton(onReport: (note, feeCollected) async => _proven)),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Yes, I collected it'));
    await tester.pumpAndSettle();
    expect(find.textContaining('counts as delivered'), findsOneWidget);
    expect(find.text('Customer refused the delivery'), findsNothing);
  });

  testWidgets('a refused report keeps the button and says so', (tester) async {
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(
          onReport: (note, feeCollected) async =>
              const CustomerRefusedResult(code: 'FORBIDDEN'),
        ),
      ),
    );
    await tester.tap(find.text('Customer refused the delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Yes, I collected it'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not record'), findsOneWidget);
    expect(find.text('Customer refused the delivery'), findsOneWidget);
  });

  testWidgets('Arabic labels render, both fee answers included', (tester) async {
    await tester.pumpWidget(
      _app(
        CustomerRefusedButton(onReport: (note, feeCollected) async => _ok),
        locale: const Locale('ar'),
      ),
    );
    expect(find.text('العميل رفض الاستلام'), findsOneWidget);
    await tester.tap(find.text('العميل رفض الاستلام'));
    await tester.pumpAndSettle();
    expect(find.text('استلمت رسوم التوصيل كاش؟'), findsOneWidget);
    expect(find.text('أيوه، استلمتها'), findsOneWidget);
    expect(find.text('لأ، مدفعتش'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'أيوه، استلمتها'));
    await tester.pumpAndSettle();
    expect(find.textContaining('اتسجل'), findsOneWidget);
  });
}
