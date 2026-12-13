import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/withdraw_confirm_dialog.dart';

Widget _app({required String loc, required void Function(bool) onResult}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale(loc),
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () async {
              final ok = await showWithdrawConfirmDialog(
                context,
                title: 'Request payout',
                amount: 1000,
              );
              onResult(ok);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

void main() {
  testWidgets('shows the interpreted amount grouped and confirms', (t) async {
    bool? result;
    await t.pumpWidget(_app(loc: 'en', onResult: (v) => result = v));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Withdraw 1,000 EGP?'), findsOneWidget);
    await t.tap(find.text('Confirm'));
    await t.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('cancelling sends nothing', (t) async {
    bool? result;
    await t.pumpWidget(_app(loc: 'en', onResult: (v) => result = v));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('Arabic shows the grouped amount with the Arabic currency', (
    t,
  ) async {
    await t.pumpWidget(_app(loc: 'ar', onResult: (_) {}));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('هتسحب 1,000 ج.م؟'), findsOneWidget);
  });
}
