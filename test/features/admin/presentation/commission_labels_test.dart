import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/presentation/widgets/commission_labels.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  for (final loc in ['ar', 'en']) {
    testWidgets('account rule never prints the id ($loc)', (tester) async {
      late AppLocalizations l10n;
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(loc),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (c) {
              l10n = AppLocalizations.of(c);
              return const SizedBox();
            },
          ),
        ),
      );
      const id = '3f2a9c1e-0000-4000-8000-123456789abc';
      final label = commissionEntityLabel(l10n, 'account', id);
      expect(label, l10n.commissionSpecificAccount);
      expect(label.contains(id), isFalse);
      expect(
        commissionEntityLabel(l10n, 'account_type', 'merchant'),
        l10n.commissionAccountMerchant,
      );
    });
  }
}
