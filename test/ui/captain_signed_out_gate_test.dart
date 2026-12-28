import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/driver/financial/presentation/pages/driver_financial_center_page.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_access_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// A captain whose session expired mid-shift is not on a cold start: the page
/// is already inside the app's router. These two screens used to print the
/// sentence alone, so the captain was told to sign in and given no way to.
/// The guard taps the action and asks the router where it landed.
class _SignedOut extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

void main() {
  for (final entry in <String, Widget Function()>{
    'the financial centre': () => const DriverFinancialCenterPage(),
    'the access screen': () => const DriverAccessPage(),
  }.entries) {
    testWidgets('${entry.key} sends a signed-out captain to /login', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/driver/financial-center',
        routes: [
          GoRoute(
            path: '/driver/financial-center',
            builder: (_, _) => entry.value(),
          ),
          GoRoute(
            path: '/login',
            builder: (_, _) => const Scaffold(body: Text('LOGIN')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authStateProvider.overrideWith(_SignedOut.new)],
          child: MaterialApp.router(
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();

      final action = find.byType(FilledButton);
      expect(
        action,
        findsOneWidget,
        reason:
            'the signed-out state must offer '
            'a way in, not just a sentence',
      );

      await tester.tap(action);
      // Not pumpAndSettle: the empty state's illustration bounces forever.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // The pushed page is on screen. (The router's currentConfiguration keeps
      // reporting the base match for an imperative push, so it is not the
      // assertion to use here.)
      expect(find.text('LOGIN'), findsOneWidget);
      expect(router.canPop(), isTrue);
    });
  }
}
