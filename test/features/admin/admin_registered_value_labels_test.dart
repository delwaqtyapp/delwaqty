import 'dart:io';

import 'package:delwaqty/features/_shared/admin_registered_value_labels.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppLocalizations english;
  late AppLocalizations arabic;
  late AppLocalizations german;
  late AppLocalizations italian;
  late AppLocalizations polish;
  late AppLocalizations russian;
  late AppLocalizations ukrainian;

  setUpAll(() async {
    english = await AppLocalizations.delegate.load(const Locale('en'));
    arabic = await AppLocalizations.delegate.load(const Locale('ar'));
    german = await AppLocalizations.delegate.load(const Locale('de'));
    italian = await AppLocalizations.delegate.load(const Locale('it'));
    polish = await AppLocalizations.delegate.load(const Locale('pl'));
    russian = await AppLocalizations.delegate.load(const Locale('ru'));
    ukrainian = await AppLocalizations.delegate.load(const Locale('uk'));
  });

  test('admin label maps exactly cover their database value sets', () async {
    final userTypes = _latestCheckValues('users_user_type_check');
    final roleValues = _latestCheckValues('users_role_check');
    final expected = <String, Set<String>>{
      'escalation entity types': _latestCheckValues(
        'escalation_events_entity_type_check',
      ),
      'sanction target roles': _latestCheckValues(
        'sanctions_target_role_check',
      ),
      'merchant statuses': _latestCheckValues('merchants_status_check'),
      'verification user types': userTypes,
      'user roles': roleValues,
      'complaint statuses': _latestCheckValues('complaints_status_check'),
      'account statuses': _latestCheckValues('users_account_status_check'),
      'user verification statuses': _latestCheckValues(
        'users_verification_status_check',
      ),
      'attempt verification statuses': _latestCheckValues(
        'verification_attempts_status_check',
      ),
    };

    final localizations = <String, AppLocalizations>{
      'English': english,
      'Arabic': arabic,
      'German': german,
      'Italian': italian,
      'Polish': polish,
      'Russian': russian,
      'Ukrainian': ukrainian,
    };

    for (final locale in localizations.entries) {
      final l10n = locale.value;
      final maps = <String, Map<String, String>>{
        'escalation entity types':
            AdminRegisteredValueLabels.escalationEntityTypes(l10n),
        'sanction target roles': AdminRegisteredValueLabels.sanctionTargetRoles(
          l10n,
        ),
        'merchant statuses': AdminRegisteredValueLabels.merchantStatuses(l10n),
        'verification user types':
            AdminRegisteredValueLabels.verificationUserTypes(l10n),
        'user roles': AdminRegisteredValueLabels.userRoles(l10n),
        'complaint statuses': AdminRegisteredValueLabels.complaintStatuses(
          l10n,
        ),
        'account statuses': AdminRegisteredValueLabels.accountStatuses(l10n),
        'user verification statuses':
            AdminRegisteredValueLabels.userVerificationStatuses(l10n),
        'attempt verification statuses':
            AdminRegisteredValueLabels.attemptVerificationStatuses(l10n),
      };

      for (final entry in maps.entries) {
        expect(
          entry.value.keys.toSet(),
          expected[entry.key],
          reason: '${locale.key}: ${entry.key} must match the database values',
        );
        if (entry.key == 'verification user types' ||
            entry.key == 'user roles') {
          expect(
            entry.value.keys.toSet().containsAll(_verificationUserTypes()),
            isTrue,
            reason:
                '${locale.key}: the verification query returns an unlabeled type',
          );
        }
        for (final label in entry.value.entries) {
          expect(
            label.value.trim(),
            isNotEmpty,
            reason: '${locale.key}: ${entry.key} has an empty label',
          );
          expect(
            label.value,
            isNot(label.key),
            reason: '${locale.key}: ${entry.key} exposes a raw database value',
          );
        }
      }
    }
  });
}

Set<String> _latestCheckValues(String constraintName) {
  final migrationDirectory = Directory('supabase/migrations');
  final files =
      migrationDirectory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  final escapedName = RegExp.escape(constraintName);
  final addConstraint = RegExp(
    '\\bADD\\s+CONSTRAINT\\s+$escapedName\\b',
    caseSensitive: false,
  );
  final dropConstraint = RegExp(
    '\\bDROP\\s+CONSTRAINT\\s+(?:IF\\s+EXISTS\\s+)?$escapedName\\b',
    caseSensitive: false,
  );
  final statements = RegExp(r'\bALTER\s+TABLE\b[^;]*;', caseSensitive: false);
  final valueLiteral = RegExp(r"'([^']*)'");
  final checkExpression = RegExp(
    r'\bCHECK\s*\(([\s\S]*)\)\s*;\s*$',
    caseSensitive: false,
  );

  Set<String>? currentValues;
  for (final file in files) {
    final sql = file.readAsStringSync();
    for (final match in statements.allMatches(sql)) {
      final statement = match.group(0)!;
      if (dropConstraint.hasMatch(statement)) currentValues = null;
      if (!addConstraint.hasMatch(statement)) continue;

      final expression = checkExpression.firstMatch(statement)?.group(1);
      if (expression == null) continue;
      currentValues = valueLiteral
          .allMatches(expression)
          .map((match) => match.group(1)!)
          .toSet();
    }
  }

  expect(
    currentValues,
    isNotNull,
    reason: 'No active CHECK was found for $constraintName',
  );
  expect(currentValues, isNotEmpty, reason: '$constraintName has no values');
  return currentValues!;
}

Set<String> _verificationUserTypes() {
  final source = File(
    'supabase/migrations/549_verification_count_matches_list.sql',
  ).readAsStringSync();
  final filters = RegExp(
    r'user_type\s+IN\s*\(([^)]*)\)',
    caseSensitive: false,
  ).allMatches(source).toList();
  expect(filters, isNotEmpty, reason: 'Verification value filter is missing');

  final valueLiteral = RegExp(r"'([^']*)'");
  final sets = filters
      .map(
        (filter) => valueLiteral
            .allMatches(filter.group(1)!)
            .map((match) => match.group(1)!)
            .toSet(),
      )
      .toList();
  for (final set in sets.skip(1)) {
    expect(set, sets.first, reason: 'Verification value filters disagree');
  }
  return sets.first;
}
