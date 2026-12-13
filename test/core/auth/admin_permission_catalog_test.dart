import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/auth/admin_permission_labels.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';

/// Pins the client's permission list against the SQL the server runs, so the
/// two cannot drift again (the old chips sent 10 codes the server rejects).

Set<String> _quoted(String block) =>
    RegExp(r"'([A-Z_]+)'").allMatches(block).map((m) => m.group(1)!).toSet();

int _byMigrationNumber(File a, File b) {
  final byNumber = _migrationNumber(a.path).compareTo(_migrationNumber(b.path));
  return byNumber != 0 ? byNumber : a.path.compareTo(b.path);
}

int _migrationNumber(String path) {
  final m = RegExp(r'^(\d+)').firstMatch(path.split('/').last);
  return m == null ? -1 : int.parse(m.group(1)!);
}

/// The IN (...) list of the LATEST migration that defines [fn].
String _latestDefinition(String fn) {
  final files =
      Directory('supabase/migrations')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        // Numeric order, not lexicographic: '1366_...' sorts before
        // '477_...' as text, which made every four-digit migration
        // invisible to this pin.
        ..sort(_byMigrationNumber);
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

  test('gates-nothing codes are real catalogue codes, each with a reason', () {
    // 885: these codes still validate on the server but gate nothing, so the
    // grant UI hides them. Pin the shape: a listed code, a real reason, and a
    // code in this map that gains a guard fails the pin next to the migration
    // that grants it - the entry gets deleted in the same change.
    for (final e in kAdminPermissionGatesNothing.entries) {
      expect(
        kAdminPermissionCodes,
        contains(e.key),
        reason: '${e.key} is not in the catalogue any more - delete the entry',
      );
      expect(e.key, isNot(e.value));
      expect(e.value.length, greaterThan(20), reason: 'a why, not a label');
    }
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

  test('every code has a plain-language label in EN and AR', () {
    // UI HOLD on 7e48b5ae: PHARMACY_LICENSE_APPROVE reached the picker
    // with no label case, so the row rendered the raw server code and
    // Arabic search could not find it. The labels file's contract is
    // one plain-language label per code; pin it for every code.
    final en = AppLocalizationsEn();
    final ar = AppLocalizationsAr();
    for (final code in kAdminPermissionCodes) {
      expect(
        adminPermissionLabel(en, code),
        isNot(code),
        reason: '$code renders its raw code in EN',
      );
      expect(
        adminPermissionLabel(ar, code),
        isNot(code),
        reason: '$code renders its raw code in AR',
      );
      expect(adminPermissionLabel(en, code).trim(), isNotEmpty);
      expect(adminPermissionLabel(ar, code).trim(), isNotEmpty);
    }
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
