import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:flutter_test/flutter_test.dart';

class _Pg implements Exception {
  _Pg(this.code, this.message);
  final String code;
  final String message;
}

void main() {
  test('owner-only refusal from the admin wrappers is recognised', () {
    expect(
      isAdminOwnerOnlyError(_Pg('42501', 'forbidden: owner only')),
      isTrue,
    );
    expect(isAdminOwnerOnlyError(Exception('forbidden: owner only')), isTrue);
  });
  test('other failures are not treated as owner-only', () {
    expect(isAdminOwnerOnlyError(_Pg('42501', 'permission denied')), isFalse);
    expect(isAdminOwnerOnlyError(_Pg('PGRST202', 'not found')), isFalse);
    expect(isAdminOwnerOnlyError(null), isFalse);
  });
}
