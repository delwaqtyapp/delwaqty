import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/admin_permission_picker.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';

Widget _app({
  required Set<String> granted,
  required bool isOwner,
  required void Function(String code) onTap,
  Locale locale = const Locale('en'),
  bool dark = false,
  double scale = 1,
}) {
  ThemeData cairo(ThemeData b) =>
      b.copyWith(textTheme: b.textTheme.apply(fontFamily: 'Cairo'));
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: cairo(AppTheme.lightTheme(fontFamily: 'Cairo')),
    darkTheme: cairo(AppTheme.darkTheme(fontFamily: 'Cairo')),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        child: RepaintBoundary(
          key: const ValueKey('capture'),
          child: Material(
            child: SizedBox(
              width: 320,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: AdminPermissionPicker(
                  granted: granted,
                  isOwner: isOwner,
                  onChanged: (code, value) => onTap(code),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  const granted = {
    'MEMBER_VIEW',
    'MEMBER_WARN',
    'ORDER_VIEW',
    'FINANCIAL_VIEW',
  };

  testWidgets('groups with a grant start open, the rest closed', (t) async {
    setGoldenViewport(t, size: const Size(640, 6000), devicePixelRatio: 2);
    await t.pumpWidget(_app(granted: granted, isOwner: true, onTap: (_) {}));
    await t.pumpAndSettle();
    expect(find.text('See members'), findsOneWidget);
    expect(find.text('See orders'), findsOneWidget);
    expect(find.text('See merchants'), findsNothing);
    expect(find.text('2 of 12 on'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('state is written out, not colour alone', (t) async {
    setGoldenViewport(t, size: const Size(640, 6000), devicePixelRatio: 2);
    await t.pumpWidget(_app(granted: granted, isOwner: true, onTap: (_) {}));
    await t.pumpAndSettle();
    expect(find.text('On'), findsWidgets);
    expect(find.text('Off'), findsWidgets);
  });

  testWidgets('delegate: owner-only rows are locked, not counted, explain', (
    t,
  ) async {
    setGoldenViewport(t, size: const Size(640, 16000), devicePixelRatio: 2);
    final taps = <String>[];
    await t.pumpWidget(_app(granted: granted, isOwner: false, onTap: taps.add));
    await t.pumpAndSettle();
    expect(
      find.textContaining('can only be changed by the account owner'),
      findsOneWidget,
    );
    // Members: 12 codes, 6 owner-only (documents, location, chats, moderate,
    // ban, delete). Granted 2 (view, warn) are choosable: "2 of 6 + 6 locked".
    expect(find.text('2 of 6 on · 6 owner only'), findsOneWidget);
    // Money (7 codes: 766 added SETTLE) and Admins (6): all locked; the
    // granted FINANCIAL_VIEW is not counted.
    expect(find.text('7 owner only'), findsOneWidget);
    expect(find.text('6 owner only'), findsOneWidget);
    // Money holds a grant, so it starts open.
    expect(find.text('Owner only'), findsWidgets);
    // The admin holds FINANCIAL_VIEW; the delegate sees it as on, locked.
    expect(find.text('On · owner only'), findsOneWidget);
    await t.tap(find.text('See the money screens'));
    await t.pumpAndSettle();
    expect(
      find.text('Only the account owner can change this permission.'),
      findsOneWidget,
    );
    expect(taps, isEmpty);
    // An unlocked row still works.
    await t.tap(find.text('Warn members'));
    expect(taps, ['MEMBER_WARN']);
  });

  testWidgets('search opens matching groups, hides the rest, empty state', (
    t,
  ) async {
    setGoldenViewport(t, size: const Size(640, 6000), devicePixelRatio: 2);
    await t.pumpWidget(_app(granted: const {}, isOwner: true, onTap: (_) {}));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'wallet');
    await t.pumpAndSettle();
    expect(find.text('Manage wallets'), findsOneWidget);
    expect(find.text('Warn members'), findsNothing);
    await t.enterText(find.byType(TextField), 'zzzz');
    await t.pumpAndSettle();
    expect(find.text('No permission matches your search.'), findsOneWidget);
  });

  testWidgets('money and admin groups ask before switching on', (t) async {
    setGoldenViewport(t, size: const Size(640, 8000), devicePixelRatio: 2);
    final taps = <String>[];
    await t.pumpWidget(_app(granted: granted, isOwner: true, onTap: taps.add));
    await t.pumpAndSettle();
    await t.tap(find.text('Collect cash'));
    await t.pumpAndSettle();
    expect(find.text('Give this permission?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(taps, isEmpty);
    await t.tap(find.text('Collect cash'));
    await t.pumpAndSettle();
    await t.tap(find.text('Yes, give it'));
    await t.pumpAndSettle();
    expect(taps, ['FINANCIAL_COLLECT']);
    // Switching OFF a granted money permission does not ask.
    await t.tap(find.text('See the money screens'));
    await t.pumpAndSettle();
    expect(taps.last, 'FINANCIAL_VIEW');
    // Other groups never ask.
    await t.tap(find.text('Warn members'));
    await t.pumpAndSettle();
    expect(taps.last, 'MEMBER_WARN');
  });

  testWidgets('group headers announce expanded state', (t) async {
    setGoldenViewport(t, size: const Size(640, 6000), devicePixelRatio: 2);
    final h = t.ensureSemantics();
    await t.pumpWidget(_app(granted: granted, isOwner: true, onTap: (_) {}));
    await t.pumpAndSettle();
    expect(
      t.getSemantics(find.text('Members')),
      matchesSemantics(
        label: 'Members, 2 of 12 on',
        isButton: true,
        hasExpandedState: true,
        isExpanded: true,
        hasTapAction: true,
      ),
    );
    h.dispose();
  });

  final variants = <String, ({Locale locale, bool dark})>{
    'en_light': (locale: const Locale('en'), dark: false),
    'en_dark': (locale: const Locale('en'), dark: true),
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };
  for (final scale in const [1.0, 2.0]) {
    for (final e in variants.entries) {
      for (final owner in const [true, false]) {
        testWidgets('render ${e.key} x$scale owner=$owner', (t) async {
          setGoldenViewport(
            t,
            size: const Size(640, 6000),
            devicePixelRatio: 2,
          );
          await t.pumpWidget(
            _app(
              granted: granted,
              isOwner: owner,
              onTap: (_) {},
              locale: e.value.locale,
              dark: e.value.dark,
              scale: scale,
            ),
          );
          await t.pumpAndSettle();
          // Money holds a grant, so it is already open; also open Admins.
          await t.tap(
            find.text(
              e.value.locale.languageCode == 'ar' ? 'الأدمن' : 'Admins',
            ),
          );
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          final box = t.getRect(find.byType(AdminPermissionPicker));
          expect(box.width, lessThanOrEqualTo(320));
          final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture')),
          );
          await t.runAsync(() async {
            final img = await boundary.toImage(pixelRatio: 2);
            final d = await img.toByteData(format: ui.ImageByteFormat.png);
            Directory('test/_shots').createSync(recursive: true);
            File(
              'test/_shots/perm_${e.key}_x${scale.toInt()}_${owner ? 'owner' : 'delegate'}.png',
            ).writeAsBytesSync(d!.buffer.asUint8List());
          });
        });
      }
    }
  }
  test('catalog sanity', () => expect(kAdminPermissionCodes, isNotEmpty));
}
