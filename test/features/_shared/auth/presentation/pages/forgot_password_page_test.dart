import 'package:delwaqty/features/_shared/auth/presentation/pages/forgot_password_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<void> _pumpPage(WidgetTester tester) async {
  final router = GoRouter(
    initialLocation: '/forgot',
    routes: [
      GoRoute(
        path: '/forgot',
        builder: (context, state) => const ForgotPasswordPage(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const Scaffold(body: Text('login')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a one-letter TLD is rejected (single email regex)', (
    tester,
  ) async {
    await _pumpPage(tester);

    await tester.enterText(find.byType(TextFormField), 'user@dom.c');
    // The send button sits below the 600px test viewport: scroll it into
    // view first or the tap misses and nothing validates.
    await tester.ensureVisible(find.text('Send link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send link'));
    await tester.pump();

    // The old local pattern (^[^\s@]+@[^\s@]+\.[^\s@]+$) accepted this;
    // the single copy (AppValidators.email) requires a 2-7 letter TLD.
    expect(
      find.text('Enter the email address of your account.'),
      findsOneWidget,
    );
  });

  testWidgets('a plain invalid address is rejected', (tester) async {
    await _pumpPage(tester);

    await tester.enterText(find.byType(TextFormField), 'not-an-email');
    await tester.ensureVisible(find.text('Send link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send link'));
    await tester.pump();

    expect(
      find.text('Enter the email address of your account.'),
      findsOneWidget,
    );
  });
}
