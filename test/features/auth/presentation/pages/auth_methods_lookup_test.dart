import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:postgrest/postgrest.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';

void main() {
  group('parseAuthMethodsResponse', () {
    test('valid reply reads the flags', () {
      final methods = parseAuthMethodsResponse({
        'email': true,
        'facebook': true,
        'google': false,
      });
      expect(methods.email, isTrue);
      expect(methods.facebook, isTrue);
      expect(methods.google, isFalse);
    });

    test('missing facebook/google keep their defaults', () {
      final methods = parseAuthMethodsResponse({'email': false});
      expect(methods.email, isFalse);
      expect(methods.facebook, isFalse);
      expect(methods.google, isTrue);
    });

    test('non-Map reply is invalid, never closed', () {
      for (final reply in <dynamic>[null, 'ok', 42, ['email']]) {
        expect(
          () => parseAuthMethodsResponse(reply),
          throwsA(isA<AuthMethodsInvalidPayload>()),
        );
      }
    });

    test('Map without a boolean email is invalid, never closed', () {
      for (final reply in <dynamic>[
        <String, dynamic>{},
        {'email': 'yes'},
        {'email': 1, 'google': true},
      ]) {
        expect(
          () => parseAuthMethodsResponse(reply),
          throwsA(isA<AuthMethodsInvalidPayload>()),
        );
      }
    });
  });

  group('fetchAuthMethods', () {
    test('RPC that never completes times out instead of hanging', () async {
      await expectLater(
        fetchAuthMethods(
          () => Completer<dynamic>().future,
          timeout: const Duration(milliseconds: 50),
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('invalid payload surfaces as invalid, not as closed', () async {
      await expectLater(
        fetchAuthMethods(() async => 'not-a-map'),
        throwsA(isA<AuthMethodsInvalidPayload>()),
      );
    });

    test('5xx classifies as server, not network', () async {
      Object? caught;
      try {
        await fetchAuthMethods(
          () async => throw const PostgrestException(
            message: 'db down',
            code: '500',
          ),
        );
      } catch (e) {
        caught = e;
      }
      expect(caught, isA<PostgrestException>());
      expect(classifyAppError(caught), AppErrorKind.server);
    });

    test('a function raise (P0001) stays unknown, never network', () {
      expect(
        classifyAppError(
          const PostgrestException(message: 'raise', code: 'P0001'),
        ),
        AppErrorKind.unknown,
      );
    });
  });

  group('authMethodsRetry', () {
    test('two automatic retries, then stops', () {
      final error = Exception('x');
      expect(authMethodsRetry(0, error), const Duration(milliseconds: 300));
      expect(authMethodsRetry(1, error), const Duration(milliseconds: 600));
      expect(authMethodsRetry(2, error), isNull);
      expect(authMethodsRetry(9, error), isNull);
    });

    test('worst-case wait is bounded under one second of backoff', () {
      // 300ms + 600ms; the attempts themselves are bounded by the
      // 6s fetch timeout, so the whole lookup ends in under ~19s even
      // when every attempt hangs — against 38.2s of backoff alone before.
      final backoff = authMethodsRetry(0, Exception('x'))! +
          authMethodsRetry(1, Exception('x'))!;
      expect(backoff, const Duration(milliseconds: 900));
    });
  });
}
