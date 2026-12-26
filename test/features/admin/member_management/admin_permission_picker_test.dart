import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/auth/admin_permission_labels.dart';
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
    // Money: all 6 locked; the granted FINANCIAL_VIEW is not counted. It is the
    // only fully locked group left. Admins used to sit beside it reading
    // "6 owner only", and the picker no longer renders that group at all: 1433
    // refuses every ADMIN_* code in grant_admin_permission, so the words would
    // now be false - the owner is refused too, and nobody can be granted one.
    // The rule that hides a group with nothing to offer is pinned by the next
    // test against the catalogue rather than by this string.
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

  testWidgets('a group with nothing left to offer is not rendered', (t) async {
    setGoldenViewport(t, size: const Size(640, 6000), devicePixelRatio: 2);
    await t.pumpWidget(_app(granted: granted, isOwner: true, onTap: (_) {}));
    await t.pumpAndSettle();
    final l10n = AppLocalizations.of(
      t.element(find.byType(AdminPermissionPicker)),
    );
    var hidden = 0;
    for (final e in kAdminPermissionGroups.entries) {
      final offered = e.value.where((c) => !adminPermissionGatesNothing(c));
      final header = find.text(adminPermissionGroupLabel(l10n, e.key));
      if (offered.isEmpty) {
        hidden++;
        expect(
          header,
          findsNothing,
          reason:
              '${e.key.name} holds no code the server accepts a grant for, so '
              'it must not appear as a group at all',
        );
      } else {
        expect(header, findsOneWidget, reason: '${e.key.name} is missing');
      }
    }
    // A catalogue where every group still has something to offer would leave
    // this test passing without testing anything.
    expect(hidden, greaterThan(0));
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
          // Nothing left to open: Money holds a grant so it is already open,
          // and the Admins group is not rendered at all any more (1433 refuses
          // every ADMIN_* code, leaving the group with nothing to offer).
          expect(
            find.text(
              e.value.locale.languageCode == 'ar' ? 'الأدمن' : 'Admins',
            ),
            findsNothing,
          );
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
