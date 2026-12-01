import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/member_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_operations_center.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The promote sheet calls an owner-only server function that also replaces
/// the member's whole permission set. A delegate must reach it from neither
/// entry point: the AppBar action and the quick-action tile.
Widget _app({required bool owner}) => ProviderScope(
  overrides: [
    adminIsOwnerProvider.overrideWith((ref) async => owner),
    memberOpsCountProvider.overrideWith((ref) async => 0),
    pendingWorkRequestTotalProvider.overrideWith((ref) => 0),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: const MemberOperationsCenter(),
  ),
);

void main() {
  for (final owner in [false, true]) {
    testWidgets('owner=$owner: both promote entry points', (tester) async {
      tester.view.physicalSize = const Size(1400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(owner: owner));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // AppBar action: found by tooltip.
      final appBarAction = find.byTooltip('Assign Sub-Admin');
      // Quick-action tile: found by its label text.
      final tile = find.text('Assign Sub-Admin');
      if (owner) {
        expect(appBarAction, findsOneWidget);
        expect(tile, findsWidgets);
      } else {
        expect(appBarAction, findsNothing);
        expect(tile, findsNothing);
      }
      // Let the page's own timers finish before teardown.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
