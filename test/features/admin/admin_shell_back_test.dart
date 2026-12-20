import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/localization/admin_locale_provider.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_notifications_panel.dart';
import 'package:delwaqty/domain/entities/app_notification.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  late GoRouter router;

  Future<void> pumpShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1290, 2823);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final prefs = SharedPreferencesService(
      await SharedPreferences.getInstance(),
    );
    GoRoute page(String path) => GoRoute(
      path: path,
      builder: (context, state) => const AdminShell(child: SizedBox.expand()),
    );
    router = GoRouter(
      initialLocation: '/admin',
      routes: [page('/admin'), page('/admin/members'), page('/admin/orders')],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWith((ref) => prefs),
          adminLocaleSelectionProvider.overrideWith(
            AdminLocaleSelectionNotifier.new,
          ),
          notificationsProvider.overrideWith(
            (ref) async => const <AppNotification>[],
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String location() =>
      router.routerDelegate.currentConfiguration.last.matchedLocation;

  testWidgets('back with the drawer open closes the drawer only', (
    tester,
  ) async {
    await pumpShell(tester);
    router.go('/admin/members');
    await tester.pumpAndSettle();
    final scaffold = tester.state<ScaffoldState>(find.byType(Scaffold).first);
    scaffold.openDrawer();
    await tester.pumpAndSettle();
    expect(scaffold.isDrawerOpen, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(scaffold.isDrawerOpen, isFalse);
    expect(location(), '/admin/members');
  });

  testWidgets('back on a deep pushed page pops one level', (tester) async {
    await pumpShell(tester);
    router.push('/admin/members');
    await tester.pumpAndSettle();
    router.push('/admin/orders');
    await tester.pumpAndSettle();
    expect(location(), '/admin/orders');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(location(), '/admin/members');
  });

  testWidgets('back on a section with no stack goes to the dashboard', (
    tester,
  ) async {
    await pumpShell(tester);
    router.go('/admin/orders');
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(location(), '/admin');
  });

  testWidgets('back on the dashboard asks before leaving', (tester) async {
    await pumpShell(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(location(), '/admin');
  });

  testWidgets('back with the notifications panel open closes only the panel', (
    tester,
  ) async {
    await pumpShell(tester);
    router.go('/admin/members');
    await tester.pumpAndSettle();
    AdminNotificationsPanel.open(tester.element(find.byType(Scaffold).first));
    await tester.pumpAndSettle();
    expect(find.byType(AdminNotificationsPanelBody), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(AdminNotificationsPanelBody), findsNothing);
    expect(location(), '/admin/members');
    AdminNotificationsPanel.resetForTesting();
  });
}
