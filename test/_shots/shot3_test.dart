import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/work_with_us/data/work_request_repository.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_approval_popup.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _R implements WorkRequestRepository {
  @override
  Future<WorkRequest?> latest() async => const WorkRequest(
    id: 'z',
    accountType: 'driver',
    service: 'car',
    displayName: 'x',
    status: 'rejected',
    rejectionReason: 'صورة البطاقة غير واضحة',
  );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> snap(WidgetTester t, GlobalKey key, String name) async {
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final d = await img.toByteData(format: ui.ImageByteFormat.png);
    File('/tmp/w/shots/$name.png').writeAsBytesSync(d!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    final l = FontLoader('Cairo');
    for (final w in [300, 400, 500, 600, 700, 800, 900]) {
      l.addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Cairo-$w.ttf').readAsBytesSync(),
          ),
        ),
      );
    }
    await l.load();
    final m = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File(
              '/tmp/w/fl/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf',
            ).readAsBytesSync(),
          ),
        ),
      );
    await m.load();
    for (final fam in [
      'Ahem',
      'Roboto',
      '.SF UI Display',
      '.AppleSystemUIFont',
    ]) {
      final r = FontLoader(fam)
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File('assets/fonts/Cairo-600.ttf').readAsBytesSync(),
            ),
          ),
        );
      await r.load();
    }
  });
  for (final dark in [true, false]) {
    testWidgets('work page ${dark ? 'dark' : 'light'}', (t) async {
      final key = GlobalKey();
      t.view.physicalSize = const Size(1080, 2600);
      t.view.devicePixelRatio = 2.75;
      final th = dark
          ? AppTheme.darkTheme(arabicFirstText: true)
          : AppTheme.lightTheme(arabicFirstText: true);
      final th2 = th.copyWith(
        appBarTheme: th.appBarTheme.copyWith(
          titleTextStyle: (th.appBarTheme.titleTextStyle ?? const TextStyle())
              .copyWith(fontFamily: 'Cairo'),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            textStyle: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w700,
              fontSize: 16,
            ),
          ),
        ),
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [workRequestRepositoryProvider.overrideWithValue(_R())],
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              theme: th2,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ar'),
              home: WorkWithUsPage(
                pickImage: () async => (bytes: Uint8List(3), name: 'a.jpg'),
              ),
            ),
          ),
        ),
      );
      await t.runAsync(() async {
        for (final a in [
          ...Directory('assets/auth').listSync().map((e) => e.path),
        ]) {
          await precacheImage(AssetImage(a), key.currentContext!);
        }
      });
      await t.pumpAndSettle();
      await snap(t, key, 'work_rej_${dark ? 'dark' : 'light'}');
      await t.tap(find.text('كابتن توصيل'));
      await t.pumpAndSettle();
      await t.tap(find.byType(DropdownButton<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('موتوسيكل').last);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'أحمد محمد');
      await t.tap(find.byKey(const ValueKey('doc_id_card')));
      await t.pumpAndSettle();
      await snap(t, key, 'work_form_${dark ? 'dark' : 'light'}');
    });
  }
  for (final dk in [true, false])
    testWidgets('approval popup $dk', (t) async {
      final key = GlobalKey();
      t.view.physicalSize = const Size(1080, 2200);
      t.view.devicePixelRatio = 2.75;
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme:
                (dk
                        ? AppTheme.darkTheme(arabicFirstText: true)
                        : AppTheme.lightTheme(arabicFirstText: true))
                    .copyWith(
                      filledButtonTheme: FilledButtonThemeData(
                        style: FilledButton.styleFrom(
                          textStyle: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ar'),
            home: Builder(
              builder: (c) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => showWorkApprovedDialog(
                      c,
                      const WorkRequest(
                        id: 'a',
                        accountType: 'driver',
                        service: 'car',
                        displayName: 'x',
                        status: 'approved',
                      ),
                    ),
                    child: const Text('go'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('go'));
      await t.runAsync(() async {
        for (final a in Directory('assets/auth').listSync()) {
          await precacheImage(AssetImage(a.path), key.currentContext!);
        }
      });
      await t.pumpAndSettle();
      await snap(t, key, 'work_popup_$dk');
    });
}
