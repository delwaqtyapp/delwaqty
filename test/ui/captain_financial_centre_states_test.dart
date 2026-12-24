import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/driver/financial/presentation/pages/driver_financial_center_page.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;

/// The financial centre is a money screen, so what it shows when it has no data
/// matters as much as what it shows with data. Three states are asserted here,
/// all before any read: signed out, a profile read that failed, and a profile
/// read that came back empty. The last two used to be the same screen - both
/// said "please log in" - and neither had anything to press.
class _SignedIn extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(user: _user);
}

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required List<Override> overrides,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        // Riverpod 3 retries a failed provider by default, which keeps
        // isLoading true and hides the error state the page is being asked to
        // show. The app does not set this; the harness must.
        retry: (count, error) => null,
        overrides: overrides,
        child: const MaterialApp(
          locale: Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: DriverFinancialCenterPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('signed out, it offers a way in', (tester) async {
    await pump(
      tester,
      overrides: [authStateProvider.overrideWith(_SignedOut.new)],
    );
    expect(find.byType(FilledButton), findsOneWidget);
  });

  testWidgets('a failed profile read is an error with a retry, not a sign-in '
      'prompt', (tester) async {
    await pump(
      tester,
      overrides: [
        authStateProvider.overrideWith(_SignedIn.new),
        driverProfileProvider(_userId)
            .overrideWith((ref) async => throw Exception('offline')),
      ],
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(DriverFinancialCenterPage)),
    );
    expect(find.text(l10n.retry), findsOneWidget);
    expect(find.text(l10n.loginRequired), findsNothing);
  });

  testWidgets('an empty profile read still offers an action', (tester) async {
    await pump(
      tester,
      overrides: [
        authStateProvider.overrideWith(_SignedIn.new),
        driverProfileProvider(_userId).overrideWith((ref) async => null),
      ],
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(DriverFinancialCenterPage)),
    );
    expect(find.text(l10n.error), findsNothing);
    // Not asserting the wording: a signed-in captain with no profile row is not
    // really signed out, so this state needs its own sentence. That is a copy
    // decision; what is not acceptable is the dead end it used to be.
    expect(find.byType(FilledButton), findsOneWidget);
  });
}

class _SignedOut extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

const _userId = 'user-1';
final _user = User(
  id: _userId,
  email: 'captain@delwaqty.test',
  phone: '+201000000000',
  role: 'driver',
  createdAt: DateTime(2026, 12, 1),
);
