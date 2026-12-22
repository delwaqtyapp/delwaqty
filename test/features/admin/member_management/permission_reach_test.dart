import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/member_management/domain/permission_reach.dart';

/// The reach of a grant is the region it applies in, and the panel used to
/// lose it: `get_admin_permissions` answers with codes only. These tests pin
/// the parsing and, more importantly, what a revoke is about to delete, because
/// 610 L9 makes a revoke with no region clear every row of that code.

void main() {
  group('PermissionReach.fromRow', () {
    test('a null region means everywhere', () {
      final reach = PermissionReach.fromRow({
        'permission': 'ORDER_VIEW',
        'region_id': null,
      });
      expect(reach, isNotNull);
      expect(reach!.permission, 'ORDER_VIEW');
      expect(reach.regionId, isNull);
      expect(reach.isEverywhere, isTrue);
    });

    test('a region is kept as given', () {
      final reach = PermissionReach.fromRow({
        'permission': 'ORDER_VIEW',
        'region_id': 'r-giza',
      });
      expect(reach!.regionId, 'r-giza');
      expect(reach.isEverywhere, isFalse);
    });

    test('an empty region string is everywhere, not a region with no name', () {
      final reach = PermissionReach.fromRow({
        'permission': 'ORDER_VIEW',
        'region_id': '',
      });
      expect(reach!.regionId, isNull);
    });

    test('a row with no permission is dropped rather than rendered blank', () {
      expect(PermissionReach.fromRow({'region_id': 'r-giza'}), isNull);
      expect(PermissionReach.fromRow({'permission': ''}), isNull);
      expect(PermissionReach.fromRow(null), isNull);
      expect(PermissionReach.fromRow('ORDER_VIEW'), isNull);
    });
  });

  group('parseGrantRows', () {
    test('orders everywhere before a region and deduplicates', () {
      final rows = parseGrantRows([
        {'permission': 'ORDER_VIEW', 'region_id': 'r-giza'},
        {'permission': 'ORDER_VIEW', 'region_id': null},
        {'permission': 'ORDER_VIEW', 'region_id': 'r-giza'},
        {'permission': 'MEMBER_VIEW', 'region_id': null},
        {'permission': 'MEMBER_VIEW', 'region_id': null},
      ]);
      expect(rows, [
        const PermissionReach(permission: 'MEMBER_VIEW'),
        const PermissionReach(permission: 'ORDER_VIEW'),
        const PermissionReach(permission: 'ORDER_VIEW', regionId: 'r-giza'),
      ]);
    });

    test('an empty result stays empty', () {
      expect(parseGrantRows(const []), isEmpty);
    });
  });

  group('reachesByPermission', () {
    test('groups every reach of a code together', () {
      final grouped = reachesByPermission(
        parseGrantRows([
          {'permission': 'ORDER_VIEW', 'region_id': null},
          {'permission': 'ORDER_VIEW', 'region_id': 'r-giza'},
          {'permission': 'MEMBER_VIEW', 'region_id': null},
        ]),
      );
      expect(grouped.keys, ['MEMBER_VIEW', 'ORDER_VIEW']);
      expect(grouped['ORDER_VIEW'], hasLength(2));
      expect(grouped['MEMBER_VIEW'], hasLength(1));
    });
  });

  group('revokedBy', () {
    final codeRows = [
      const PermissionReach(permission: 'ORDER_VIEW'),
      const PermissionReach(permission: 'ORDER_VIEW', regionId: 'r-giza'),
      const PermissionReach(permission: 'ORDER_VIEW', regionId: 'r-aswan'),
    ];

    test('a region-scoped revoke deletes exactly that region', () {
      final deleted = revokedBy(codeRows: codeRows, target: codeRows[1]);
      expect(deleted, [codeRows[1]]);
      expect(
        revokeRemovesMoreThanTarget(codeRows: codeRows, target: codeRows[1]),
        isFalse,
      );
    });

    test('removing the everywhere grant clears every region as well', () {
      final deleted = revokedBy(codeRows: codeRows, target: codeRows[0]);
      expect(deleted, hasLength(3));
      expect(
        revokeRemovesMoreThanTarget(codeRows: codeRows, target: codeRows[0]),
        isTrue,
      );
    });

    test('a lone everywhere grant is not a wider act than it looks', () {
      final only = [const PermissionReach(permission: 'ORDER_VIEW')];
      expect(
        revokeRemovesMoreThanTarget(codeRows: only, target: only.first),
        isFalse,
      );
    });

    test('a target that is not in the list deletes nothing', () {
      final deleted = revokedBy(
        codeRows: codeRows,
        target: const PermissionReach(
          permission: 'ORDER_VIEW',
          regionId: 'r-luxor',
        ),
      );
      expect(deleted, isEmpty);
    });
  });

  group('reachSetChanged', () {
    const everywhere = PermissionReach(permission: 'ORDER_VIEW');
    const village = PermissionReach(permission: 'ORDER_VIEW', regionId: 'r1');
    const city = PermissionReach(permission: 'ORDER_VIEW', regionId: 'r2');

    test('is false when nothing moved', () {
      expect(
        reachSetChanged(
          snapshot: [everywhere, village],
          fresh: [village, everywhere],
        ),
        isFalse,
      );
    });

    test('is true when a grant was added after the confirmation', () {
      // The case the review found: an all-Egypt revoke confirmed against one
      // row must not delete a second row that appeared afterwards.
      expect(
        reachSetChanged(snapshot: [everywhere], fresh: [everywhere, city]),
        isTrue,
      );
    });

    test('is true when a grant was removed after the confirmation', () {
      expect(
        reachSetChanged(snapshot: [everywhere, village], fresh: [everywhere]),
        isTrue,
      );
    });

    test('is true when the same code moved to another region', () {
      expect(reachSetChanged(snapshot: [village], fresh: [city]), isTrue);
    });

    test('is false when both sides are empty', () {
      expect(reachSetChanged(snapshot: const [], fresh: const []), isFalse);
    });
  });
}
