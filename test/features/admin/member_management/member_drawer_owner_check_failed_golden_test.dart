import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/member_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_drawer.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/permission_denials_section.dart'
    show viewerIsOwnerProvider;
import 'package:delwaqty/features/admin/member_management/presentation/widgets/verified_badge_section.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';

/// Render-only goldens for the owner lookup failing inside the member drawer.
///
/// The recovery card is the only thing anyone sees when the owner check cannot
/// be made, and until now no golden rendered it: the drawer's other goldens stub
/// the lookup as "not the owner", so the card never appeared there. That is how
/// it shipped reading one word per line at 320 dp and text scale 2, which is the
/// width this drawer actually gets. Pinning the state here keeps it readable.
void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  const profile = <String, dynamic>{
    'member': <String, dynamic>{
      'role': 'customer',
      'user_type': 'customer',
      'email': 'm@example.com',
      'full_name': 'Test Member',
    },
    'region': <String, dynamic>{},
    'permissions': <String, dynamic>{'can_moderate': true},
    'last_seen': null,
  };

  Future<void> pumpDrawer(
    WidgetTester tester, {
    required Locale locale,
    required bool dark,
  }) async {
    setGoldenViewport(tester, size: const Size(320, 3200));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberOpsProfileProvider.overrideWith((ref, id) async => profile),
          memberVerificationProvider.overrideWith(
            (ref, id) async => <String, dynamic>{
              'status': 'approved',
              'attempts_count': 1,
              'rejection_reason': null,
              'reviewed_by': null,
              'created_at': '2026-01-01 10:00',
            },
          ),
          memberFinancialSummaryProvider.overrideWith((ref, id) async => null),
          memberTimelineProvider.overrideWith(
            (ref, id) async => <Map<String, dynamic>>[],
          ),
          memberComplaintsProvider.overrideWith(
            (ref, id) async => <Map<String, dynamic>>[],
          ),
          memberSanctionsProvider.overrideWith(
            (ref, id) async => <Map<String, dynamic>>[],
          ),
          memberSupportRoomsProvider.overrideWith(
            (ref, id) async => <Map<String, dynamic>>[],
          ),
          verifiedBadgeStatusProvider.overrideWith(
            (ref, id) async => <String, dynamic>{},
          ),
          adminIsOwnerProvider.overrideWith((ref) async => false),
          // The state this file exists for: the owner lookup fails, so the card
          // that would otherwise hide itself forever has to say so and offer a
          // way back.
          viewerIsOwnerProvider.overrideWith(
            (ref) async => throw Exception('owner lookup offline'),
          ),
          adminDetailProvider.overrideWith((ref, id) async => null),
          adminPermissionsProvider.overrideWith(
            (ref, id) async => <String, dynamic>{'grants': <String>[]},
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          darkTheme: AppTheme.darkTheme(fontFamily: 'Cairo'),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: const Scaffold(
            body: RepaintBoundary(
              key: ValueKey('capture'),
              child: MemberDrawer(memberId: 'member-1'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  }

  final variants = <String, ({Locale locale, bool dark})>{
    'en_light': (locale: const Locale('en'), dark: false),
    'en_dark': (locale: const Locale('en'), dark: true),
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };

  for (final entry in variants.entries) {
    testWidgets('owner lookup failed shows the recovery card ${entry.key}', (
      tester,
    ) async {
      await pumpDrawer(
        tester,
        locale: entry.value.locale,
        dark: entry.value.dark,
      );
      // The card has to be there at all: a missing card would otherwise only
      // show up as a pixel difference, with no clue which way it went.
      expect(find.byIcon(Icons.error_outline), findsWidgets);
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile(
          'goldens/member_drawer_owner_check_failed_${entry.key}.png',
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
