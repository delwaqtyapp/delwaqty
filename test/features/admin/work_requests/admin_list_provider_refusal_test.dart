import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart'
    show adminIsOwnerProvider;
import 'package:delwaqty/features/admin/presentation/pages/admin_verifications_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_work_requests_page.dart';
import 'package:delwaqty/features/admin/domain/admin_rpc_rows.dart';
import 'package:delwaqty/features/admin/presentation/providers/id_verification_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart'
    show pendingWorkRequestCountsProvider, workRequestsProvider;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart'
    show verificationRequestsProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

Widget _app(Widget child, List<Override> overrides) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: AppTheme.lightTheme(),
    home: child,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'shared RPC row parser distinguishes empty data from refusal shapes',
    () {
      expect(
        parseAdminRpcRows(const [], operation: 'list_work_requests'),
        isEmpty,
      );
      expect(
        parseAdminRpcRows([
          <String, dynamic>{'id': 'row-1'},
        ], operation: 'list_work_requests'),
        [
          <String, dynamic>{'id': 'row-1'},
        ],
      );
      expect(
        () => parseAdminRpcRows({
          'code': '42501',
          'message': 'Not authorized',
        }, operation: 'list_work_requests'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => parseAdminRpcRows([42], operation: 'list_work_requests'),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('work-request provider override becomes AsyncError', () async {
    final container = ProviderContainer(
      overrides: [
        workRequestsProvider.overrideWith((ref, status) async {
          throw const FormatException('RPC response was not a row list.');
        }),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(workRequestsProvider('pending'), (_, _) {});
    addTearDown(sub.close);
    await container.pump();
    expect(sub.read().hasError, isTrue);
  });

  testWidgets('work-request and ID inbox errors retain retry states', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var workProviderCalls = 0;
    await tester.pumpWidget(
      _app(const AdminWorkRequestsPage(), [
        adminIsOwnerProvider.overrideWith((ref) async => true),
        workRequestsProvider.overrideWith((ref, status) async {
          workProviderCalls++;
          throw const FormatException('RPC response was not a row list.');
        }),
        idVerificationsProvider.overrideWith((ref, status) async {
          throw const FormatException('RPC response was not a row list.');
        }),
        pendingWorkRequestCountsProvider.overrideWith(
          (ref) => Stream.value(const <String, int>{}),
        ),
      ]),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminWorkRequestsPage)),
    );
    expect(workProviderCalls, 1);
    expect(find.text(l10n.error), findsOneWidget);
    expect(find.text(l10n.workRequestsEmpty), findsNothing);
    expect(find.text(l10n.retry), findsOneWidget);

    await tester.tap(find.text(l10n.workRequestsTabIdVerifications));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l10n.error), findsOneWidget);
    expect(find.text(l10n.idVerificationsEmpty), findsNothing);
    expect(find.text(l10n.retry), findsOneWidget);
  });

  testWidgets('page-local multi-service request error retains retry state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(const AdminVerificationsPage(), [
        verificationRequestsProvider.overrideWith((ref) async => const []),
        multiServiceRequestsProvider.overrideWith((ref) async {
          throw const FormatException('RPC response was not a row list.');
        }),
      ]),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminVerificationsPage)),
    );
    await tester.tap(find.text(l10n.multiServiceRequestsTitle));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l10n.error), findsOneWidget);
    expect(find.text(l10n.noMultiServiceRequests), findsNothing);
    expect(find.text(l10n.retry), findsOneWidget);
  });
}
