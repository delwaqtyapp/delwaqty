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

BoxDecoration _memberTileDecoration(WidgetTester tester, String name) {
  final text = find.text(name).first;
  final ancestors = find.ancestor(of: text, matching: find.byType(Container));
  for (final element in ancestors.evaluate()) {
    final container = element.widget as Container;
    if (container.decoration case final BoxDecoration decoration
        when decoration.border is Border) {
      return decoration;
    }
  }
  throw StateError('No bordered member tile contains $name');
}

Color _memberEmailTextColor(WidgetTester tester, String email) =>
    tester.widget<Text>(find.text(email).first).style!.color!;

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  for (final dark in [false, true]) {
    testWidgets('selection notifier updates desktop tile, dark=$dark', (
      tester,
    ) async {
      setGoldenViewport(tester, size: const Size(1400, 900));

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
        Member(
          id: 'member-b',
          fullName: 'Ben Member',
          email: 'ben@example.test',
          role: 'customer',
          accountStatus: 'active',
          verificationStatus: 'unverified',
          createdAt: DateTime(2026, 12, 2),
        ),
      ];
      final overrides = <Override>[
        adminIsOwnerProvider.overrideWith((ref) async => false),
        memberOpsCountProvider.overrideWith((ref) async => members.length),
        pendingWorkRequestTotalProvider.overrideWith((ref) => 0),
        memberRepositoryProvider.overrideWithValue(_FakeRepository(members)),
      ];
      for (final id in ['member-a', 'member-b']) {
        overrides.addAll([
          memberOpsProfileProvider(id).overrideWith((ref) async {
            final member = members.firstWhere((m) => m.id == id);
            return {
              'member': member.toJson(),
              'permissions': <String, dynamic>{},
              'region': <String, dynamic>{},
              'last_seen': null,
            };
          }),
          memberVerificationProvider(id).overrideWith((ref) async => null),
          memberTimelineProvider(id).overrideWith((ref) async => []),
          memberFinancialSummaryProvider(id).overrideWith((ref) async => null),
          memberComplaintsProvider(id).overrideWith((ref) async => []),
          memberSupportRoomsProvider(id).overrideWith((ref) async => []),
          memberSanctionsProvider(id).overrideWith((ref) async => []),
        ]);
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: dark
                ? AppTheme.darkTheme(fontFamily: 'Cairo')
                : AppTheme.lightTheme(fontFamily: 'Cairo'),
            home: const MemberOperationsCenter(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Ava Member'), findsOneWidget);
      expect(find.text('Ben Member'), findsOneWidget);
      final theme = Theme.of(
        tester.element(find.byType(MemberOperationsCenter)),
      );
      final selectedColor = theme.listTileTheme.selectedTileColor!;
      final cardColor = theme.cardTheme.color!;
      final emailColor = theme.colorScheme.onSurfaceVariant;
      expect(_memberTileDecoration(tester, 'Ava Member').color, cardColor);
      expect(_memberTileDecoration(tester, 'Ben Member').color, cardColor);
      expect(_memberEmailTextColor(tester, 'ava@example.test'), emailColor);
      expect(_memberEmailTextColor(tester, 'ben@example.test'), emailColor);

      // The initial mount is the only parent build in this test. Taps exercise
      // the selection notifier while the desktop list remains on screen.
      await tester.tap(find.text('Ava Member'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_memberTileDecoration(tester, 'Ava Member').color, selectedColor);
      expect(
        _memberTileDecoration(tester, 'Ava Member').border!.top.width,
        1.6,
      );
      expect(_memberTileDecoration(tester, 'Ben Member').color, cardColor);
      expect(_memberEmailTextColor(tester, 'ava@example.test'), emailColor);
      expect(_memberEmailTextColor(tester, 'ben@example.test'), emailColor);

      await tester.tap(find.text('Ben Member').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_memberTileDecoration(tester, 'Ava Member').color, cardColor);
      expect(_memberEmailTextColor(tester, 'ava@example.test'), emailColor);
      expect(_memberEmailTextColor(tester, 'ben@example.test'), emailColor);
      expect(_memberTileDecoration(tester, 'Ben Member').color, selectedColor);
      expect(
        _memberTileDecoration(tester, 'Ben Member').border!.top.width,
        1.6,
      );

      expect(tester.takeException(), isNull);
    });
  }
}
