import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_settings_menu_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/shared/widgets/count_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

void main() {
  late SharedPreferencesService prefs;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    prefs = SharedPreferencesService(await SharedPreferences.getInstance());
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      anonKey: 'anon',
      authOptions: FlutterAuthClientOptions(
        localStorage: const EmptyLocalStorage(),
        pkceAsyncStorage: _MemStorage(),
      ),
    );
  });
  for (final loc in ['ar', 'en']) {
    testWidgets('more $loc', (tester) async {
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

      tester.view.physicalSize = const Size(640, 8000);
      tester.view.devicePixelRatio = 2;
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            sharedPreferencesProvider.overrideWith((ref) => prefs),
            adminOrderCountsProvider.overrideWith(
              (ref) async => const AdminOrderCounts(
                total: 7,
                active: 3,
                cancelled: 1,
                today: 2,
              ),
            ),
            adminMerchantsProvider.overrideWith(
              (ref, q) async => q.status == 'pending'
                  ? [
                      {'id': '1'},
                      {'id': '2'},
                    ]
                  : <Map<String, dynamic>>[],
            ),
          ],
          child: MaterialApp(
            locale: Locale(loc),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: ThemeData(
              fontFamily: 'Cairo',
              colorSchemeSeed: const Color(0xFF5B3DF0),
            ),
            builder: (c, ch) => MediaQuery(
              data: MediaQuery.of(c)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: ch!,
            ),
            home: RepaintBoundary(
              key: key,
              child: const AdminSettingsMenuPage(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        File('/tmp/more_$loc.png').writeAsBytesSync(d!.buffer.asUint8List());
      });
    });
  }
}

class _MemStorage extends GotrueAsyncStorage {
  final _m = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => _m[key];
  @override
  Future<void> removeItem({required String key}) async => _m.remove(key);
  @override
  Future<void> setItem({required String key, required String value}) async =>
      _m[key] = value;
}
