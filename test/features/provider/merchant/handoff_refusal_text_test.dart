import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/pending_handoffs.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 1347 splits the one refusal `confirm_handoff` used to give a party into two
/// codes with two reasons. Each has to reach the person who hit it with its own
/// sentence: the generic failure tells a merchant standing in front of a customer
/// nothing he can do, which is exactly what those codes were split to fix.
void main() {
  late AppLocalizations en;
  late AppLocalizations ar;

  setUpAll(() async {
    en = await AppLocalizations.delegate.load(const Locale('en'));
    ar = await AppLocalizations.delegate.load(const Locale('ar'));
  });

  test('each refusal code has its own sentence, in both languages', () {
    for (final l in [en, ar]) {
      expect(
        handoffErrorText(l, const DirectPaymentException('COMPLAINT_OPEN')),
        l.handoffErrComplaintOpen,
      );
      expect(
        handoffErrorText(l, const DirectPaymentException('CAPTAIN_CHANGED')),
        l.handoffErrCaptainChanged,
      );
      // Not the generic failure, and not the "it already changed" line that the
      // single INVALID_STATE answer used to produce for both of these.
      for (final code in ['COMPLAINT_OPEN', 'CAPTAIN_CHANGED']) {
        expect(
          handoffErrorText(l, DirectPaymentException(code)),
          isNot(l.directError),
          reason: '$code must not fall through to the generic failure',
        );
        expect(
          handoffErrorText(l, DirectPaymentException(code)),
          isNot(l.handoffErrState),
          reason: '$code is not "the record changed"',
        );
      }
      // The codes that were already mapped keep their sentence.
      expect(
        handoffErrorText(l, const DirectPaymentException('INVALID_STATE')),
        l.handoffErrState,
      );
      expect(
        handoffErrorText(l, const DirectPaymentException('NOT_FOUND')),
        l.handoffErrNotFound,
      );
      // Control: a code nobody mapped still falls back, so the assertions above
      // are testing the mapping rather than a fallback that always matches.
      expect(
        handoffErrorText(l, const DirectPaymentException('NOBODY_MAPPED_THIS')),
        l.directError,
      );
    }
  });

  test('the Arabic sentences are Arabic, and both say nothing was charged', () {
    // The server's sentences end with what the reader most needs to know: no
    // money moved. A translation that drops it, or an English string left in the
    // Arabic file, would pass a "the key exists" check and fail this one.
    expect(en.handoffErrComplaintOpen, contains('Nothing has been charged'));
    expect(en.handoffErrCaptainChanged, contains('Nothing has been charged'));
    expect(ar.handoffErrComplaintOpen, contains('متحصّلش أي مبلغ'));
    expect(ar.handoffErrCaptainChanged, contains('متحصّلش أي مبلغ'));
    for (final text in [
      ar.handoffErrComplaintOpen,
      ar.handoffErrCaptainChanged,
    ]) {
      expect(
        RegExp('[A-Za-z]').hasMatch(text),
        isFalse,
        reason: 'the Arabic sentence still carries Latin letters: $text',
      );
    }
  });
}
