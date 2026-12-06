import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';
import 'package:flutter_test/flutter_test.dart';

class _Pg implements Exception {
  _Pg(this.code, this.message);
  final String code;
  final String message;
}

void main() {
  // The sentences are the database's own wording for these refusals, shipped in
  // Arabic in both app locales: an admin in the English UI who is refused by an
  // Arabic-speaking owner should still read the refusal the owner wrote.
  const sentences = <String, String>{
    'APPOINT_NO_PERMISSION': 'مش مسموح لك بالعملية دي',
    'APPOINT_NOT_BELOW': 'مش ممكن تعيّن حد في نفس مستواك أو أعلى منك',
    'APPOINT_OUTSIDE_REGION': 'مش مسموح لك بالمنطقة دي',
    'SUSPEND_ADMIN_NEEDS_OWNER': 'تعليق أدمن محتاج موافقة المالك',
    'SUSPEND_SECOND_ADMIN_NEEDS_OWNER':
        'مش ممكن تعلّق أكتر من أدمن في اليوم، التاني محتاج موافقة المالك',
  };

  for (final l10n in <AppLocalizations>[
    AppLocalizationsEn(),
    AppLocalizationsAr(),
  ]) {
    for (final e in sentences.entries) {
      test('${l10n.localeName} ${e.key} reads as its sentence', () {
        // 885 raises these as the exception message, 534's wrappers as
        // 'forbidden: <code>'; both shapes must land on the same sentence.
        for (final message in <String>[
          e.key,
          'forbidden: ${e.key}',
          'P0001: ${e.key}',
          '${e.key} (admin ${e.key.length})',
        ]) {
          final text = appErrorMessage(l10n, _Pg('P0001', message));
          expect(text, e.value, reason: 'message was "$message"');
        }
      });
    }

    test(
      '${l10n.localeName} an unknown refusal keeps the code for support',
      () {
        final text = appErrorMessage(
          l10n,
          _Pg('P0001', 'RECEIPT_ALREADY_USED'),
        );
        expect(text.contains('كود المشكلة: RECEIPT_ALREADY_USED'), isTrue);
        expect(text, isNot(l10n.somethingWentWrong));
      },
    );

    test('${l10n.localeName} transport codes never become a refusal code', () {
      // No underscore, so the shape does not match and the classifier keeps its
      // own sentence: a missing row is "not found", not "unexpected error".
      final notFound = appErrorMessage(l10n, _Pg('PGRST116', 'no rows'));
      expect(notFound.contains('كود المشكلة'), isFalse);
      final forbidden = appErrorMessage(
        l10n,
        _Pg('42501', 'permission denied for table admin_management'),
      );
      expect(forbidden, l10n.errorForbidden);
    });
  }
}
