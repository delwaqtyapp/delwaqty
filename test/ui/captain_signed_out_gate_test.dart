import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/driver/financial/presentation/pages/driver_financial_center_page.dart';
import 'package:delwaqty/features/driver/presentation/pages/document_management_page.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_access_page.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_dashboard_page.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_delivery_detail_page.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_delivery_hub_page.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_earnings_page.dart';
import 'package:delwaqty/features/driver/presentation/pages/vehicle_management_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// A captain whose session expired mid-shift is not on a cold start: the page
/// is already inside the app's router. These screens used to print the
/// sentence alone, so the captain was told to sign in and given no way to -
/// first the financial centre and the access screen, then the vehicle,
/// documents, delivery-detail, dashboard, delivery-hub and earnings screens
/// were found carrying the same dead end. The guard covers every captain
/// screen that can render signed out: it taps the action, asks the router
/// where it landed, and pops back to the screen it came from.
class _SignedOut extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

void main() {
  for (final entry in <String, Widget Function()>{
    'the financial centre': () => const DriverFinancialCenterPage(),
    'the access screen': () => const DriverAccessPage(),
    'the vehicle screen': () => const VehicleManagementPage(),
    'the documents screen': () => const DocumentManagementPage(),
    'the delivery detail screen': () =>
        const DriverDeliveryDetailPage(id: 'delivery-1'),
    'the dashboard screen': () => const DriverDashboardPage(),
    'the delivery hub screen': () => const DriverDeliveryHubPage(),
    'the earnings screen': () => const DriverEarningsPage(),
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

      // Push, not go: back returns to the captain screen, with its way in
      // still on it, instead of stranding the captain on the login page.
      router.pop();
      // The reverse transition outlasts a single 400ms pump (all eight
      // screens still showed LOGIN at that point in CI), so pump until the
      // pushed page leaves the tree, bounded so a broken pop still fails.
      for (var i = 0; i < 20 && find.text('LOGIN').evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('LOGIN'), findsNothing);
      expect(find.byType(FilledButton), findsOneWidget);
    });
  }
}
