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
      'Invalid login credentials',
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
        'Invalid login credentials',
      );
    }
  });
}
