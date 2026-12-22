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

/// Render-only goldens for migration 599: the verification card's
/// approve/reject buttons must appear while the latest attempt is still
/// decidable (pending / under_review / rejected) and disappear once the
/// verification is decided (approved), because the RPC rejects a second
/// decision. 320 dp width, text scale 2, EN/AR x light/dark.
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
    required String attemptStatus,
  }) async {
    setGoldenViewport(tester, size: const Size(320, 3200));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberOpsProfileProvider.overrideWith((ref, id) async => profile),
          memberVerificationProvider.overrideWith(
            (ref, id) async => <String, dynamic>{
              'status': attemptStatus,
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
          // Both owner-only cards watch this. Unstubbed it errors, and the
          // drawer renders the could-not-check card instead of the baseline.
          viewerIsOwnerProvider.overrideWith((ref) async => false),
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
    // Expand the verification card.
    await tester.tap(find.byIcon(Icons.verified_user_outlined));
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
    testWidgets('decided attempt hides buttons ${entry.key}', (tester) async {
      await pumpDrawer(
        tester,
        locale: entry.value.locale,
        dark: entry.value.dark,
        attemptStatus: 'approved',
      );
      expect(find.text('Approve'), findsNothing);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(MemberDrawer)),
      );
      expect(find.text(l10n.approved), findsOneWidget);
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile(
          'goldens/member_drawer_verification_decided_${entry.key}.png',
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('pending attempt shows buttons ${entry.key}', (tester) async {
      await pumpDrawer(
        tester,
        locale: entry.value.locale,
        dark: entry.value.dark,
        attemptStatus: 'pending',
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(MemberDrawer)),
      );
      expect(find.text(l10n.pending), findsOneWidget);
      for (final label in [l10n.approve, l10n.reject]) {
        final labelFinder = find.text(label);
        expect(labelFinder, findsOneWidget);
        final labelWidget = tester.widget<Text>(labelFinder);
        expect(labelWidget.maxLines, 1);
        expect(labelWidget.softWrap, isFalse);
      }
      for (final icon in [Icons.check_rounded, Icons.close_rounded]) {
        final buttonFinder = find.ancestor(
          of: find.byIcon(icon),
          matching: find.byType(OutlinedButton),
        );
        expect(buttonFinder, findsOneWidget);
        final rect = tester.getRect(buttonFinder);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(320));
      }
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile(
          'goldens/member_drawer_verification_pending_${entry.key}.png',
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
