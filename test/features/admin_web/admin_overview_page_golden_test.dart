import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_overview_page.dart';
import 'package:delwaqty/features/admin/domain/entities/admin_overview.dart';
import 'package:delwaqty/features/admin/presentation/providers/admin_overview_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../helpers/golden_harness.dart';

/// Render-only goldens for the P1 admin redesign (overview page):
/// purple-gradient hero + GlassCard KPI cards, EN/AR x light/dark.
/// The provider is overridden with fixtures; no RPC ever fires.
const _stats = AdminOverviewStats(
  users: 1200,
  merchants: 85,
  orders: 3400,
  drivers: 12,
  serviceBookings: 640,
);

Widget _wrap(Widget child, Locale locale, {bool dark = false}) => ProviderScope(
  overrides: [adminOverviewStatsProvider.overrideWith((ref) async => _stats)],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: dark
        ? AppTheme.darkTheme(fontFamily: 'Cairo')
        : AppTheme.lightTheme(fontFamily: 'Cairo'),
    home: Scaffold(body: child),
  ),
);

/// Tolerant comparator, scoped to this file only (restored in tearDownAll).
/// CI's runner rasterizes text a hair differently from the machines these
/// goldens are generated on (0.04-0.11% of pixels, glyph edges only, same
/// Flutter version and fonts), so a strict byte match fails there without
/// any layout change. 0.2% still catches any real layout, wrap or colour
/// regression, which moves orders of magnitude more pixels.
class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);

  static const _maxDiff = 0.002;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent > _maxDiff) {
      final error = await generateFailureOutput(result, golden, basedir);
      throw FlutterError(error);
    }
    if (!result.passed) {
      result.dispose();
    }
    return true;
  }
}

void main() {
  late GoldenFileComparator previousComparator;

  setUpAll(() async {
    previousComparator = goldenFileComparator;
    goldenFileComparator = _TolerantComparator(
      (goldenFileComparator as LocalFileComparator).basedir.resolve(
        'admin_overview_page_golden_test.dart',
      ),
    );
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  tearDownAll(() => goldenFileComparator = previousComparator);

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    final tag = locale.languageCode;

    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';

      testWidgets('overview page $tag $mode', (tester) async {
        setGoldenViewport(tester, size: const Size(1024, 900));
        await tester.pumpWidget(
          _wrap(const AdminOverviewPage(), locale, dark: dark),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(AdminOverviewPage),
          matchesGoldenFile('goldens/admin_overview_page_${tag}_$mode.png'),
        );
      });
    }
  }
}
