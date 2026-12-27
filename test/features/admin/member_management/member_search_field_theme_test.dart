import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

InputDecoration _resolvedDecoration(WidgetTester tester) {
  final field = find.byType(TextField);
  expect(field, findsOneWidget, reason: 'the list search field');
  final decorator = find.descendant(
    of: field,
    matching: find.byType(InputDecorator),
  );
  return tester.widget<InputDecorator>(decorator).decoration;
}

/// The colour one logical pixel of the painted frame, at [at].
Future<Color> _paintedPixel(
  WidgetTester tester,
  ui.Image image,
  Offset at,
) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  const ratio = 2;
  final x = (at.dx * ratio).round().clamp(0, image.width - 1);
  final y = (at.dy * ratio).round().clamp(0, image.height - 1);
  final i = (y * image.width + x) * 4;
  return Color.fromARGB(
    data!.getUint8(i + 3),
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
  );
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
      final theme = Theme.of(
        tester.element(find.byType(MemberOperationsCenter)),
      );
      final token = theme.inputDecorationTheme.fillColor;
      expect(token, isNotNull, reason: 'the theme must say what a field is');
      expect(token, isNot(Colors.white));

      final decoration = _resolvedDecoration(tester);
      expect(
        decoration.fillColor,
        token,
        reason:
            'the field must paint the theme token, not a colour of its own - '
            'a local fill is how the white pill got in',
      );
      expect(decoration.filled, isTrue);
      // The border comes from the theme too: borderless until focused.
      expect(decoration.border, theme.inputDecorationTheme.border);
      expect(
        decoration.enabledBorder,
        theme.inputDecorationTheme.enabledBorder,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('search field paints the token over the surface, dark=$dark', (
      tester,
    ) async {
      await _pumpPage(tester, dark: dark);
      final theme = Theme.of(
        tester.element(find.byType(MemberOperationsCenter)),
      );
      final token = theme.inputDecorationTheme.fillColor!;
      final rect = tester.getRect(find.byType(TextField));

      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')),
      );
      ui.Image image = await tester.runAsync(
        () => boundary.toImage(pixelRatio: 2),
      ) as ui.Image;
      // Inside the field, past the text and clear of the prefix icon.
      final inside = await tester.runAsync(
        () => _paintedPixel(
          tester,
          image,
          Offset(rect.right - 28, rect.center.dy),
        ),
      );
      // The same row, just outside the field's edge: what the field sits on.
      final beside = await tester.runAsync(
        () => _paintedPixel(
          tester,
          image,
          Offset(rect.right + 5, rect.center.dy),
        ),
      );
      image.dispose();

      final expected = Color.alphaBlend(token, beside!);
      for (final (name, got, want) in [
        ('red', inside!.r, expected.r),
        ('green', inside.g, expected.g),
        ('blue', inside.b, expected.b),
      ]) {
        expect(
          (got - want).abs(),
          lessThan(0.04),
          reason:
              'the painted field is not the theme token over its own surface '
              '($name: got $got, want $want); beside=$beside inside=$inside',
        );
      }
      // And the thing that was wrong: in dark mode the field must not be a
      // white pill. Beside it the page is dark, so a near-white field is the
      // defect regardless of which constant produced it.
      if (dark) {
        expect(
          inside.computeLuminance(),
          lessThan(0.5),
          reason: 'a white search field on a dark member list',
        );
      }
    });
  }
}
