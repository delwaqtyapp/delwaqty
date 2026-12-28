import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/member_management/data/repositories/supabase_member_repository_impl.dart';
import 'package:delwaqty/features/admin/member_management/domain/entities/member.dart';
import 'package:delwaqty/features/admin/member_management/domain/repositories/member_repository.dart';
import 'package:delwaqty/features/admin/member_management/presentation/member_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_operations_center.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';
import '../../../helpers/input_field_fill.dart';

/// The member list's search field painted a white pill in dark mode.
///
/// The page set `fillColor: Colors.white` and lavender borders on the field's
/// InputDecoration, which overrode the theme in both modes. The theme already
/// carries the right answer for both: `InputDecorationTheme.fillColor` is
/// `colorScheme.surfaceContainerHighest` at 0.35, borderless, with a primary
/// focus ring. It went unnoticed until the member rows became dark cards,
/// because a white field on a white page looks like a design and on a dark card
/// looks like a hole.
///
/// This pins the mechanism and the outcome, in both modes. The mechanism is the
/// resolved decoration the field actually paints with - not the widget's own
/// arguments, which is what let the override through: a local fill is legal
/// Dart, it is just wrong here. The outcome is a pixel of the painted field
/// against a pixel of the surface beside it, so a future override that comes
/// back as `Colors.white.withValues(alpha: 0.9)` or a hardcoded hex is caught
/// the same way the original was found.
///
/// The light painted case is NOT evidence on its own, and the numbers say why:
/// in light the theme fills with #f9f9fb over white, and pure white differs from
/// that by 0.024, 0.024 and 0.016 against the 0.04 tolerance. So that probe
/// passes with the defect present. The mechanism probe is what catches it in
/// light; the dark painted case is the one that shows the outcome. That is why
/// both probes exist, and a reader who keeps only the painted one has kept the
/// half that cannot see this defect in the mode it was reported in.
class _FakeRepository implements MemberRepository {
  _FakeRepository(this.members);
  final List<Member> members;

  @override
  Future<List<Member>> memberOpsList({
    String? search,
    String? role,
    String? userType,
    String? accountStatus,
    String? verificationStatus,
    String? serviceType,
    String? serviceCategory,
    String? regionId,
    String? sanctionStatus,
    String? sort,
    DateTime? cursorCreatedAt,
    DateTime? cursorId,
    int limit = 25,
    int offset = 0,
  }) async => members.skip(offset).take(limit).toList();

  @override
  Future<int> memberOpsCount({
    String? search,
    String? role,
    String? userType,
    String? accountStatus,
    String? verificationStatus,
    String? serviceCategory,
    String? regionId,
    String? sanctionStatus,
  }) async => members.length;

  @override
  Future<Map<String, dynamic>?> getMemberOpsProfile(String id) async {
    final member = members.firstWhere((m) => m.id == id);
    return {
      'member': member.toJson(),
      'permissions': <String, dynamic>{},
      'region': <String, dynamic>{},
      'last_seen': null,
    };
  }

  @override
  Future<List<Member>> listMembers({
    String? search,
    String? role,
    String? accountStatus,
    String? regionId,
    String? cursor,
    int limit = 20,
  }) async => members;

  @override
  Future<Map<String, dynamic>?> getMemberProfile(String memberId) async => null;

  @override
  Future<Map<String, dynamic>> getMemberStatus(String memberId) async => {};

  @override
  Future<List<Map<String, dynamic>>> getMemberTimeline(
    String memberId, {
    String? cursor,
    int limit = 20,
  }) async => [];

  @override
  Future<Map<String, dynamic>?> memberFinancialSummary(String memberId) async =>
      null;
}

Future<void> _pumpPage(WidgetTester tester, {required bool dark}) async {
  final members = [
    Member(
      id: 'member-a',
      fullName: 'Ava Member',
      email: 'ava@example.test',
      role: 'customer',
      accountStatus: 'active',
      verificationStatus: 'unverified',
      createdAt: DateTime(2026, 12, 1),
    ),
  ];
  final overrides = <Override>[
    adminIsOwnerProvider.overrideWith((ref) async => false),
    memberOpsCountProvider.overrideWith((ref) async => members.length),
    pendingWorkRequestTotalProvider.overrideWith((ref) => 0),
    memberRepositoryProvider.overrideWithValue(_FakeRepository(members)),
    memberOpsProfileProvider('member-a').overrideWith(
      (ref) async => {
        'member': members.first.toJson(),
        'permissions': <String, dynamic>{},
        'region': <String, dynamic>{},
        'last_seen': null,
      },
    ),
    memberVerificationProvider('member-a').overrideWith((ref) async => null),
    memberTimelineProvider('member-a').overrideWith((ref) async => []),
    memberFinancialSummaryProvider('member-a')
        .overrideWith((ref) async => null),
    memberComplaintsProvider('member-a').overrideWith((ref) async => []),
    memberSupportRoomsProvider('member-a').overrideWith((ref) async => []),
    memberSanctionsProvider('member-a').overrideWith((ref) async => []),
  ];

  setGoldenViewport(tester, size: const Size(1000, 720));
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: dark
            ? AppTheme.darkTheme(fontFamily: 'Cairo')
            : AppTheme.lightTheme(fontFamily: 'Cairo'),
        home: const RepaintBoundary(
          key: ValueKey('capture'),
          child: MemberOperationsCenter(),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  for (final dark in [false, true]) {
    testWidgets('search field fill is the theme token, dark=$dark', (
      tester,
    ) async {
      await _pumpPage(tester, dark: dark);
      expectResolvedFillIsThemeToken(tester, dark: dark);
      expect(tester.takeException(), isNull);
    });

    testWidgets('search field paints the token over the surface, dark=$dark', (
      tester,
    ) async {
      await _pumpPage(tester, dark: dark);
      await expectPaintedFillIsTokenOverSurface(
        tester,
        dark: dark,
        captureKey: const ValueKey('capture'),
      );
    });
  }
}
