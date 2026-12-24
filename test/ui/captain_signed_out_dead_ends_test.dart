import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/driver/presentation/pages/document_management_page.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_delivery_detail_page.dart';
import 'package:delwaqty/features/driver/presentation/pages/vehicle_management_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Three captain screens printed «سجّل دخول» as bare text with no control on
/// it: a captain whose session expired mid-shift was told to sign in and given
/// nothing to press. Same shape as the financial centre and the access screen,
/// and this is the same guard, extended to the pages that still had it.
class _SignedOut extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

void main() {
  for (final entry in <String, Widget Function()>{
    'the vehicle screen': () => const VehicleManagementPage(),
    'the documents screen': () => const DocumentManagementPage(),
    'the delivery detail screen': () =>
        const DriverDeliveryDetailPage(id: 'delivery-1'),
  }.entries) {
    testWidgets('${entry.key} sends a signed-out captain to /login', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/driver/screen',
        routes: [
          GoRoute(path: '/driver/screen', builder: (_, _) => entry.value()),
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
        reason: 'the signed-out state must offer a way in, not just a sentence',
      );

      await tester.tap(action);
      // Not pumpAndSettle: the empty state's illustration bounces forever.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('LOGIN'), findsOneWidget);
      expect(router.canPop(), isTrue);
    });
  }
}
