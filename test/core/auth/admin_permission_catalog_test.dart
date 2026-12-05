import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/auth/admin_permission_catalog.dart';

/// Pins the client's permission list against the SQL the server runs, so the
/// two cannot drift again (the old chips sent 10 codes the server rejects).

Set<String> _quoted(String block) =>
    RegExp(r"'([A-Z_]+)'").allMatches(block).map((m) => m.group(1)!).toSet();

/// The IN (...) list of the LATEST migration that defines [fn].
String _latestDefinition(String fn) {
  final files =
      Directory('supabase/migrations')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  String? found;
  for (final f in files) {
    final text = f.readAsStringSync();
    final m = RegExp(r'CREATE OR REPLACE FUNCTION public\.' + fn + r'\(')
        .allMatches(text)
        .toList();
    if (m.isNotEmpty) found = text.substring(m.last.start);
  }
  expect(found, isNotNull, reason: 'no migration defines $fn');
  return found!;
}

void main() {
  test('catalog equals the server _valid_permission list exactly', () {
    final def = _latestDefinition('_valid_permission');
    final start = def.indexOf('IN (');
    final end = def.indexOf(')', start);
    final server = _quoted(def.substring(start, end));
    expect(server, isNotEmpty);
    final client = kAdminPermissionCodes.toSet();
    expect(client.difference(server), isEmpty, reason: 'client-only codes');
    expect(server.difference(client), isEmpty, reason: 'codes with no chip');
  });

  test('every code is listed once, in exactly one group', () {
    expect(kAdminPermissionCodes.length, kAdminPermissionCodes.toSet().length);
    for (final g in AdminPermissionGroup.values) {
      expect(kAdminPermissionGroups[g], isNotEmpty);
    }
  });

  test('owner-only mirror covers the server _owner_only_permission', () {
    // 603: the server rule is an allowlist now -- _owner_only_permission is
    // NOT _delegable_permission, so owner-only is "not on the delegable
    // list". The denylist body (LIKE prefixes + IN list) is gone; pin the
    // client mirror against the allowlist instead.
    final def = _latestDefinition('_delegable_permission');
    final start = def.indexOf('IN (');
    final end = def.indexOf(')', start);
    final delegable = _quoted(def.substring(start, end));
    expect(delegable, isNotEmpty);
    for (final code in kAdminPermissionCodes) {
      final serverOwnerOnly = !delegable.contains(code);
      expect(
        isOwnerOnlyPermission(code),
        serverOwnerOnly,
        reason: '$code owner-only mismatch with the server',
      );
    }
  });

  test('appointment-only mirror covers the server _finance_admin_code', () {
    // 744 (DT-07): the five finance codes are not delegable, but a delegate
    // may hold one once the owner has granted an appointment right (744 G4 +
    // R1). The client marks exactly those codes "by owner appointment".
    final def = _latestDefinition('_finance_admin_code');
    final start = def.indexOf('IN (');
    final end = def.indexOf(')', start);
    final server = _quoted(def.substring(start, end));
    expect(server, isNotEmpty);
    expect(kAppointmentOnlyPermissions, server);
    for (final code in kAppointmentOnlyPermissions) {
      expect(
        isOwnerOnlyPermission(code),
        isTrue,
        reason: '$code must stay a code a delegate cannot pass on',
      );
    }
  });

  test('a delegate is only offered grants it can revoke', () {
    const held = ['MEMBER_VIEW', 'FINANCIAL_VIEW', 'MEMBER_BAN', 'ORDER_VIEW'];
    expect(revocablePermissions(held, isOwner: false), [
      'MEMBER_VIEW',
      'ORDER_VIEW',
    ]);
    expect(revocablePermissions(held, isOwner: true), held);
    // Grants held in two areas show once.
    expect(
      revocablePermissions(['MEMBER_VIEW', 'MEMBER_VIEW'], isOwner: false),
      ['MEMBER_VIEW'],
    );
  });

  test('no lib file still uses the 11 retired chip codes', () {
    const legacy = [
      'USERS_VIEW',
      'USERS_MODERATE',
      'ORDERS_VIEW',
      'ORDERS_MANAGE',
      'FINANCE_VIEW',
      'FINANCE_APPROVE',
      'PROVIDERS_VERIFY',
      'DISPUTES_RESOLVE',
      'CAMPAIGNS_MANAGE',
      'ADMINS_MANAGE',
    ];
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      for (final c in legacy) {
        if (text.contains("'$c'")) hits.add('${f.path}: $c');
      }
    }
    expect(hits, isEmpty);
  });
}
