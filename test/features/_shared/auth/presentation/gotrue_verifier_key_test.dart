// ignore_for_file: implementation_imports, depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:gotrue/src/constants.dart';

void main() {
  // RecoveryGate reads the PKCE verifier from this exact SharedPreferences
  // key. If a gotrue upgrade renames it, this fails instead of silently
  // breaking password-recovery detection.
  test('gotrue PKCE verifier key matches the one RecoveryGate reads', () {
    expect(
      '${Constants.defaultStorageKey}-code-verifier',
      'supabase.auth.token-code-verifier',
    );
  });
}
