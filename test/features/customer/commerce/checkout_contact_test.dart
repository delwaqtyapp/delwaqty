import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';

void main() {
  test('no contact phone unless authenticated', () {
    expect(checkoutContactPhone(const AuthState.initial()), isNull);
    expect(checkoutContactPhone(const AuthState.unauthenticated()), isNull);
  });
}
