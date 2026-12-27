import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_operations_center.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_quick_actions_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_work_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/work_requests_pending_badge.dart';

import '../../../helpers/golden_harness.dart';

/// Trap, not a defect: this file and
/// `test/features/id_verification/id_verification_golden_test.dart` both pump
/// `AdminWorkRequestsPage`, and each overrides only its own tab's providers -
/// this one overrides `workRequestsProvider` and leaves `idVerificationsProvider`
/// alone; that one does the reverse. Each frame builds one tab, so neither reads
/// the other's data today. If the page ever pre-builds both tabs, or changes
/// which tab it builds first, both frames start rendering an unseeded read and
/// neither test will say so - the picture will just quietly mean something else.
/// Render-only goldens for PR2 at 320 dp with text scale 2 (#312 UI
/// review): Applications page, detail sheet, rejection dialog (with the
/// empty-reason hint showing), quick-actions urgent boxes and the
/// Members-page tile, EN/AR x light/dark. RPCs never fire - every provider
/// is overridden with fixtures.
final _listRows = <Map<String, dynamic>>[
  <String, dynamic>{
    'id': '11111111-1111-1111-1111-111111111111',
    'display_name': 'ShowMasr Store',
    'account_type': 'merchant',
    'service': null,
    'status': 'pending',
    'created_at': '2026-12-01T05:13:00Z',
  },
  <String, dynamic>{
    'id': '22222222-2222-2222-2222-222222222222',
    'display_name': 'Captain Ahmed',
    'account_type': 'driver',
    'service': 'tuk_tuk',
    'status': 'pending',
    'created_at': '2026-11-30T18:40:00Z',
  },
  <String, dynamic>{
    'id': '33333333-3333-3333-3333-333333333333',
    'display_name': 'Old Request',
    'account_type': 'provider',
    'service': 'ac_maintenance',
    'status': 'cancelled',
    'created_at': '2026-11-28T10:00:00Z',
  },
];

final _detailRow = <String, dynamic>{
  'id': '11111111-1111-1111-1111-111111111111',
  'display_name': 'ShowMasr Store',
  'account_type': 'merchant',
  'service': null,
  'full_name': 'Test Applicant',
  'email': 'store@example.com',
  'contact_phone': null,
  'phone': '+201000000000',
  'status': 'pending',
  'created_at': '2026-12-01T05:13:00Z',
  'id_card_path': 'work/111/id_card.jpg',
  'driving_license_path': null,
  'trade_license_path': 'work/111/trade_license.pdf',
  'commercial_register_path': 'work/111/commercial_register.jpg',
};

const _counts = <String, int>{'merchant': 3, 'provider': 1, 'driver': 5};

ThemeData _harnessTheme({required bool dark}) {
  final base = dark
      ? AppTheme.darkTheme(fontFamily: 'Cairo')
      : AppTheme.lightTheme(fontFamily: 'Cairo');
  // Harness-only: production resolves chip labels, the AppBar title and
  // filled-button labels to the platform font (all built from raw
  // AppTextStyles with no font family - the gap queued for the
  // member-management branch). Force Cairo here so renders stay legible.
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
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: base.elevatedButtonTheme.style?.copyWith(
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

Widget _wrap(Widget child, Locale locale, {bool dark = false}) => ProviderScope(
  overrides: [
    adminIsOwnerProvider.overrideWith((ref) async => true),
    workRequestsProvider.overrideWith((ref, status) async => _listRows),
    workRequestDetailProvider.overrideWith((ref, id) async => _detailRow),
    pendingWorkRequestCountsProvider.overrideWith(
      (ref) => Stream.value(_counts),
    ),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: _harnessTheme(dark: dark),
    home: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(2)),
      child: child,
    ),
  ),
);

Widget _sheet() => Scaffold(
  body: WorkRequestDetailSheet(
    requestId: '11111111-1111-1111-1111-111111111111',
    scrollController: ScrollController(),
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
        'work_requests_golden_test.dart',
      ),
    );
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  tearDownAll(() => goldenFileComparator = previousComparator);

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    final tag = locale.languageCode;

    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';

      testWidgets('applications page $tag $mode', (tester) async {
        setGoldenViewport(tester, size: const Size(320, 1400));
        await tester.pumpWidget(
          _wrap(const AdminWorkRequestsPage(), locale, dark: dark),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(AdminWorkRequestsPage),
          matchesGoldenFile('goldens/work_requests_page_${tag}_$mode.png'),
        );
      });

      testWidgets('detail sheet $tag $mode', (tester) async {
        setGoldenViewport(tester, size: const Size(320, 1400));
        await tester.pumpWidget(_wrap(_sheet(), locale, dark: dark));
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(WorkRequestDetailSheet),
          matchesGoldenFile('goldens/work_request_detail_${tag}_$mode.png'),
        );
      });

      testWidgets('urgent boxes $tag $mode', (tester) async {
        setGoldenViewport(tester, size: const Size(320, 600));
        await tester.pumpWidget(
          _wrap(
            const Scaffold(
              body: SingleChildScrollView(child: UrgentInboxSection()),
            ),
            locale,
            dark: dark,
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(UrgentInboxSection),
          matchesGoldenFile('goldens/work_requests_urgent_${tag}_$mode.png'),
        );
      });

      testWidgets('members tile $tag $mode', (tester) async {
        setGoldenViewport(tester, size: const Size(320, 400));
        await tester.pumpWidget(
          _wrap(
            Scaffold(
              body: Builder(
                builder: (context) => MemberQuickActionTile(
                  icon: Icons.work_outline_rounded,
                  label: AppLocalizations.of(context).workRequestsTitleShort,
                  color: Colors.teal,
                  badge: const WorkRequestsPendingBadge(),
                  onTap: () {},
                ),
              ),
            ),
            locale,
            dark: dark,
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MemberQuickActionTile),
          matchesGoldenFile(
            'goldens/work_requests_members_tile_${tag}_$mode.png',
          ),
        );
      });
    }

    testWidgets('rejection dialog $tag', (tester) async {
      setGoldenViewport(tester, size: const Size(320, 1400));
      await tester.pumpWidget(_wrap(_sheet(), locale));
      await tester.pumpAndSettle();
      // Open the rejection dialog from the sheet, then press Reject with an
      // empty reason so the required-hint state is what gets captured.
      final l10n = AppLocalizations.of(
        tester.element(find.byType(WorkRequestDetailSheet)),
      );
      await tester.tap(find.widgetWithText(OutlinedButton, l10n.reject));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, l10n.reject));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AlertDialog),
        matchesGoldenFile('goldens/work_request_reject_dialog_$tag.png'),
      );
    });
  }
}
