import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/login_page.dart';

void main() {
  const accounts = [
    SavedLoginAccount(userId: 'a', label: 'ahmed'),
    SavedLoginAccount(userId: 'b', label: 'mona', needsSignIn: true),
  ];

  group('visibleSavedAccounts', () {
    test('strong biometric present: all saved accounts show', () {
      expect(visibleSavedAccounts(accounts, true), accounts);
    });

    test('weak or no biometric: card hidden, nothing thrown', () {
      expect(visibleSavedAccounts(accounts, false), isEmpty);
    });

    test('nothing saved stays empty either way', () {
      expect(visibleSavedAccounts(const [], true), isEmpty);
      expect(visibleSavedAccounts(const [], false), isEmpty);
    });
  });
}
