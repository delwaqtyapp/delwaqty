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

void main() {
  final cases = <String, String Function(AppLocalizations)>{
    'SCOPE_REQUIRED: say how far this assignment reaches': (l) =>
        l.adminScopeRequiredError,
    'A region is required': (l) => l.permNeedAreaFirst,
    'Nothing to revoke in your scope': (l) => l.permNothingToRevoke,
    'You do not hold this permission': (l) => l.permNotHeld,
    'Region is outside scope': (l) => l.permAreaOutOfScope,
    'Not authorized for this admin': (l) => l.permNotYourAdmin,
    'duplicate key: permission already exists in a different scope': (l) =>
        l.permDifferentScope,
  };
  for (final l10n in <AppLocalizations>[
    AppLocalizationsEn(),
    AppLocalizationsAr(),
  ]) {
    for (final e in cases.entries) {
      for (final code in ['42501', 'P0001']) {
        test('${l10n.localeName} $code "${e.key}" is plain text', () {
          final text = appErrorMessage(l10n, _Pg(code, e.key));
          expect(text, e.value(l10n));
          expect(text.contains('42501'), isFalse);
          expect(text, isNot(l10n.errorForbidden));
          expect(
            adminActionErrorMessage(l10n, _Pg(code, e.key)),
            e.value(l10n),
          );
        });
      }
    }
  }
  test('owner-only still wins and other errors are unchanged', () {
    final l10n = AppLocalizationsEn();
    expect(
      adminActionErrorMessage(
        l10n,
        _Pg('42501', 'forbidden: owner only permission'),
      ),
      l10n.adminOwnerOnly,
    );
    expect(appErrorMessage(l10n, _Pg('42501', 'denied')), l10n.errorForbidden);
  });
}
