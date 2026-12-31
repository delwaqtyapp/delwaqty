import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

/// The frame the other twelve drawer goldens cannot produce: the LONGEST value
/// each badge slot can hold, at text scale 2, 320 dp wide.
///
/// Every other member-drawer golden renders the shortest label in its registry
/// (`customer`, `active`, `unverified`), so a chip that ellipsized the longest
/// one passed all of them. At 320 dp and scale 2 the role and account slots are
/// 125 dp wide and `مسؤول محافظة`, `الحساب مُعطّل` and `Governorate Admin` all
/// measured 125.0 of 125.0, leaving `مسؤول مد…` and `الحساب فع…` on screen. The
/// cut took the word the chip exists to carry: `مسؤول` is the same prefix for
/// محافظة / مركز / قرية / دولة, and `الحساب …` no longer separates معطّل from
/// موقوف or مقيّد.
///
/// So this frame carries `governorate_admin`, `deactivated` and `pending`, and
/// the test asserts the mechanism rather than only the picture: each badge is
/// allowed two lines and neither paragraph exceeds them. The picture is what
/// shows the row grew instead of clipping.
///
/// Not carried here: the online chip. `normalizeMemberOpsProfile` derives
/// `is_online` from `last_seen`, and the header renders `last_seen` as a
/// relative time, so a frame with the online chip in it would change every time
/// the clock moved. `متصل` measures 56.0 of 125 and never truncated.
void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  const profile = <String, dynamic>{
    'member': <String, dynamic>{
      'role': 'governorate_admin',
      'user_type': 'admin',
      'account_status': 'deactivated',
      'verification_status': 'pending',
      'email': 'gov.admin@example.com',
      'full_name': 'Test Governorate Admin',
    },
    'region': <String, dynamic>{'label': 'Cairo - Nasr City'},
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
              'status': 'pending',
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
    expect(tester.takeException(), isNull);
  }

  final variants = <String, ({Locale locale, bool dark})>{
    'en_light': (locale: const Locale('en'), dark: false),
    'en_dark': (locale: const Locale('en'), dark: true),
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };

  for (final entry in variants.entries) {
    testWidgets('longest registered labels ${entry.key}', (tester) async {
      await pumpDrawer(
        tester,
        locale: entry.value.locale,
        dark: entry.value.dark,
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(MemberDrawer)),
      );

      // The three longest labels in the three slots, present and painted.
      for (final label in [
        l10n.governorateAdmin,
        l10n.accountDeactivated,
        l10n.pending,
      ]) {
        expect(find.text(label), findsWidgets, reason: 'missing $label');
      }

      const regionName = 'Cairo - Nasr City';
      final regionButtonLabel = find.descendant(
        of: find.byType(OutlinedButton),
        matching: find.text(regionName),
      );
      expect(regionButtonLabel, findsOneWidget);
      final regionButtonText = tester.widget<Text>(regionButtonLabel);
      expect(regionButtonText.maxLines, 1);
      expect(regionButtonText.overflow, TextOverflow.ellipsis);
      final regionButtonParagraph = tester.renderObject<RenderParagraph>(
        regionButtonLabel,
      );
      expect(
        regionButtonParagraph.didExceedMaxLines,
        isTrue,
        reason: 'the 320dp/2x region label should ellipsize on one line',
      );

      // The defect this frame exists for: a badge that ellipsizes. Assert the
      // outcome on the paragraph, not the picture alone - two lines allowed,
      // and the label fits inside them.
      for (final label in [l10n.governorateAdmin, l10n.accountDeactivated]) {
        final badge = find.descendant(
          of: find.byKey(const ValueKey('member-drawer-badge-block')),
          matching: find.text(label),
        );
        expect(badge, findsOneWidget, reason: '$label is not in a badge slot');
        final text = tester.widget<Text>(badge);
        expect(text.maxLines, 2, reason: '$label must be allowed two lines');
        final paragraph = tester.renderObject<RenderParagraph>(badge);
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: '$label is still ellipsized at 320dp, scale 2',
        );
      }

      // A frame full of Ahem boxes is a picture of a broken screen, and a
      // golden comparison cannot tell it from a correct one. The role pills in
      // this frame were boxes the first time it was cut, because their label
      // style carried no family; this assertion is what fails for that, and it
      // is why the frame is evidence rather than decoration.
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'MaterialIcons'},
      );

      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile(
          'goldens/member_drawer_longest_labels_${entry.key}.png',
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
