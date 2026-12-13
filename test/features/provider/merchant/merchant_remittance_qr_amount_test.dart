import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_remittance_qr_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  Widget buildApp() {
    return const ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: MerchantRemittanceQrPage(),
      ),
    );
  }

  Future<void> submit(WidgetTester tester, String amount) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), amount);
    await tester.tap(find.text('إنشاء رمز التسليم'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets(
    'a three-decimal amount is refused with the valid-amount message',
    (tester) async {
      // Regression (HOLD on #1932): double.tryParse accepted '12.345' and
      // sent three decimals to the token RPC.
      await submit(tester, '12.345');
      expect(
        find.text('أدخل مبلغًا صالحًا أكبر من صفر'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'a non-numeric amount is refused with the valid-amount message',
    (tester) async {
      // Regression (HOLD on #1932): an unparseable amount returned
      // silently with no message at all.
      await submit(tester, 'abc');
      expect(
        find.text('أدخل مبلغًا صالحًا أكبر من صفر'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'a thousands-grouped amount reaches the token request',
    (tester) async {
      // '1,000' is the amount the merchant counted; it must be read as
      // 1000 and sent. The RPC cannot run in this test (Supabase is not
      // initialized), so reaching it surfaces as the generic error — the
      // proof is that the amount was not refused as invalid.
      await submit(tester, '1,000');
      expect(
        find.text('أدخل مبلغًا صالحًا أكبر من صفر'),
        findsNothing,
      );
      expect(find.text('خطأ'), findsOneWidget);
    },
  );
}
