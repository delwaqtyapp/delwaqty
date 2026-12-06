import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/admin_web/domain/permission_matrix_rows.dart';

/// The matrix used to print the default set under a bare "Admin" heading, which
/// reads as "every admin holds this". Since 875 the default follows the admin's
/// level, so the page keeps the four facts apart: owner-only, default for the
/// reader's level, held by the reader, and who may grant it.

void main() {
  group('buildPermissionMatrixRows', () {
    test('one row per valid code, in code order', () {
      final rows = buildPermissionMatrixRows(
        all: ['ORDER_VIEW', 'MEMBER_VIEW', 'ORDER_MANAGE'],
        defaults: ['ORDER_VIEW'],
        ownerOnly: [],
        held: [],
      );
      expect(rows.map((r) => r.permission), [
        'MEMBER_VIEW',
        'ORDER_MANAGE',
        'ORDER_VIEW',
      ]);
    });

    test('a code in the level default is not the same fact as held now', () {
      final rows = buildPermissionMatrixRows(
        all: ['ORDER_VIEW', 'MEMBER_VIEW'],
        defaults: ['ORDER_VIEW'],
        ownerOnly: [],
        held: ['MEMBER_VIEW'],
      );
      final order = rows.firstWhere((r) => r.permission == 'ORDER_VIEW');
      final member = rows.firstWhere((r) => r.permission == 'MEMBER_VIEW');
      expect(order.defaultForViewerLevel, isTrue);
      expect(order.heldByViewer, isFalse);
      expect(member.defaultForViewerLevel, isFalse);
      expect(member.heldByViewer, isTrue);
    });

    test('owner-only is carried through on its own', () {
      final rows = buildPermissionMatrixRows(
        all: ['PLATFORM_REVENUE', 'ORDER_VIEW'],
        defaults: ['PLATFORM_REVENUE', 'ORDER_VIEW'],
        ownerOnly: ['PLATFORM_REVENUE'],
        held: ['PLATFORM_REVENUE', 'ORDER_VIEW'],
      );
      final revenue = rows.firstWhere(
        (r) => r.permission == 'PLATFORM_REVENUE',
      );
      expect(revenue.ownerOnly, isTrue);
      expect(revenue.defaultForViewerLevel, isTrue);
      expect(revenue.heldByViewer, isTrue);
    });

    test('codes outside the vocabulary are dropped, not printed', () {
      final rows = buildPermissionMatrixRows(
        all: ['ORDER_VIEW'],
        defaults: ['SOMETHING_ELSE'],
        ownerOnly: ['ANOTHER_GHOST'],
        held: ['GHOST_CODE'],
      );
      expect(rows.map((r) => r.permission), ['ORDER_VIEW']);
      expect(rows.single.defaultForViewerLevel, isFalse);
      expect(rows.single.ownerOnly, isFalse);
      expect(rows.single.heldByViewer, isFalse);
    });

    test('an empty vocabulary gives no rows', () {
      expect(
        buildPermissionMatrixRows(
          all: const [],
          defaults: const [],
          ownerOnly: const [],
          held: const [],
        ),
        isEmpty,
      );
    });
  });
}
