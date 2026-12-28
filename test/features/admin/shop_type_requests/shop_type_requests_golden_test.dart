import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_shop_type_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/providers/shop_type_requests_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';
import 'shop_type_requests_fakes.dart';

/// Render goldens for the shop-type request queue: the pending
/// list and the approval dialog, AR/EN x light/dark. The
/// repository is faked at the provider seam; no RPC ever fires.
ThemeData _harnessTheme({required bool dark}) {
  final base = dark
      ? AppTheme.darkTheme(fontFamily: 'Cairo')
      : AppTheme.lightTheme(fontFamily: 'Cairo');
  // Same harness fix as the work-requests goldens: chip, AppBar and
  // button labels resolve to the platform font in production
  // styles; force Cairo so renders stay legible.
  return base.copyWith(
    chipTheme: base.chipTheme.copyWith(
      labelStyle: base.chipTheme.labelStyle?.copyWith(fontFamily: 'Cairo'),
      secondaryLabelStyle: base.chipTheme.secondaryLabelStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: base.outlinedButtonTheme.style?.copyWith(
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Cairo')),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Cairo')),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Cairo')),
      ),
    ),
  );
}

Widget _wrap(Locale locale, {bool dark = false}) {
  final fake = FakeShopTypeRequestsRepository(
    pages: {
      'pending:0': [
        pendingRequest(),
        pendingRequest(
          id: 'req-2',
          merchantName: 'ShowMasr Store',
          merchantType: 'general',
          requestedName: 'عطور وإكسسوارات',
        ),
      ],
      'approved:0': [approvedRequest()],
      'rejected:0': [rejectedRequest()],
    },
  );
  return ProviderScope(
    overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: _harnessTheme(dark: dark),
      home: const AdminShopTypeRequestsPage(),
    ),
  );
}

/// Tolerant comparator, scoped to this file (restored in
/// tearDownAll): CI rasterizes text a hair differently from the
/// generating machine; 0.2% still catches any real layout or
/// colour regression.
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
        'shop_type_requests_golden_test.dart',
      ),
    );
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  tearDownAll(() => goldenFileComparator = previousComparator);

  for (final locale in [const Locale('ar'), const Locale('en')]) {
    final tag = locale.languageCode;

    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';

      testWidgets('pending queue $tag $mode', (tester) async {
        setGoldenViewport(tester, size: const Size(390, 1000));
        await tester.pumpWidget(_wrap(locale, dark: dark));
        await tester.pumpAndSettle();
        await expectGoldenMatches(
          tester,
          find.byType(AdminShopTypeRequestsPage),
          'goldens/shop_type_requests_page_${tag}_$mode.png',
        );
      });
    }

    testWidgets('approve dialog $tag', (tester) async {
      setGoldenViewport(tester, size: const Size(390, 1000));
      await tester.pumpWidget(_wrap(locale));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('shopTypeApprove-req-1')),
      );
      await tester.tap(find.byKey(const Key('shopTypeApprove-req-1')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      // Grocery heads the picker list, so it is on screen without
      // scrolling the dialog; selecting it shows the chosen state
      // and enables the confirm button for the capture.
      await tester.tap(find.byKey(const Key('shopTypeOption-grocery')));
      await tester.pumpAndSettle();
      await expectGoldenMatches(
        tester,
        find.byType(AlertDialog),
        'goldens/shop_type_approve_dialog_$tag.png',
      );
    });

    // The dark dialog had no golden, which is how its selected
    // icons shipped at 2.75:1 unnoticed.
    testWidgets('approve dialog $tag dark', (tester) async {
      setGoldenViewport(tester, size: const Size(390, 1000));
      await tester.pumpWidget(_wrap(locale, dark: true));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('shopTypeApprove-req-1')),
      );
      await tester.tap(find.byKey(const Key('shopTypeApprove-req-1')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.byKey(const Key('shopTypeOption-grocery')));
      await tester.pumpAndSettle();
      await expectGoldenMatches(
        tester,
        find.byType(AlertDialog),
        'goldens/shop_type_approve_dialog_${tag}_dark.png',
      );
    });
  }
}
