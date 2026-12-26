import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/member_management/data/repositories/supabase_member_repository_impl.dart';
import 'package:delwaqty/features/admin/member_management/domain/entities/member.dart';
import 'package:delwaqty/features/admin/member_management/domain/repositories/member_repository.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_operations_center.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// #2169: at 360dp wide, 3x text scale, Arabic, the member operations
/// center overflowed its sort dropdown by 56px, and member tile rows
/// overflowed on their role/status badges. The screen must lay out
/// without a RenderFlex overflow at narrow widths and large scales.
Member _member(String id, String role, String status) => Member(
  id: id,
  fullName: 'عضو تجريبي طويل الاسم',
  email: 'member@example.com',
  role: role,
  accountStatus: status,
  createdAt: DateTime(2026),
);

class _FakeMemberRepository implements MemberRepository {
  final List<Member> members = [
    _member('1', 'customer', 'active'),
    _member('2', 'owner', 'active'),
    _member('3', 'merchant', 'restricted'),
    _member('4', 'driver', 'banned'),
  ];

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
  }) async => members;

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(double scale) => ProviderScope(
  overrides: [
    adminIsOwnerProvider.overrideWith((ref) async => true),
    memberRepositoryProvider.overrideWithValue(_FakeMemberRepository()),
    pendingWorkRequestTotalProvider.overrideWith((ref) => 0),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ar'),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: const MemberOperationsCenter(),
  ),
);

void main() {
  for (final (width, scale) in [(320.0, 1.0), (320.0, 2.0), (360.0, 3.0)]) {
    testWidgets('no overflow at ${width}dp, ${scale}x Arabic', (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_app(scale));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
      expect(find.byType(MemberOperationsCenter), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
