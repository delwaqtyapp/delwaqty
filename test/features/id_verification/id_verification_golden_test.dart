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
import 'package:delwaqty/features/customer/id_verification/presentation/id_verification_providers.dart';
import 'package:delwaqty/features/customer/id_verification/presentation/id_verification_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../helpers/golden_harness.dart';

/// Render-only goldens for the 578 client half (PR4) at 320 dp with text
/// scale 2, EN/AR x light/dark: the customer profile status item in all four
/// states, the submit sheet, the admin id-verifications tab and the owner
/// review sheet. RPCs never fire - every provider is overridden.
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

/// One tile per state, each in its own ProviderScope so the status override
/// differs per tile.
Widget _allStates() => Scaffold(
  body: ListView(
    children: [
      for (final record in [
        IdVerificationRecord.none,
        const IdVerificationRecord(status: IdVerificationStatus.pending),
        const IdVerificationRecord(status: IdVerificationStatus.verified),
        const IdVerificationRecord(
          status: IdVerificationStatus.rejected,
          rejectionReason: 'الصورة مش واضحة',
        ),
      ])
        ProviderScope(
          overrides: [
            idVerificationStatusProvider.overrideWith((ref) async => record),
          ],
          child: const Card(child: IdVerificationStatusTile()),
        ),
    ],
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

      testWidgets('profile status item states $tag $mode', (tester) async {
        // 320x700 cut the fourth card (the rejected state) at y699 in Arabic:
        // the Arabic title wraps to two lines, so its card runs past the frame
        // while the English one fits. 830 is the height that shows all four.
        setGoldenViewport(tester, size: const Size(320, 830));
        await tester.pumpWidget(_wrap(_allStates(), locale, dark: dark));
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(ListView),
          matchesGoldenFile('goldens/id_verification_states_${tag}_$mode.png'),
        );
      });

      testWidgets('submit sheet $tag $mode', (tester) async {
        setGoldenViewport(tester, size: const Size(320, 700));
        await tester.pumpWidget(
          _wrap(
            Scaffold(body: IdVerificationSheet(pickImage: () async => null)),
            locale,
            dark: dark,
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(IdVerificationSheet),
          matchesGoldenFile('goldens/id_verification_sheet_${tag}_$mode.png'),
        );
      });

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

  testWidgets('status item opens the sheet only when tappable', (tester) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    Future<void> pumpWith(IdVerificationRecord record) => tester.pumpWidget(
      _wrap(
        const Scaffold(body: IdVerificationStatusTile()),
        const Locale('ar'),
        overrides: [
          idVerificationStatusProvider.overrideWith((ref) async => record),
        ],
      ),
    );

    await pumpWith(IdVerificationRecord.none);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(IdVerificationStatusTile));
    await tester.pumpAndSettle();
    expect(find.byType(IdVerificationSheet), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await pumpWith(
      const IdVerificationRecord(status: IdVerificationStatus.pending),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(IdVerificationStatusTile));
    await tester.pumpAndSettle();
    expect(find.byType(IdVerificationSheet), findsNothing);
  });

  testWidgets('submit stays disabled until a photo is picked', (tester) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    var picks = 0;
    // 1x1 transparent PNG, so Image.memory can decode the preview.
    final png = Uint8List.fromList(const [
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      0x00,
      0x00,
      0x00,
      0x0D,
      0x49,
      0x48,
      0x44,
      0x52,
      0x00,
      0x00,
      0x00,
      0x01,
      0x00,
      0x00,
      0x00,
      0x01,
      0x08,
      0x06,
      0x00,
      0x00,
      0x00,
      0x1F,
      0x15,
      0xC4,
      0x89,
      0x00,
      0x00,
      0x00,
      0x0D,
      0x49,
      0x44,
      0x41,
      0x54,
      0x78,
      0x9C,
      0x62,
      0x00,
      0x01,
      0x00,
      0x00,
      0x05,
      0x00,
      0x01,
      0x0D,
      0x0A,
      0x2D,
      0xB4,
      0x00,
      0x00,
      0x00,
      0x00,
      0x49,
      0x45,
      0x4E,
      0x44,
      0xAE,
      0x42,
      0x60,
      0x82,
    ]);
    await tester.pumpWidget(
      _wrap(
        Scaffold(
          body: IdVerificationSheet(
            pickImage: () async {
              picks++;
              return (bytes: png, name: 'id.jpg');
            },
          ),
        ),
        const Locale('ar'),
      ),
    );
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    await tester.tap(find.text('صوّر البطاقة'));
    await tester.pumpAndSettle();
    expect(picks, 1);
    final after = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(after.onPressed, isNotNull);
  });
}
