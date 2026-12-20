import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/register_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

Widget _app(Future<AuthMethods> Function() methods, String lang) {
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith(_FakeAuthNotifier.new),
      authMethodsProvider.overrideWith((ref) => methods()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale(lang),
      home: const RegisterPage(),
    ),
  );
}

void main() {
  test('auth methods parser preserves an explicit email false', () {
    final methods = parseAuthMethodsResponse({
      'email': false,
      'facebook': false,
      'google': true,
    });
    expect(methods.email, isFalse);
    expect(methods.google, isTrue);
  });

  test('auth methods parser treats a missing email answer as malformed', () {
    expect(
      () => parseAuthMethodsResponse({'facebook': false, 'google': false}),
      throwsFormatException,
    );
  });

  testWidgets('closed: hides the form and shows the friendly message (EN)', (
    tester,
  ) async {
    // google is passed explicitly: since 1364 AuthMethods defaults every
    // method to false, so a bare `AuthMethods(email: false)` no longer means
    // "Google is available". This case is about the card naming Google when
    // the server actually said so.
    await tester.pumpWidget(
      _app(() async => const AuthMethods(email: false, google: true), 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signup_closed_card')), findsOneWidget);
    expect(find.text('New sign-ups open soon'), findsOneWidget);
    expect(find.byType(Form), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.textContaining('Google'), findsOneWidget);
  });

  testWidgets('closed: message is in Arabic', (tester) async {
    await tester.pumpWidget(
      _app(() async => const AuthMethods(email: false), 'ar'),
    );
    await tester.pumpAndSettle();
    expect(find.text('التسجيل الجديد يفتح قريبًا'), findsOneWidget);
    expect(find.byType(Form), findsNothing);
  });

  testWidgets('closed without Google: no Google line', (tester) async {
    await tester.pumpWidget(
      _app(() async => const AuthMethods(email: false, google: false), 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Google'), findsNothing);
  });

  testWidgets(
    'lookup failure offers retry instead of saying sign-up is closed',
    (tester) async {
      var lookups = 0;
      await tester.pumpWidget(
        _app(() async {
          lookups++;
          if (lookups == 1) throw Exception('network unavailable');
          return const AuthMethods(email: false);
        }, 'en'),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('signup_closed_card')), findsNothing);
      expect(find.byType(Form), findsNothing);
      expect(
        find.text('Something went wrong. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(lookups, 1);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(lookups, 2);
      // A successful explicit false remains the closed-signup product decision.
      expect(find.byKey(const Key('signup_closed_card')), findsOneWidget);
      expect(find.text('New sign-ups open soon'), findsOneWidget);
    },
  );

  testWidgets('open: shows the form and no closed card', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(() async => const AuthMethods(email: true), 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Form), findsOneWidget);
    expect(find.byKey(const Key('signup_closed_card')), findsNothing);
  });
}
