import 'dart:io';

import 'package:delwaqty/features/admin/presentation/widgets/admin_page_header.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {double width = 800, bool still = false}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(size: Size(width, 900), disableAnimations: still),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  test('every GenieKind asset path exists', () {
    for (final k in GenieKind.values) {
      expect(File(k.path).existsSync(), isTrue, reason: k.path);
    }
  });

  test('every GenieKind points at one of the eight approved scenes', () {
    const scenes = {
      'assets/egypt/genie/scene_rate.webp',
      'assets/egypt/genie/scene_delivery.webp',
      'assets/egypt/genie/scene_door_handover.webp',
      'assets/egypt/genie/scene_carry_order.webp',
      'assets/egypt/genie/scene_cart.webp',
      'assets/egypt/genie/scene_empty_state.webp',
      'assets/egypt/genie/scene_order_success.webp',
      'assets/egypt/genie/scene_search_empty.webp',
    };
    // All eight scenes are in use, and no kind can point at older art.
    expect(GenieKind.values.map((k) => k.path).toSet(), scenes);
    for (final scene in scenes) {
      final file = File(scene);
      expect(file.existsSync(), isTrue, reason: scene);
      // Approved 512px WebP scenes measure 31.6-48.3KB; cap at 50KB so
      // the bundle stays light on weak devices.
      expect(file.lengthSync(), lessThanOrEqualTo(50000), reason: scene);
    }
  });

  testWidgets('GenieCorner keeps the child size at width 800', (t) async {
    const key = Key('c');
    await t.pumpWidget(
      _app(
        const SingleChildScrollView(
          child: GenieCorner(
            kind: GenieKind.adminSettings,
            child: SizedBox(key: key, height: 120, width: double.infinity),
          ),
        ),
      ),
    );
    expect(t.getSize(find.byKey(key)).width, 800);
    expect(find.byType(GenieArt), findsOneWidget);
  });

  testWidgets('GenieCorner is hidden below 600', (t) async {
    await t.pumpWidget(
      _app(
        const GenieCorner(
          kind: GenieKind.adminSettings,
          child: SizedBox(height: 50),
        ),
        width: 400,
      ),
    );
    expect(find.byType(GenieArt), findsNothing);
  });

  testWidgets('AdminPageHeader with art keeps its size at 800', (t) async {
    await t.pumpWidget(_app(const AdminPageHeader(title: 'T', subtitle: 's')));
    final plain = t.getSize(find.byType(AdminPageHeader));
    await t.pumpWidget(
      _app(
        const AdminPageHeader(
          title: 'T',
          subtitle: 's',
          art: GenieKind.adminUsers,
        ),
      ),
    );
    expect(t.getSize(find.byType(AdminPageHeader)), plain);
    expect(find.byType(GenieArt), findsOneWidget);
  });

  testWidgets('GenieLoader slot is 36dp and static with reduced motion', (
    t,
  ) async {
    await t.pumpWidget(_app(const Center(child: GenieLoader()), still: true));
    expect(t.getSize(find.byType(GenieArt)).height, 36);
    final a = t.getTopLeft(find.byType(GenieArt));
    await t.pump(const Duration(milliseconds: 700));
    expect(t.getTopLeft(find.byType(GenieArt)), a);
    final h = t.ensureSemantics();
    await t.pump();
    final label = AppLocalizations.of(t.element(find.byType(GenieLoader)))
        .loading;
    expect(find.bySemanticsLabel(label), findsWidgets);
    h.dispose();
  });
}
