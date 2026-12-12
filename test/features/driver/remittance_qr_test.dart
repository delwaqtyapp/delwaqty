import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/driver/presentation/pages/captain_remittance_qr_page.dart';
import 'package:delwaqty/features/provider/merchant/merchant_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  test('captain and merchant modules expose remittance QR entries', () {
    expect(
      DriverModule().drawerEntries.map((entry) => entry.id),
      contains('driver-remittance-qr'),
    );
    expect(
      MerchantModule().drawerEntries.map((entry) => entry.id),
      contains('merchant-remittance-qr'),
    );
    expect(DriverModule().standaloneRoutes.length, greaterThan(0));
  });

  testWidgets('every remittance refusal code has human text', (tester) async {
    late AppLocalizations l10n;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) {
              l10n = AppLocalizations.of(context);
              return const CaptainRemittanceQrPage();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CaptainRemittanceQrPage), findsOneWidget);
    for (final code in [
      'TOKEN_INVALID',
      'TOKEN_EXPIRED',
      'NO_OPEN_OBLIGATIONS',
      'AMOUNT_TOO_HIGH',
      'NOT_A_DRIVER',
      'UNAUTHENTICATED',
    ]) {
      final text = remittanceResultText(l10n, ok: false, code: code);
      expect(text, isNotEmpty);
      expect(text, isNot(contains(code)));
    }
    expect(remittanceResultText(l10n, ok: true), l10n.remittanceSuccess);
  });
}
