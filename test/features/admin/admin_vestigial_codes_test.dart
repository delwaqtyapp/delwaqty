import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_web_shell.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';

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
  test('the ADMIN_* family is out of the default set', () {
    final defaults = _sqlCode(_latest('_default_admin_permissions'));
    expect(defaults, isNot(contains('ADMIN_')), reason: 'default set');
  });

  test('the grant refusal patches the installed body, it does not rewrite it', () {
    // grant_admin_permission carries patches from 744, 1353 and 876. A
    // CREATE OR REPLACE from any one file's text silently reverts every patch
    // after it - the first cut of this migration did exactly that and the 1353
    // and 878 pgTAP suites caught it.
    final file = File('supabase/migrations/1433_admin_vestigial_codes.sql')
        .readAsStringSync();
    expect(
      file,
      isNot(
        contains('CREATE OR REPLACE FUNCTION public.grant_admin_permission'),
      ),
      reason: 'a rewrite would drop the 1353 level check and the 876 denials',
    );
    expect(file, contains('pg_get_functiondef'));
    expect(file, contains('/* 1433 ADMIN_PREFIX */'));
    expect(file, contains("p_permission LIKE 'ADMIN\\_%'"));
    // The postcheck is what makes the patch safe to apply blind: it refuses to
    // finish if the 1353 level check is no longer in the body it just wrote.
    expect(file, contains('APPOINT_NOT_BELOW'), reason: 'postcheck keeps 1353');
  });

  test(
    'the codes stay recognised so an old client gets a refusal it can read',
    () {
      final valid = _sqlCode(_latest('_valid_permission'));
      expect(valid, contains('ADMIN_CREATE'));
    },
  );

  test('the caller authority the nav gates on is its own function', () {
    // Not two more fields on get_admin_permissions: 876 patches that body in
    // place for denials, so redefining it to add fields reverts them.
    final def = _sqlCode(_latest('admin_caller_authority'));
    expect(def, contains("'is_owner'"));
    expect(def, contains("'is_country_admin'"));
  });

  test('a missing authority field is a refusal, never a permission', () {
    // The bug this pins: the nav read is_owner off a payload that does not
    // emit it, got null, treated null as "show everything", and gated nothing
    // while its comment said it was gating.
    expect(adminAuthorityFrom({'is_owner': true, 'is_country_admin': false}), (
      isOwner: true,
      isCountryAdmin: false,
    ));
    expect(adminAuthorityFrom({'is_country_admin': true}), (
      isOwner: false,
      isCountryAdmin: true,
    ));
    // The payload get_admin_permissions actually emits.
    expect(
      adminAuthorityFrom({
        'authorized': true,
        'grants': [],
        'effective': [],
        'denied': [],
      }),
      (isOwner: false, isCountryAdmin: false),
      reason: 'keys that are not there must not read as authority',
    );
    expect(adminAuthorityFrom(null), (isOwner: false, isCountryAdmin: false));
    expect(adminAuthorityFrom('nope'), (isOwner: false, isCountryAdmin: false));
    // And the string 'true' is not a boolean true.
    expect(adminAuthorityFrom({'is_owner': 'true'}), (
      isOwner: false,
      isCountryAdmin: false,
    ));
  });

  test('the authority provider reads the function that emits it', () {
    // A payload read and a payload that does not carry the keys is how the
    // gate passed for everyone while claiming to gate. Pin the call, not just
    // the mapping.
    final code = _sqlCode(
      File(
        'lib/features/admin_management/presentation/providers/admin_management_providers.dart',
      ).readAsStringSync(),
    );
    expect(code, contains("rpc('admin_caller_authority')"));
    expect(
      code,
      isNot(contains("perms['is_owner']")),
      reason: 'get_admin_permissions does not emit is_owner',
    );
  });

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
