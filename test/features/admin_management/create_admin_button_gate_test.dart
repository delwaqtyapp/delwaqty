import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin_management/domain/entities/admin_account.dart';
import 'package:delwaqty/features/admin_management/presentation/pages/admin_management_list_page.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// 649 refuses a create without ADMIN_CREATE on the server. The list page's
/// create action follows the same rule, so a delegate is never offered a
/// button the RPC will reject; the owner always gets it.
Widget _app({required bool owner, required Set<String> permissions}) =>
    ProviderScope(
      overrides: [
        adminIsOwnerProvider.overrideWith((ref) async => owner),
        myAdminPermissionsProvider.overrideWith((ref) async => permissions),
        adminsSearchProvider.overrideWith(
          (ref, query) async => <AdminAccount>[],
        ),
        adminsListProvider.overrideWith((ref) async => <AdminAccount>[]),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const AdminManagementListPage(),
      ),
    );

void main() {
  final cases = <String, ({bool owner, Set<String> permissions, bool shown})>{
    'owner': (owner: true, permissions: <String>{}, shown: true),
    'admin with ADMIN_CREATE': (
      owner: false,
      permissions: <String>{'ADMIN_CREATE', 'MEMBER_VIEW'},
      shown: true,
    ),
    'admin without ADMIN_CREATE': (
      owner: false,
      permissions: <String>{'MEMBER_VIEW', 'ORDER_VIEW'},
      shown: false,
    ),
    'delegate with no permissions': (
      owner: false,
      permissions: <String>{},
      shown: false,
    ),
  };

  for (final entry in cases.entries) {
    final c = entry.value;
    testWidgets('create admin button: ${entry.key}', (tester) async {
      tester.view.physicalSize = const Size(1400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _app(owner: c.owner, permissions: c.permissions),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.byTooltip('Create Admin'),
        c.shown ? findsOneWidget : findsNothing,
      );
      // The refresh action is never gated.
      expect(find.byTooltip('Refresh'), findsOneWidget);

      // Let the page's debounce timer finish before teardown.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
