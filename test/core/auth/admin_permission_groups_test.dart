import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/auth/admin_permission_catalog.dart';

/// Pins the profile page's permission grouping (610 L1): grouped by
/// catalog group with per-group counts, unknown (future) codes trailing
/// under Effective instead of being dropped, live search by label or code.

void main() {
  group('groupEffectivePermissions (610 L1)', () {
    test('groups codes by catalog group, in catalog order', () {
      final result = groupEffectivePermissions(
        ['ORDER_VIEW', 'MEMBER_BAN', 'MEMBER_VIEW'],
        '',
        labelOf: (c) => c,
      );
      expect(result.grouped.keys.toList(), [
        AdminPermissionGroup.members,
        AdminPermissionGroup.orders,
      ]);
      expect(result.grouped[AdminPermissionGroup.members], [
        'MEMBER_VIEW',
        'MEMBER_BAN',
      ]);
      expect(result.grouped[AdminPermissionGroup.orders], ['ORDER_VIEW']);
      expect(result.ungrouped, isEmpty);
    });

    test('unknown codes come back trailing, never dropped', () {
      final result = groupEffectivePermissions(
        ['ORDER_VIEW', 'FUTURE_CODE_X'],
        '',
        labelOf: (c) => c,
      );
      expect(result.grouped[AdminPermissionGroup.orders], ['ORDER_VIEW']);
      expect(result.ungrouped, ['FUTURE_CODE_X']);
    });

    test('search matches a code, case-insensitive', () {
      final result = groupEffectivePermissions(
        ['MEMBER_BAN', 'ORDER_VIEW'],
        'ban',
        labelOf: (c) => c,
      );
      expect(result.grouped[AdminPermissionGroup.members], ['MEMBER_BAN']);
      expect(result.grouped.containsKey(AdminPermissionGroup.orders), false);
      expect(result.ungrouped, isEmpty);
    });

    test('search matches a label even when the code does not contain it', () {
      final result = groupEffectivePermissions(
        ['ORDER_VIEW', 'MEMBER_BAN'],
        'see',
        labelOf: (c) => c == 'ORDER_VIEW' ? 'See orders' : c,
      );
      expect(result.grouped[AdminPermissionGroup.orders], ['ORDER_VIEW']);
      expect(result.grouped.containsKey(AdminPermissionGroup.members), false);
    });

    test('no match yields empty groups and empty ungrouped', () {
      final result = groupEffectivePermissions(
        ['ORDER_VIEW', 'MEMBER_BAN'],
        'zzz-no-such-permission',
        labelOf: (c) => c,
      );
      expect(result.grouped, isEmpty);
      expect(result.ungrouped, isEmpty);
    });

    test('empty effective list yields empty result', () {
      final result = groupEffectivePermissions(const [], '', labelOf: (c) => c);
      expect(result.grouped, isEmpty);
      expect(result.ungrouped, isEmpty);
    });
  });
}
