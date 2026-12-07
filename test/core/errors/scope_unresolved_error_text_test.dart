import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';

class _Pg implements Exception {
  _Pg(this.code, this.message);
  final String code;
  final String message;
}

/// SCOPE_UNRESOLVED is the one P0001 the app classifies, and only because the
/// server puts a stable token at the head of the message. The point of these
/// tests is the second one: every other P0001 stays unclassified. An honest
/// "unknown" sends nobody to the wrong place; a guess does.
void main() {
  for (final l10n in <AppLocalizations>[
    AppLocalizationsEn(),
    AppLocalizationsAr(),
  ]) {
    test(
      '${l10n.localeName}: the token is read off the head of the message',
      () {
        final text = appErrorMessage(
          l10n,
          _Pg('P0001', 'SCOPE_UNRESOLVED: two root regions are configured'),
        );
        expect(text, l10n.errorScopeUnresolved);
        expect(text, isNot(l10n.somethingWentWrong));
      },
    );

    test('${l10n.localeName}: the token alone is enough', () {
      expect(
        appErrorMessage(l10n, _Pg('P0001', 'SCOPE_UNRESOLVED')),
        l10n.errorScopeUnresolved,
      );
    });

    test(
      '${l10n.localeName}: a P0001 without the token stays unclassified',
      () {
        final text = appErrorMessage(
          l10n,
          _Pg('P0001', 'Region outside your scope'),
        );
        expect(text, isNot(l10n.errorScopeUnresolved));
        expect(text, l10n.somethingWentWrong);
      },
    );

    test(
      '${l10n.localeName}: the token in the middle of prose is not the token',
      () {
        // Only the head counts. A message that mentions the token later is not
        // the contract this matches, and matching it would be parsing prose.
        final text = appErrorMessage(
          l10n,
          _Pg('P0001', 'Something failed: SCOPE_UNRESOLVED'),
        );
        expect(text, isNot(l10n.errorScopeUnresolved));
      },
    );
  }
}
