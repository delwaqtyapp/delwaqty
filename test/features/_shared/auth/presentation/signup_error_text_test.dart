import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/auth/presentation/signup_error_text.dart';
import 'package:delwaqty/features/_shared/auth/presentation/email_verified_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

Future<AppLocalizations> _l10n(WidgetTester t, String lang) async {
  late AppLocalizations l;
  await t.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale(lang),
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
  testWidgets('maps server signals to friendly text (EN)', (t) async {
    final l = await _l10n(t, 'en');
    expect(
      signupErrorText(
        l,
        'SIGNUP_BUSY: too many signups right now, try again later.',
      ),
      l.authSignupBusy,
    );
    expect(
      signupErrorText(
        l,
        'For security purposes, you can only request this after 57 seconds.',
      ),
      l.authSignupWait,
    );
    expect(signupErrorText(l, 'email rate limit exceeded'), l.authSignupWait);
    expect(
      signupErrorText(
        l,
        'EMAIL_SIGNUP_NOT_ALLOWED: email signup is not open yet.',
      ),
      l.authSignupClosedBody,
    );
    expect(signupErrorText(l, 'something else'), l.authSignupFailed);
    expect(signupErrorText(l, null), l.authSignupFailed);
    expect(l.authSignupBusy, isNot(contains('SIGNUP_BUSY')));
  });

  testWidgets('Arabic texts are Arabic and differ', (t) async {
    final l = await _l10n(t, 'ar');
    expect(l.authSignupBusy, contains('حاول'));
    expect(l.authSignupWait, contains('دقيقة'));
    expect(l.authSignupBusy, isNot(l.authSignupWait));
  });

  testWidgets('link expired dialog shows title and body', (t) async {
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => showLinkExpiredDialog(c),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('This link can no longer be used'), findsOneWidget);
    expect(find.textContaining('already used'), findsOneWidget);
  });
}
