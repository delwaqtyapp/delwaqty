import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/errors/error_handler.dart';
import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

const _raw =
    "ClientException with SocketException: Failed host lookup: "
    "'x.supabase.co' (OS Error: No address associated with hostname, "
    "errno = 7), uri=https://x.supabase.co/auth/v1/token?grant_type=refresh_token";

class _FakeDbError {
  const _FakeDbError({
    required this.message,
    required this.code,
    required this.hint,
  });

  final String message;
  final String code;
  final String hint;
}

Future<AppLocalizations> _l10n(WidgetTester t, String code) async {
  late AppLocalizations l;
  await t.pumpWidget(
    MaterialApp(
      locale: Locale(code),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (c) {
          l = AppLocalizations.of(c);
          return const SizedBox();
        },
      ),
    ),
  );
  return l;
}

void main() {
  test('raw transport text never survives handleException', () {
    for (final e in <Object>[
      const AuthException(message: _raw),
      const ServerException(message: _raw),
      const UnexpectedException(message: _raw),
      Exception(_raw),
    ]) {
      final f = handleException(e);
      expect(f.message, kNetworkFailureText);
      expect(f.message.contains('supabase'), isFalse);
    }
  });

  test('timeout, 5xx, bad refresh token map to fixed texts', () {
    expect(
      handleException(
        const AuthException(message: 'TimeoutException after 0:00:12'),
      ).message,
      kTimeoutFailureText,
    );
    expect(
      handleException(const ServerException(message: 'boom', statusCode: 503))
          .message,
      kServerFailureText,
    );
    expect(
      handleException(
        const AuthException(
          message: 'Invalid Refresh Token: Refresh Token Not Found',
        ),
      ).message,
      kSessionFailureText,
    );
    expect(
      handleException(const AuthException(message: 'Invalid login credentials'))
          .message,
      kInvalidCredentialsText,
    );
  });

  testWidgets('authFailureText is localized AR and EN, no raw detail', (
    t,
  ) async {
    for (final code in ['ar', 'en']) {
      final l = await _l10n(t, code);
      for (final m in [_raw, kNetworkFailureText]) {
        final text = authFailureText(l, m);
        expect(text, l.noConnection);
        expect(text.contains('supabase'), isFalse);
      }
      expect(authFailureText(l, kTimeoutFailureText), l.errorTimeout);
      expect(authFailureText(l, kServerFailureText), l.errorServerIssue);
      expect(authFailureText(l, kSessionFailureText), l.authSessionExpired);
      expect(authFailureText(l, kSignInUnavailableText), l.errorServerIssue);
      expect(
        authFailureText(l, kInvalidCredentialsText),
        l.authInvalidCredentials,
      );
      expect(authFailureText(l, kTooManyAttemptsText), l.authTooManyAttempts);
      expect(
        classifyAuthFailure(kSignInUnavailableText),
        AuthFailureKind.server,
      );
      expect(
        authFailureText(l, 'Invalid login credentials'),
        l.authInvalidCredentials,
      );
    }
  });

  testWidgets('forbidden, not-found, rate-limit and cancelled failures '
      'are localized, and unknown prose never reaches the screen', (t) async {
    for (final code in ['ar', 'en', 'ru', 'de']) {
      final l = await _l10n(t, code);
      expect(authFailureText(l, kForbiddenFailureText), l.errorForbidden);
      expect(authFailureText(l, kNotFoundFailureText), l.errorNotFound);
      expect(authFailureText(l, kRateLimitFailureText), l.authTooManyAttempts);
      expect(
        authFailureText(l, '${kRateLimitWaitPrefix}30 ثانية.'),
        l.authTooManyAttempts,
      );
      expect(
        authFailureText(l, 'Sign in was cancelled by the user'),
        l.authSignInCancelled,
      );
      expect(authFailureText(l, kUnexpectedFailureText), l.somethingWentWrong);
      final unknown = authFailureText(l, 'database exploded xyz');
      expect(unknown, l.somethingWentWrong);
      expect(unknown.contains('xyz'), isFalse);
      expect(
        classifyAuthFailure(kForbiddenFailureText),
        AuthFailureKind.forbidden,
      );
      expect(
        classifyAuthFailure(kNotFoundFailureText),
        AuthFailureKind.notFound,
      );
    }
  });

  testWidgets('an English hint is never shown in an Arabic UI', (t) async {
    // A hint that arrives in English - a Postgres-generated one, or a future
    // trigger - must not be printed verbatim to an Arabic reader.
    const error = _FakeDbError(
      message: 'DUPLICATE_DRIVER_PHONE',
      code: '23505',
      hint: 'Key (phone) already exists.',
    );
    final ar = await _l10n(t, 'ar');
    expect(captainOnboardingErrorText(ar, error), ar.errorConflict);
  });

  testWidgets('captain onboarding hint is shown only in an Arabic UI', (
    t,
  ) async {
    const error = _FakeDbError(
      message: 'DUPLICATE_DRIVER_PHONE',
      code: '23505',
      hint: 'رقم الهاتف مسجل بالفعل',
    );
    final ar = await _l10n(t, 'ar');
    expect(captainOnboardingErrorText(ar, error), 'رقم الهاتف مسجل بالفعل');
    for (final code in ['en', 'ru', 'uk']) {
      final l = await _l10n(t, code);
      expect(
        captainOnboardingErrorText(l, error),
        l.errorConflict,
        reason: code,
      );
    }
  });
}
