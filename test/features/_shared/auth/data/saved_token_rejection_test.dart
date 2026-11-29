import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';

void main() {
  group('isSavedTokenRejection', () {
    test('400 and 401 from the auth server are rejections', () {
      expect(
        isSavedTokenRejection(const AuthException('bad', statusCode: '400')),
        isTrue,
      );
      expect(
        isSavedTokenRejection(const AuthException('bad', statusCode: '401')),
        isTrue,
      );
    });

    test('adopt() finding no session is a rejection', () {
      expect(
        isSavedTokenRejection(const AuthException('session_rejected')),
        isTrue,
      );
    });

    test('other statuses keep the token', () {
      for (final code in ['403', '429', '500', '502', '503']) {
        expect(
          isSavedTokenRejection(AuthException('x', statusCode: code)),
          isFalse,
          reason: code,
        );
      }
    });

    test('no status and retryable fetch errors keep the token', () {
      expect(isSavedTokenRejection(const AuthException('unknown')), isFalse);
      expect(
        isSavedTokenRejection(AuthRetryableFetchException(message: 'offline')),
        isFalse,
      );
      expect(isSavedTokenRejection(Exception('timeout')), isFalse);
    });
  });
}
