import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/localization/admin_locale_provider.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/domain/entities/app_notification.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_quick_actions_page.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_notifications_panel.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Future<void> fonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(
      Future.value(
        ByteData.sublistView(
          File('assets/fonts/Cairo-400.ttf').readAsBytesSync(),
        ),
      ),
    )
    ..addFont(
      Future.value(
        ByteData.sublistView(
          File('assets/fonts/Cairo-700.ttf').readAsBytesSync(),
        ),
      ),
    );
  await fl.load();
  final mi = FontLoader('MaterialIcons')
    ..addFont(
      Future.value(
        ByteData.sublistView(
          File(
            '/tmp/w/fl/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ).readAsBytesSync(),
        ),
      ),
    );
  await mi.load();
}

Future<void> snap(WidgetTester t, GlobalKey key, String path) async {
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final d = await img.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(d!.buffer.asUint8List());
  });
}

void main() {
  for (final loc in ['ar', 'en']) {
    testWidgets('narrow $loc', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await fonts();
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final key = GlobalKey();
      final prefs = SharedPreferencesService(
        await SharedPreferences.getInstance(),
      );
      final router = GoRouter(
        initialLocation: '/admin/actions',
        routes: [
          GoRoute(
            path: '/admin/actions',
            builder: (c, s) => const AdminShell(child: AdminQuickActionsPage()),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWith((ref) => prefs),
            adminLocaleProvider.overrideWith(() => _L(Locale(loc))),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            locale: Locale(loc),
            theme: ThemeData(
              fontFamily: 'Cairo',
              colorSchemeSeed: const Color(0xFF5B3DF0),
            ),
            builder: (c, child) => RepaintBoundary(key: key, child: child),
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
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      await snap(tester, key, '/tmp/narrow_$loc.png');
    });
    testWidgets('more $loc', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'admin_locale': loc,
      });
      await fonts();
      tester.view.physicalSize = const Size(780, 1700);
      tester.view.devicePixelRatio = 2;
      final key = GlobalKey();
      final prefs = SharedPreferencesService(
        await SharedPreferences.getInstance(),
      );
      final router = GoRouter(
        initialLocation: '/admin/actions',
        routes: [
          GoRoute(
            path: '/admin/actions',
            builder: (c, s) => const AdminShell(child: AdminQuickActionsPage()),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWith((ref) => prefs),
            adminLocaleProvider.overrideWith(() => _L(Locale(loc))),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            locale: Locale(loc),
            theme: ThemeData(
              fontFamily: 'Cairo',
              colorSchemeSeed: const Color(0xFF5B3DF0),
            ),
            builder: (c, child) => RepaintBoundary(key: key, child: child),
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
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      await snap(tester, key, '/tmp/more_$loc.png');
    });
    testWidgets('notif $loc', (tester) async {
      await fonts();
      tester.view.physicalSize = const Size(780, 1500);
      tester.view.devicePixelRatio = 2;
      final key = GlobalKey();
      tester.view.physicalSize = const Size(780, 1300);
      final items = [
        AppNotification(
          id: '1',
          title: 'New top-up request',
          body: 'Top-up of 10.0 EGP awaiting your approval',
          type: NotificationType.order,
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        ),
        AppNotification(
          id: '2',
          title: 'Suspension review',
          body: 'A suspended user submitted an appeal in your region.',
          type: NotificationType.warning,
          isRead: true,
          createdAt: DateTime(2026, 11, 21),
        ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [notificationsProvider.overrideWith((ref) async => items)],
          child: MaterialApp(
            locale: Locale(loc),
            theme: ThemeData(
              fontFamily: 'Cairo',
              colorSchemeSeed: const Color(0xFF5B3DF0),
            ),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              backgroundColor: const Color(0xFF8F8CA8),
              body: RepaintBoundary(
                key: key,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Container(
                        color: const Color(0xFFF6F5FC),
                        child: Column(
                          children: [
                            const SizedBox(height: 330),
                            Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    height: 160,
                                    margin: const EdgeInsets.all(12),
                                    color: const Color(0xFFB9D0F5),
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    height: 160,
                                    margin: const EdgeInsets.all(12),
                                    color: const Color(0xFFB9EBC9),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 56,
                      right: 12,
                      width: 320,
                      child: AdminNotificationsPanelBody(
                        onClose: ([a]) async {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await snap(tester, key, '/tmp/notif_$loc.png');
    });
  }
}

class _L extends AdminLocaleNotifier {
  _L(this.l);
  final Locale l;
  @override
  Locale build() => l;
}
