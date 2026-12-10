import 'dart:async';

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

/// The screen runs against the real [authMethodsProvider]. Only the raw rpc
/// under it is replaced, so the provider's own rules - the six second deadline
/// per attempt, the payload check, the one-retry cap - are the ones under test.
/// Overriding [authMethodsProvider] itself would assert the screen against a
/// state the provider can no longer produce.
Widget _app(Future<dynamic> Function() wire, String lang) {
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith(_FakeAuthNotifier.new),
      authMethodsRpcProvider.overrideWithValue(wire),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale(lang),
      home: const RegisterPage(),
    ),
  );
}

Finder get _retryCard => find.byKey(const Key('signup_lookup_failed_card'));
Finder get _closedCard => find.byKey(const Key('signup_closed_card'));

void main() {
  testWidgets('closed: hides the form and shows the friendly message (EN)', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(() async => <String, dynamic>{'email': false}, 'en'),
    );
    await tester.pumpAndSettle();
    expect(_closedCard, findsOneWidget);
    expect(find.text('New sign-ups open soon'), findsOneWidget);
    expect(find.byType(Form), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.textContaining('Google'), findsOneWidget);
    expect(_retryCard, findsNothing);
  });

  testWidgets('closed: message is in Arabic', (tester) async {
    await tester.pumpWidget(
      _app(() async => <String, dynamic>{'email': false}, 'ar'),
    );
    await tester.pumpAndSettle();
    expect(find.text('التسجيل الجديد يفتح قريبًا'), findsOneWidget);
    expect(find.byType(Form), findsNothing);
  });

  testWidgets('closed without Google: no Google line', (tester) async {
    await tester.pumpWidget(
      _app(
        () async => <String, dynamic>{'email': false, 'google': false},
        'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Google'), findsNothing);
  });

  testWidgets('lookup failure shows retry, never the closed card', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      _app(() async {
        calls++;
        throw Exception('x');
      }, 'en'),
    );
    await tester.pumpAndSettle();
    expect(_retryCard, findsOneWidget);
    expect(_closedCard, findsNothing);
    expect(find.byType(Form), findsNothing);
    // Two attempts total, not Riverpod's ten: the first call plus one retry.
    expect(calls, 2);
  });

  testWidgets('an unreadable payload reads as unknown, not as closed', (
    tester,
  ) async {
    await tester.pumpWidget(_app(() async => <dynamic>['closed'], 'en'));
    await tester.pumpAndSettle();
    expect(_retryCard, findsOneWidget);
    expect(_closedCard, findsNothing);
    expect(find.byType(Form), findsNothing);
  });

  testWidgets('a payload without a real email flag is unknown, not closed', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(() async => <String, dynamic>{'email': 'false'}, 'en'),
    );
    await tester.pumpAndSettle();
    expect(_retryCard, findsOneWidget);
    expect(_closedCard, findsNothing);
  });

  testWidgets('a hanging lookup reaches the retry card in two attempts', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      _app(() {
        calls++;
        return Completer<dynamic>().future;
      }, 'en'),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // First attempt times out at six seconds, one retry follows 300ms later.
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 400));
    expect(_retryCard, findsNothing);
    // The retry times out too, and the card takes over.
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(_retryCard, findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(calls, 2);
  });

  testWidgets('retry re-runs the lookup and shows the form on success', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    var shouldFail = true;
    var calls = 0;
    await tester.pumpWidget(
      _app(() async {
        calls++;
        if (shouldFail) throw Exception('x');
        return <String, dynamic>{'email': true};
      }, 'en'),
    );
    await tester.pumpAndSettle();
    expect(_retryCard, findsOneWidget);
    final int before = calls;
    shouldFail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(Form), findsOneWidget);
    expect(_retryCard, findsNothing);
    expect(_closedCard, findsNothing);
    expect(calls, greaterThan(before));
  });

  testWidgets('retry still failing stays on the retry card', (tester) async {
    await tester.pumpWidget(_app(() async => throw Exception('x'), 'en'));
    await tester.pumpAndSettle();
    expect(_retryCard, findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(_retryCard, findsOneWidget);
    expect(_closedCard, findsNothing);
    expect(find.byType(Form), findsNothing);
  });
}
