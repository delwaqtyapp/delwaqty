import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/member_management/presentation/pages/member_drawer.dart';

void main() {
  group('canTogglePermission', () {
    test('admin can grant and revoke', () {
      expect(canTogglePermission(isAdmin: true, isGranted: false), isTrue);
      expect(canTogglePermission(isAdmin: true, isGranted: true), isTrue);
    });

    test('non-admin can never be granted a new permission', () {
      expect(canTogglePermission(isAdmin: false, isGranted: false), isFalse);
    });

    test('non-admin leftover grant stays revocable', () {
      expect(canTogglePermission(isAdmin: false, isGranted: true), isTrue);
    });
  });
}
