import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_work_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/providers/id_verification_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/id_verification_review.dart';
import 'package:delwaqty/features/customer/id_verification/data/id_verification_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../helpers/golden_harness.dart';

/// Trap, not a defect: this file and
/// `test/features/admin/work_requests/work_requests_golden_test.dart` both pump
/// `AdminWorkRequestsPage`, and each overrides only its own tab's providers -
/// this one overrides `idVerificationsProvider` and leaves `workRequestsProvider`
/// and `workRequestDetailProvider` alone; that one does the reverse. Each frame
/// builds one tab, so neither reads the other's data today. If the page ever
/// pre-builds both tabs, or changes which tab it builds first, both frames start
/// rendering an unseeded read and neither test will say so.
/// Render-only goldens for the admin half of the ID-verification flow at
/// 320 dp with text scale 2, EN/AR x light/dark: the id-verifications tab and
/// the owner review sheet. RPCs never fire - every provider is overridden.
///
/// The customer-side cases (profile status item, submit sheet) went with the
/// widgets on 2026-12-26: the owner's instruction is that a customer is not
/// asked to confirm an account with a national ID. The server flow (578/873)
/// is untouched, so re-attaching them is one import and one call site.
final _idRows = <Map<String, dynamic>>[
  <String, dynamic>{
    'id': '44444444-4444-4444-4444-444444444444',
    'user_id': '55555555-5555-5555-5555-555555555555',
    'full_name': 'Ahmed Mahmoud',
    'phone': '+201012345678',
    'status': 'pending',
    'created_at': '2026-12-01T05:13:00Z',
  },
];

final _idDetail = <String, dynamic>{
  'id': '44444444-4444-4444-4444-444444444444',
  'user_id': '55555555-5555-5555-5555-555555555555',
  'full_name': 'Ahmed Mahmoud',
  'phone': '+201012345678',
  'id_card_path':
      '55555555-5555-5555-5555-555555555555/verification/1_idcard.jpg',
  'status': 'pending',
  'rejection_reason': null,
  'created_at': '2026-12-01T05:13:00Z',
};

ThemeData _harnessTheme({required bool dark}) {
  final base = dark
      ? AppTheme.darkTheme(fontFamily: 'Cairo')
      : AppTheme.lightTheme(fontFamily: 'Cairo');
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

Widget _wrap(
  Widget child,
  Locale locale, {
  bool dark = false,
  List<Override> overrides = const [],
}) => ProviderScope(
  overrides: [
    adminIsOwnerProvider.overrideWith((ref) async => true),
    workRequestsProvider.overrideWith((ref, status) async => const []),
    pendingWorkRequestCountsProvider.overrideWith(
      (ref) => Stream.value(const <String, int>{}),
    ),
    idVerificationsProvider.overrideWith((ref, status) async => _idRows),
    idVerificationDetailProvider.overrideWith((ref, id) async => _idDetail),
    ...overrides,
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
        'id_verification_golden_test.dart',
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

      testWidgets('admin id-verifications tab $tag $mode', (tester) async {
        setGoldenViewport(tester, size: const Size(320, 1000));
        await tester.pumpWidget(
          _wrap(
            const AdminWorkRequestsPage(focusTab: 'id-verifications'),
            locale,
            dark: dark,
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(AdminWorkRequestsPage),
          matchesGoldenFile('goldens/id_verifications_tab_${tag}_$mode.png'),
        );
      });

      testWidgets('admin review sheet $tag $mode', (tester) async {
        setGoldenViewport(tester, size: const Size(320, 1000));
        await tester.pumpWidget(
          _wrap(
            Scaffold(
              body: IdVerificationDetailSheet(
                verificationId: '44444444-4444-4444-4444-444444444444',
                scrollController: ScrollController(),
              ),
            ),
            locale,
            dark: dark,
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(IdVerificationDetailSheet),
          matchesGoldenFile('goldens/id_verification_review_${tag}_$mode.png'),
        );
      });
    }
  }
}
