import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_work_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/providers/id_verification_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Regression for the shared-status bug: the tab chip used to keep _status
/// across tabs, so picking 'approved' under Applications and switching to
/// ID verification queried list_id_verifications('approved') - a status
/// that vocabulary does not have - and the owner saw an empty list with no
/// chip selected (and the reverse with 'verified'). The tab switch must
/// reset the status to 'pending', and each RPC is watched only on its own
/// tab.
void main() {
  testWidgets('tab switch resets a foreign status to pending', (tester) async {
    final idStatuses = <String>[];
    final workStatuses = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminIsOwnerProvider.overrideWith((ref) async => true),
          workRequestsProvider.overrideWith((ref, status) async {
            workStatuses.add(status);
            return const [];
          }),
          idVerificationsProvider.overrideWith((ref, status) async {
            idStatuses.add(status);
            return const [];
          }),
          pendingWorkRequestCountsProvider.overrideWith(
            (ref) =>
                Stream.value(const {'merchant': 0, 'provider': 0, 'driver': 0}),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const AdminWorkRequestsPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // On the applications tab the id-verifications RPC never fires.
    expect(workStatuses, ['pending']);
    expect(idStatuses, isEmpty);

    // Pick a status that only exists in the applications vocabulary.
    await tester.tap(find.text('Approved'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(workStatuses, ['pending', 'approved']);

    // Switch tab: the status resets to pending BEFORE the watch fires.
    await tester.tap(find.text('ID verification'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(idStatuses, ['pending']);
    expect(find.text('Under review'), findsOneWidget);

    // Reverse direction: 'verified' must not leak into applications.
    await tester.tap(find.text('Verified'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(idStatuses, ['pending', 'verified']);
    expect(workStatuses, ['pending', 'approved']);

    // 'Applications' is also the AppBar title: tap the chip specifically.
    await tester.tap(
      find.descendant(
        of: find.byType(ChoiceChip),
        matching: find.text('Applications'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(workStatuses, ['pending', 'approved', 'pending']);
  });

  testWidgets('refused list reads show an error instead of empty states', (
    tester,
  ) async {
    final workRequestRefusal = Completer<List<Map<String, dynamic>>>();
    final idVerificationRefusal = Completer<List<Map<String, dynamic>>>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminIsOwnerProvider.overrideWith((ref) async => true),
          workRequestsProvider.overrideWith(
            (ref, status) => workRequestRefusal.future,
          ),
          idVerificationsProvider.overrideWith(
            (ref, status) => idVerificationRefusal.future,
          ),
          pendingWorkRequestCountsProvider.overrideWith(
            (ref) => Stream.value(const <String, int>{}),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const AdminWorkRequestsPage(),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AdminWorkRequestsPage)),
      listen: false,
    );
    workRequestRefusal.completeError(const FormatException('refused'));
    await tester.pump();
    final workRequestState = container.read(workRequestsProvider('pending'));
    expect(workRequestState.hasError, isTrue);
    expect(workRequestState.isLoading, isFalse);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminWorkRequestsPage)),
    );
    expect(find.text(l10n.retry), findsOneWidget);
    expect(find.text(l10n.workRequestsEmpty), findsNothing);

    await tester.tap(find.text(l10n.workRequestsTabIdVerifications));
    await tester.pump();
    idVerificationRefusal.completeError(const FormatException('refused'));
    await tester.pump();
    final idVerificationState = container.read(
      idVerificationsProvider('pending'),
    );
    expect(idVerificationState.hasError, isTrue);
    expect(idVerificationState.isLoading, isFalse);
    expect(find.text(l10n.retry), findsOneWidget);
    expect(find.text(l10n.idVerificationsEmpty), findsNothing);
  });
}
