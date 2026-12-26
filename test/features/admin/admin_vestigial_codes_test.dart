import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_web_shell.dart';

/// 1433 retires the ADMIN_* permission family. Three parts land together and
/// any two of them is worse than none, so the guard checks all three: the
/// codes are gone from the default set, grant_admin_permission refuses them,
/// and the web nav gates on the authority the server actually applies.
String _latest(String fn) {
  final files =
      Directory('supabase/migrations')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) {
          int n(File f) =>
              int.tryParse(
                RegExp(r'^(\d+)')
                        .firstMatch(f.path.split('/').last)
                        ?.group(1) ??
                    '',
              ) ??
              -1;
          final byNumber = n(a).compareTo(n(b));
          return byNumber != 0 ? byNumber : a.path.compareTo(b.path);
        });
  String? found;
  for (final f in files) {
    final text = f.readAsStringSync();
    final hits = RegExp(r'CREATE OR REPLACE FUNCTION public\.' + fn + r'\(')
        .allMatches(text);
    if (hits.isNotEmpty) {
      // One function, not "everything after its first line": the next
      // function in the same migration would otherwise answer for this one.
      final from = hits.last.start;
      final open = RegExp(r'AS \$(\w*)\$').firstMatch(text.substring(from));
      if (open != null) {
        final tag = '\$${open.group(1)}\$';
        final start = from + open.end;
        final close = text.indexOf(tag, start);
        found = text.substring(start, close > 0 ? close : text.length);
      } else {
        found = text.substring(from);
      }
    }
  }
  expect(found, isNotNull, reason: 'no migration defines $fn');
  return found!;
}

/// SQL with comment lines removed: a migration may name a retired code in a
/// comment explaining why it went, and prose must not decide a guard.
String _sqlCode(String text) => text
    .split('\n')
    .where((line) => !line.trimLeft().startsWith('--'))
    .join('\n');

void main() {
  test('the ADMIN_* family is out of the default set and refused on grant', () {
    final defaults = _sqlCode(_latest('_default_admin_permissions'));
    expect(defaults, isNot(contains('ADMIN_')), reason: 'default set');

    final grant = _sqlCode(_latest('grant_admin_permission'));
    expect(grant, contains("p_permission LIKE 'ADMIN\\_%'"));
    expect(grant, contains('not delegable'));

    // Recognised, not deleted: an old client sending the code must get a
    // refusal it can read, not "Unknown permission".
    final valid = _sqlCode(_latest('_valid_permission'));
    expect(valid, contains('ADMIN_CREATE'));
  });

  test(
    'get_admin_permissions reports the caller authority the nav gates on',
    () {
      final def = _sqlCode(_latest('get_admin_permissions'));
      expect(def, contains("'is_owner'"));
      expect(def, contains("'is_country_admin'"));
    },
  );

  test('the picker stops offering every ADMIN_* code', () {
    for (final code in [
      'ADMIN_CREATE',
      'ADMIN_ASSIGN',
      'ADMIN_ROLE_ASSIGN',
      'ADMIN_REGION_ASSIGN',
      'ADMIN_SUPERVISOR_ASSIGN',
      'ADMIN_SUSPEND',
    ]) {
      expect(kAdminPermissionCodes, contains(code), reason: code);
      expect(adminPermissionGatesNothing(code), isTrue, reason: code);
    }
  });

  test('web nav: Admin Management is country-admin, Region Scope is owner', () {
    const held = {'MEMBER_VIEW'};
    bool visible(int index, {bool? owner, bool? country, Set<String>? perms}) =>
        adminWebSectionVisible(
          index: index,
          isOwner: owner,
          isCountryAdmin: country,
          permissions: perms,
        );

    // A plain scoped admin: sees users, not admin management, not region scope.
    expect(visible(1, owner: false, country: false, perms: held), isTrue);
    expect(visible(2, owner: false, country: false, perms: held), isFalse);
    expect(visible(5, owner: false, country: false, perms: held), isFalse);
    // A country admin may manage admins but not assign regions.
    expect(visible(2, owner: false, country: true, perms: held), isTrue);
    expect(visible(5, owner: false, country: true, perms: held), isFalse);
    // The owner sees everything.
    expect(visible(5, owner: true, country: true, perms: held), isTrue);
    // Unresolved (loading or failed) hides nothing - the server still refuses.
    expect(visible(2, perms: null), isTrue);
    expect(visible(5, owner: null, country: null, perms: held), isTrue);
  });
}
