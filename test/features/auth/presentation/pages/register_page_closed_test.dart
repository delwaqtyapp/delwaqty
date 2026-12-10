import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:postgrest/postgrest.dart';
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
  testWidgets('closed: hides the form and shows the friendly message (EN)', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(() async => const AuthMethods(email: false), 'en'),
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

  testWidgets('lookup failure shows retry, never the closed card', (
    tester,
  ) async {
    await tester.pumpWidget(_app(() async => throw Exception('x'), 'en'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signup_lookup_failed_card')), findsOneWidget);
    expect(find.byKey(const Key('signup_closed_card')), findsNothing);
    expect(find.byType(Form), findsNothing);
  });

  testWidgets('retry re-runs the lookup and shows the form on success', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    // The provider auto-retries a failed lookup (Riverpod default), so the
    // flag keeps every automatic attempt failing until the retry card is
    // up; flipping it proves the manual retry itself re-runs the lookup.
    var shouldFail = true;
    await tester.pumpWidget(
      _app(() async {
        if (shouldFail) throw Exception('x');
        return const AuthMethods(email: true);
      }, 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signup_lookup_failed_card')), findsOneWidget);
    shouldFail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(Form), findsOneWidget);
    expect(find.byKey(const Key('signup_lookup_failed_card')), findsNothing);
    expect(find.byKey(const Key('signup_closed_card')), findsNothing);
  });

  testWidgets('retry still failing stays on the retry card', (tester) async {
    await tester.pumpWidget(_app(() async => throw Exception('x'), 'en'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signup_lookup_failed_card')), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signup_lookup_failed_card')), findsOneWidget);
    expect(find.byKey(const Key('signup_closed_card')), findsNothing);
    expect(find.byType(Form), findsNothing);
  });

  testWidgets('5xx shows the retry card with server text, never closed', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        () async => throw const PostgrestException(
          message: 'db down',
          code: '500',
        ),
        'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signup_lookup_failed_card')), findsOneWidget);
    expect(find.byKey(const Key('signup_closed_card')), findsNothing);
    expect(
      find.text('A server error occurred. Please try again shortly.'),
      findsOneWidget,
    );
    expect(find.text('Network error. Check your connection.'), findsNothing);
    expect(find.byType(Form), findsNothing);
  });

  testWidgets('timeout shows the retry card with timeout text', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(() async => throw TimeoutException('lookup timed out'), 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signup_lookup_failed_card')), findsOneWidget);
    expect(find.byKey(const Key('signup_closed_card')), findsNothing);
    expect(
      find.text('The request took too long. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Network error. Check your connection.'), findsNothing);
  });

  testWidgets('invalid payload shows the retry card, never the closed card', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        () async => throw const AuthMethodsInvalidPayload('String'),
        'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signup_lookup_failed_card')), findsOneWidget);
    expect(find.byKey(const Key('signup_closed_card')), findsNothing);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(find.byType(Form), findsNothing);
  });

  testWidgets('Arabic retry card renders on a small viewport', (tester) async {
    // 360x640 dp: a village phone. The card, title, body and retry button
    // must all fit without an overflow error.
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(() async => throw Exception('x'), 'ar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('signup_lookup_failed_card')), findsOneWidget);
    expect(find.byKey(const Key('signup_closed_card')), findsNothing);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('حدث خطأ ما. يرجى المحاولة مرة أخرى.'), findsOneWidget);
  });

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
