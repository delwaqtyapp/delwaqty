import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  testWidgets('glass menu Approvals entry navigates to the Approval Center', (
    tester,
  ) async {
      // W-fix follow-up: #506 fixed only the sidebar's _navigateTo and its
      // comment claimed the sidebar was the only admin surface using `go`.
      // The glass menu (AdminMenuButton -> buildAdminDrawerEntries) was a
      // second one: its Approvals entry left the app on #/admin. This
      // guards the glass-menu entry wiring (the live-web behaviour still
      // needs a re-drive to confirm).
      final router = GoRouter(
        initialLocation: '/admin',
        routes: [
          GoRoute(
            path: '/admin',
            builder: (context, state) =>
                const Scaffold(body: Text('admin home')),
          ),
          GoRoute(
            path: '/admin/approvals',
            builder: (context, state) =>
                const Scaffold(body: Text('approvals page')),
          ),
        ],
      );
      late WidgetRef capturedRef;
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
            builder: (context, child) => Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return child!;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ctx = tester.element(find.text('admin home'));
      final entries = buildAdminDrawerEntries(
        ctx,
        permissionsLoaded: true,
        isOwner: true,
        codes: const {},
      );
      final approvals = entries.firstWhere(
        (e) => e.id == 'admin-/admin/approvals',
      );
      approvals.onTap(ctx, capturedRef);
      await tester.pumpAndSettle();

      expect(find.text('approvals page'), findsOneWidget);
      expect(
        GoRouterState.of(tester.element(find.text('approvals page')))
            .matchedLocation,
        '/admin/approvals',
      );
    },
  );

  testWidgets(
    'glass menu entry for the active route does not stack a duplicate',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/admin/approvals',
        routes: [
          GoRoute(
            path: '/admin',
            builder: (context, state) =>
                const Scaffold(body: Text('admin home')),
          ),
          GoRoute(
            path: '/admin/approvals',
            builder: (context, state) =>
                const Scaffold(body: Text('approvals page')),
          ),
        ],
      );
      late WidgetRef capturedRef;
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
            builder: (context, child) => Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return child!;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ctx = tester.element(find.text('approvals page'));
      final entries = buildAdminDrawerEntries(
        ctx,
        permissionsLoaded: true,
        isOwner: true,
        codes: const {},
      );
      final approvals = entries.firstWhere(
        (e) => e.id == 'admin-/admin/approvals',
      );
      approvals.onTap(ctx, capturedRef);
      await tester.pumpAndSettle();

      // Still on the same page, with no duplicate pushed on top.
      expect(find.text('approvals page'), findsOneWidget);
      expect(
        GoRouterState.of(tester.element(find.text('approvals page')))
            .matchedLocation,
        '/admin/approvals',
      );
    },
  );
}
