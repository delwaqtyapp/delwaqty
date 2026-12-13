import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_work_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The reviewer screen owes a row for the applicant's own words on the
/// fourth door only, and only when they wrote something: an empty box
/// reads to a human as a missing requirement, which is worse than no
/// field. Adapted from PR #1790 to this PR's label and non-blank rule.
Map<String, dynamic> _row({
  required String accountType,
  String? service,
  String? why,
}) => <String, dynamic>{
  'id': '11111111-1111-1111-1111-111111111111',
  'user_id': '22222222-2222-2222-2222-222222222222',
  'display_name': 'Ahmed Ali',
  'account_type': accountType,
  'service': service,
  'full_name': 'Ahmed Ali',
  'email': 'ahmed@example.com',
  'contact_phone': null,
  'phone': '+201000000000',
  'status': 'pending',
  'created_at': '2026-12-01T05:13:00Z',
  'id_card_path': 'work/111/id_card.jpg',
  'driving_license_path': null,
  'trade_license_path': null,
  'commercial_register_path': null,
  'region_id': null,
  'why_text': why,
};

Widget _sheetFor(
  Map<String, dynamic> row, {
  Locale locale = const Locale('ar'),
}) => ProviderScope(
  overrides: [
    adminIsOwnerProvider.overrideWith((ref) async => true),
    workRequestsProvider.overrideWith((ref, status) async => [row]),
    workRequestDetailProvider.overrideWith((ref, id) async => row),
    pendingWorkRequestCountsProvider.overrideWith(
      (ref) => Stream.value(const {'area_admin': 1}),
    ),
  ],
  child: MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: WorkRequestDetailSheet(
        requestId: '11111111-1111-1111-1111-111111111111',
        scrollController: ScrollController(),
      ),
    ),
  ),
);

void _tall(WidgetTester t) {
  t.view.physicalSize = const Size(1100, 3200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('an area-admin request shows the applicant\'s why', (t) async {
    _tall(t);
    await t.pumpWidget(
      _sheetFor(
        _row(
          accountType: 'area_admin',
          service: 'area_admin',
          why: 'عايز أطور منطقتي وأتابع الجودة',
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('ليه عايز يشتغل معانا؟'), findsOneWidget);
    expect(find.text('عايز أطور منطقتي وأتابع الجودة'), findsOneWidget);
    // 'area_admin' is pinned server-side, not a service the applicant
    // picked, so the service row is not rendered at all.
    expect(find.text('الخدمة'), findsNothing);
  });

  testWidgets('a blank why renders no row at all', (t) async {
    _tall(t);
    await t.pumpWidget(
      _sheetFor(
        _row(accountType: 'area_admin', service: 'area_admin', why: '   '),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('ليه عايز يشتغل معانا؟'), findsNothing);
    expect(find.text('الخدمة'), findsNothing);
  });

  testWidgets('the other three doors show no why row, even when one is set', (
    t,
  ) async {
    _tall(t);
    await t.pumpWidget(
      _sheetFor(
        _row(
          accountType: 'merchant',
          service: 'general',
          why: 'this text must never render for a merchant request',
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('ليه عايز يشتغل معانا؟'), findsNothing);
    expect(
      find.text('this text must never render for a merchant request'),
      findsNothing,
    );
    expect(find.text('الخدمة'), findsOneWidget);
  });
}
