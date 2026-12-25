import 'package:delwaqty/features/driver/presentation/pages/captain_remittance_qr_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

/// `captain_confirm_remittance_qr` can refuse a handover six ways, and the
/// captain reads the answer at the shop counter with the merchant waiting. A
/// code with no sentence of its own falls through to the generic "error", which
/// tells him nothing he can act on - so every code gets its own sentence, and
/// this is the check that keeps a seventh code from being added without one.
void main() {
  const codes = {
    'TOKEN_INVALID',
    'TOKEN_EXPIRED',
    'NO_OPEN_OBLIGATIONS',
    'AMOUNT_TOO_HIGH',
    'NOT_A_DRIVER',
    'UNAUTHENTICATED',
  };

  test('every refusal code has a sentence of its own', () {
    final l10n = _NamedL10n();
    final generic = remittanceResultText(l10n, ok: false, code: 'NOT_A_CODE');
    for (final code in codes) {
      expect(
        remittanceResultText(l10n, ok: false, code: code),
        isNot(generic),
        reason: '$code has no sentence of its own',
      );
    }
    // Not enough to differ from the generic: two codes that share one sentence
    // pass that check twice. NOT_A_DRIVER and UNAUTHENTICATED did exactly that,
    // so a captain whose session had expired was told he was not a captain.
    final sentences = [
      for (final code in codes)
        remittanceResultText(l10n, ok: false, code: code),
    ];
    expect(
      sentences.toSet().length,
      codes.length,
      reason: 'two refusal codes share one sentence: $sentences',
    );
  });

  test('an unknown code still says something, and it is the error', () {
    final l10n = _NamedL10n();
    expect(
      remittanceResultText(l10n, ok: false, code: 'SOMETHING_NEW'),
      l10n.error,
    );
  });

  test('a confirmed handover never reads as a refusal', () {
    final l10n = _NamedL10n();
    final success = remittanceResultText(l10n, ok: true);
    for (final code in codes) {
      expect(remittanceResultText(l10n, ok: false, code: code), isNot(success));
    }
  });
}

/// Each label resolves to its own name, so two codes mapped to the same string
/// shows up as a failed expectation rather than as a translation gap.
class _NamedL10n implements AppLocalizations {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName.toString().split('.').last;
}
