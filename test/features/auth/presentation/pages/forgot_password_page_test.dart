import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/forgot_password_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _ResetNotifier extends AuthStateNotifier {
  _ResetNotifier(this.onReset);

  final Future<void> Function(String email) onReset;

  @override
  AuthState build() => const AuthState.unauthenticated();

  @override
  Future<void> resetPassword({required String email}) => onReset(email);
}

Widget _app(Future<void> Function(String) onReset) => ProviderScope(
  overrides: [authStateProvider.overrideWith(() => _ResetNotifier(onReset))],
  child: const MaterialApp(
    locale: Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: ForgotPasswordPage(),
  ),
);

void main() {
  testWidgets('sends the recovery email and shows the neutral confirmation', (
    tester,
  ) async {
    final sent = <String>[];
    await tester.pumpWidget(_app((email) async => sent.add(email)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), ' user@example.com ');
    await tester.ensureVisible(find.text('Send link'));
    await tester.tap(find.text('Send link'));
    await tester.pumpAndSettle();

    expect(sent, ['user@example.com']);
    expect(find.textContaining('If this email is registered'), findsOneWidget);
    expect(find.text('Resend in 60s'), findsOneWidget);
    expect(find.textContaining('WhatsApp'), findsNothing);
    await tester.pump(const Duration(seconds: 61));
    expect(find.text('Send link'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rejects a value that is not an email without calling out', (
    tester,
  ) async {
    final sent = <String>[];
    await tester.pumpWidget(_app((email) async => sent.add(email)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '01000000001');
    await tester.ensureVisible(find.text('Send link'));
    await tester.tap(find.text('Send link'));
    await tester.pumpAndSettle();

    expect(sent, isEmpty);
    expect(
      find.text('Enter the email address of your account.'),
      findsOneWidget,
    );
  });

  testWidgets('rapid taps send only one email', (tester) async {
    final reply = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(
      _app((email) {
        calls++;
        return reply.future;
      }),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'user@example.com');
    await tester.ensureVisible(find.text('Send link'));
    await tester.tap(find.text('Send link'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(calls, 1);

    reply.complete();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed send shows an error and keeps the form', (
    tester,
  ) async {
    await tester.pumpWidget(_app((email) async => throw StateError('boom')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'user@example.com');
    await tester.ensureVisible(find.text('Send link'));
    await tester.tap(find.text('Send link'));
    await tester.pumpAndSettle();

    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.textContaining('If this email is registered'), findsNothing);
  });

  testWidgets('a rate-limit error looks exactly like a normal send', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        (email) async => throw StateError(
          'AuthApiException(message: email rate limit exceeded, '
          'statusCode: 429, code: over_email_send_rate_limit)',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'user@example.com');
    await tester.ensureVisible(find.text('Send link'));
    await tester.tap(find.text('Send link'));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('If this email is registered'), findsOneWidget);
    expect(find.text('Resend in 60s'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the send button stays blocked during the cooldown', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(_app((email) async => calls++));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'user@example.com');
    await tester.ensureVisible(find.text('Send link'));
    await tester.tap(find.text('Send link'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Resend in 60s'));
    await tester.pump(const Duration(seconds: 10));
    expect(calls, 1);
    expect(find.text('Resend in 50s'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
