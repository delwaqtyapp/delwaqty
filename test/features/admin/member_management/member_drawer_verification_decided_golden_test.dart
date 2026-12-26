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
      final earningsTitle = find.text(l10n.earningsCommissionsSection);
      expect(earningsTitle, findsOneWidget);
      final heading = tester.widget<Text>(earningsTitle).data!;
      final paragraph = tester.renderObject<RenderParagraph>(earningsTitle);
      final titleBoxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: heading.length),
      );
      expect(titleBoxes, isNotEmpty);
      final titleLines = titleBoxes.map((box) => box.top.round()).toSet();
      expect(
        titleLines,
        hasLength(2),
        reason: 'At 320dp/2x, the earnings title wraps at word boundaries with the full type size',
      );
      for (final match in RegExp(r'\S+').allMatches(heading)) {
        final word = heading.substring(match.start, match.end);
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: match.start, extentOffset: match.end),
        );
        expect(boxes, isNotEmpty);
        expect(
          boxes.map((box) => box.top.round()).toSet(),
          hasLength(1),
          reason: 'Each word in the earnings heading stays on one line: $word',
        );
        for (final box in boxes) {
          expect(box.left, greaterThanOrEqualTo(0));
          expect(box.right, lessThanOrEqualTo(paragraph.size.width));
        }
      }
      final earningsSection = find.ancestor(
        of: earningsTitle,
        matching: find.byType(ExpansionTile),
      );
      expect(earningsSection, findsOneWidget);
      final paymentIconRect = tester.getRect(
        find.descendant(
          of: earningsSection,
          matching: find.byIcon(Icons.payments_outlined),
        ),
      );
      final expandIconRect = tester.getRect(
        find.descendant(
          of: earningsSection,
          matching: find.byIcon(Icons.expand_more),
        ),
      );
      final titleRect = tester.getRect(earningsTitle);
      if (entry.key.startsWith('ar_')) {
        expect(titleRect.right, lessThanOrEqualTo(paymentIconRect.left - 8));
        expect(titleRect.left, greaterThanOrEqualTo(expandIconRect.right + 8));
      } else {
        expect(titleRect.left, greaterThanOrEqualTo(paymentIconRect.right + 8));
        expect(titleRect.right, lessThanOrEqualTo(expandIconRect.left - 8));
      }
      final sectionRect = tester.getRect(earningsSection);
      expect(sectionRect.left, greaterThanOrEqualTo(0));
      expect(sectionRect.right, lessThanOrEqualTo(320));
      final complaintsTitle = find.text(l10n.complaintsSection);
      expect(complaintsTitle, findsOneWidget);
      expect(
        tester.getRect(complaintsTitle).top,
        greaterThanOrEqualTo(sectionRect.bottom),
      );
      final trailingX = entry.key.startsWith('ar_')
          ? sectionRect.left + 8
          : sectionRect.right - 8;
      await tester.tapAt(
        Offset(trailingX, tester.getRect(earningsTitle).center.dy),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.noEarningsData), findsOneWidget);
      final expandedRect = tester.getRect(earningsSection);
      expect(
        tester.getRect(complaintsTitle).top,
        greaterThanOrEqualTo(expandedRect.bottom),
      );
      final expandedTrailingX = entry.key.startsWith('ar_')
          ? expandedRect.left + 8
          : expandedRect.right - 8;
      await tester.tapAt(
        Offset(expandedTrailingX, tester.getRect(earningsTitle).center.dy),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.noEarningsData), findsNothing);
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
