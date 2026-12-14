import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_shop_type_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/providers/shop_type_requests_providers.dart';
import 'package:delwaqty/features/admin/shop_type_requests/domain/shop_type_request.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import 'shop_type_requests_fakes.dart';

/// Behaviour tests for the queue page. The repository is faked at
/// the provider seam, so every server answer (rows, PGRST202, each
/// refusal) is driven deterministically. If the page stopped
/// distinguishing "not available yet" from a generic failure, or
/// the approve dialog sent a decision without a type, these fail.
void main() {
  Widget wrap(
    FakeShopTypeRequestsRepository fake, {
    Locale locale = const Locale('ar'),
  }) {
    return ProviderScope(
      overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
        home: const AdminShopTypeRequestsPage(),
      ),
    );
  }

  /// pumpAndSettle can hang on perpetual animations (loaders, art);
  /// two timed pumps cover dialog/snackbar transitions and flush
  /// the faked futures.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));
  }

  /// Lets a shown snackbar dismiss so no timer outlives the test.
  Future<void> drainSnackBar(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
  }

  Future<AppLocalizations> pumpPage(
    WidgetTester tester,
    FakeShopTypeRequestsRepository fake, {
    Locale locale = const Locale('ar'),
  }) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(fake, locale: locale));
    await settle(tester);
    return AppLocalizations.of(
      tester.element(find.byType(AdminShopTypeRequestsPage)),
    );
  }

  testWidgets('pending queue shows merchant, activity and actions', (
    tester,
  ) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [
          pendingRequest(),
          pendingRequest(
            id: 'req-2',
            merchantName: 'ShowMasr Store',
            requestedName: 'عطور',
          ),
        ],
      },
    );
    final l10n = await pumpPage(tester, fake);

    expect(find.text('محل النور'), findsOneWidget);
    expect(find.text('مستلزمات طبية وصحية'), findsOneWidget);
    expect(find.text('ShowMasr Store'), findsOneWidget);
    // Current type chip: 'other' renders its localized label.
    expect(find.text(l10n.typeOther), findsNWidgets(2));
    expect(find.byKey(const Key('shopTypeApprove-req-1')), findsOneWidget);
    expect(find.byKey(const Key('shopTypeReject-req-1')), findsOneWidget);
  });

  testWidgets('an empty pending queue shows the empty state', (tester) async {
    final fake = FakeShopTypeRequestsRepository();
    final l10n = await pumpPage(tester, fake);

    expect(find.text(l10n.shopTypeEmptyPending), findsOneWidget);
  });

  testWidgets('a missing RPC shows not-available with retry, then recovers', (
    tester,
  ) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [pendingRequest()],
      },
      listError: PostgrestException(
        message:
            'Could not find the function '
            'public.admin_list_shop_type_requests in the schema cache',
        code: 'PGRST202',
      ),
    );
    final l10n = await pumpPage(tester, fake);

    expect(find.text(l10n.shopTypeUnavailableTitle), findsOneWidget);
    expect(find.text(l10n.shopTypeUnavailableBody), findsOneWidget);
    expect(find.text(l10n.shopTypeLoadFailed), findsNothing);

    fake.listError = null;
    await tester.tap(find.widgetWithText(OutlinedButton, l10n.retry));
    await settle(tester);

    expect(find.text('محل النور'), findsOneWidget);
  });

  testWidgets('a generic failure shows error with retry, then recovers', (
    tester,
  ) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [pendingRequest()],
      },
      listError: Exception('socket closed'),
    );
    final l10n = await pumpPage(tester, fake);

    expect(find.text(l10n.shopTypeLoadFailed), findsOneWidget);

    fake.listError = null;
    await tester.tap(find.widgetWithText(OutlinedButton, l10n.retry));
    await settle(tester);

    expect(find.text('محل النور'), findsOneWidget);
  });

  testWidgets('an unauthorized caller sees the forbidden state', (
    tester,
  ) async {
    final fake = FakeShopTypeRequestsRepository(
      listError: PostgrestException(message: 'Not authorized'),
    );
    final l10n = await pumpPage(tester, fake);

    expect(find.text(l10n.adminForbiddenTitle), findsOneWidget);
    expect(find.text(l10n.adminForbiddenBody), findsOneWidget);
  });

  testWidgets('approve dialog refuses to confirm before a type is chosen', (
    tester,
  ) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [pendingRequest()],
      },
    );
    final l10n = await pumpPage(tester, fake);

    await tester.tap(find.byKey(const Key('shopTypeApprove-req-1')));
    await settle(tester);

    final confirm = tester.widget<FilledButton>(
      find.byKey(const Key('shopTypeApproveConfirm')),
    );
    expect(confirm.onPressed, isNull);
    expect(find.text(l10n.shopTypePickTypeRequired), findsOneWidget);

    await tester.tap(find.byKey(const Key('shopTypeOption-grocery')));
    await settle(tester);

    final confirmAfter = tester.widget<FilledButton>(
      find.byKey(const Key('shopTypeApproveConfirm')),
    );
    expect(confirmAfter.onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('shopTypeApproveConfirm')));
    await settle(tester);

    expect(fake.decisions, hasLength(1));
    expect(fake.decisions.single.approve, isTrue);
    expect(fake.decisions.single.type, 'grocery');
    expect(find.text(l10n.shopTypeApprovedDone), findsOneWidget);
    await drainSnackBar(tester);
  });

  testWidgets('approve dialog search filters the type list', (tester) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [pendingRequest()],
      },
    );
    await pumpPage(tester, fake);

    await tester.tap(find.byKey(const Key('shopTypeApprove-req-1')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('shopTypeSearch')), 'عط');
    await settle(tester);

    expect(find.byKey(const Key('shopTypeOption-perfumes')), findsOneWidget);
    expect(find.byKey(const Key('shopTypeOption-grocery')), findsNothing);
  });

  testWidgets('a not-a-cashier-type refusal keeps the dialog open', (
    tester,
  ) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [pendingRequest()],
      },
      decideError: PostgrestException(message: 'Not a cashier type: grocery'),
    );
    final l10n = await pumpPage(tester, fake);

    await tester.tap(find.byKey(const Key('shopTypeApprove-req-1')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('shopTypeOption-grocery')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('shopTypeApproveConfirm')));
    await settle(tester);

    // Dialog survives with the refusal written inside it.
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(l10n.shopTypeNotCashierType), findsOneWidget);

    fake.decideError = null;
    await tester.tap(find.byKey(const Key('shopTypeApproveConfirm')));
    await settle(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(l10n.shopTypeApprovedDone), findsOneWidget);
    await drainSnackBar(tester);
  });

  testWidgets('reject sends a rejection and announces it', (tester) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [pendingRequest()],
      },
    );
    final l10n = await pumpPage(tester, fake);

    await tester.tap(find.byKey(const Key('shopTypeReject-req-1')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('shopTypeRejectConfirm')));
    await settle(tester);

    expect(fake.decisions, hasLength(1));
    expect(fake.decisions.single.approve, isFalse);
    expect(fake.decisions.single.type, isNull);
    expect(find.text(l10n.shopTypeRejectedDone), findsOneWidget);
    await drainSnackBar(tester);
  });

  testWidgets('already decided closes the dialog and refreshes the list', (
    tester,
  ) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [pendingRequest()],
      },
      decideError: PostgrestException(message: 'Request already decided'),
    );
    final l10n = await pumpPage(tester, fake);
    final callsBefore = fake.listCalls;

    await tester.tap(find.byKey(const Key('shopTypeReject-req-1')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('shopTypeRejectConfirm')));
    await settle(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(l10n.shopTypeAlreadyDecided), findsOneWidget);
    expect(fake.listCalls, greaterThan(callsBefore));
    await drainSnackBar(tester);
  });

  testWidgets('a decided row leaves the screen even when the reload fails', (
    tester,
  ) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [
          pendingRequest(),
          pendingRequest(id: 'req-2', merchantName: 'ShowMasr Store'),
        ],
      },
    );
    final l10n = await pumpPage(tester, fake);
    expect(find.byKey(const Key('shopTypeApprove-req-1')), findsOneWidget);

    // The decision lands but the follow-up list read fails: the
    // decided row must not stay on screen with live buttons.
    fake.listError = Exception('socket closed');
    await tester.tap(find.byKey(const Key('shopTypeApprove-req-1')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('shopTypeOption-grocery')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('shopTypeApproveConfirm')));
    await settle(tester);

    expect(fake.decisions, hasLength(1));
    expect(find.byKey(const Key('shopTypeApprove-req-1')), findsNothing);
    expect(find.byKey(const Key('shopTypeReject-req-1')), findsNothing);
    expect(find.byKey(const Key('shopTypeApprove-req-2')), findsOneWidget);
    // The failed reload announces itself first; the approval
    // announcement queues behind it.
    expect(find.text(l10n.shopTypeLoadFailed), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text(l10n.shopTypeApprovedDone), findsOneWidget);
    await drainSnackBar(tester);
  });

  testWidgets(
    'a forbidden refresh replaces the rows with the forbidden state',
    (tester) async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest()],
        },
      );
      final l10n = await pumpPage(tester, fake);
      expect(find.byKey(const Key('shopTypeApprove-req-1')), findsOneWidget);

      // Permission revoked mid-session: the next refresh is refused.
      fake.listError = PostgrestException(message: 'Not authorized');
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await settle(tester);

      expect(find.text(l10n.adminForbiddenTitle), findsOneWidget);
      expect(find.byKey(const Key('shopTypeApprove-req-1')), findsNothing);
      expect(find.byKey(const Key('shopTypeReject-req-1')), findsNothing);
      expect(find.text('محل النور'), findsNothing);
    },
  );

  testWidgets('forbidden survives a generic refresh failure', (tester) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [pendingRequest()],
      },
    );
    final l10n = await pumpPage(tester, fake);
    expect(find.byKey(const Key('shopTypeApprove-req-1')), findsOneWidget);

    fake.listError = PostgrestException(message: 'Not authorized');
    await tester.tap(find.byTooltip(l10n.refresh));
    await settle(tester);
    expect(find.text(l10n.adminForbiddenTitle), findsOneWidget);

    // The server's last authoritative answer is the refusal. A
    // generic failure on the next refresh must not bring the
    // refused rows back with live buttons.
    fake.listError = Exception('socket closed');
    await tester.tap(find.byTooltip(l10n.refresh));
    await settle(tester);

    expect(find.text(l10n.adminForbiddenTitle), findsOneWidget);
    expect(find.byKey(const Key('shopTypeApprove-req-1')), findsNothing);
    expect(find.byKey(const Key('shopTypeReject-req-1')), findsNothing);
    expect(find.text('محل النور'), findsNothing);
  });

  testWidgets(
    'forbidden retry failing generically stays forbidden, then recovers',
    (tester) async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest()],
        },
      );
      final l10n = await pumpPage(tester, fake);
      expect(find.byKey(const Key('shopTypeApprove-req-1')), findsOneWidget);

      fake.listError = PostgrestException(message: 'Not authorized');
      await tester.tap(find.byTooltip(l10n.refresh));
      await settle(tester);
      expect(find.text(l10n.adminForbiddenTitle), findsOneWidget);

      // Retry rebuilds the provider; the rebuild fails generically
      // while the refused rows are retained on the error state.
      fake.listError = Exception('socket closed');
      await tester.tap(find.widgetWithText(OutlinedButton, l10n.retry));
      await settle(tester);

      expect(find.text(l10n.adminForbiddenTitle), findsOneWidget);
      expect(find.byKey(const Key('shopTypeApprove-req-1')), findsNothing);
      expect(find.byKey(const Key('shopTypeReject-req-1')), findsNothing);
      expect(find.text('محل النور'), findsNothing);

      // A load that actually succeeds ends the refusal.
      fake.listError = null;
      await tester.tap(find.widgetWithText(OutlinedButton, l10n.retry));
      await settle(tester);

      expect(find.text(l10n.adminForbiddenTitle), findsNothing);
      expect(find.byKey(const Key('shopTypeApprove-req-1')), findsOneWidget);
    },
  );

  testWidgets('load more appends the next page and then ends', (tester) async {
    final firstPage = [
      for (var i = 0; i < 50; i++)
        pendingRequest(id: 'req-$i', merchantName: 'محل $i'),
    ];
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': firstPage,
        'pending:50': [
          pendingRequest(id: 'req-last', merchantName: 'المحل الأخير'),
        ],
      },
    );
    final l10n = await pumpPage(tester, fake);

    // Scrolling toward the end triggers load-more (button or the
    // scroll listener, whichever fires first); the appended row is
    // the assertion either way.
    await tester.scrollUntilVisible(
      find.text('المحل الأخير'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await settle(tester);

    expect(find.text('المحل الأخير'), findsOneWidget);
    expect(find.text(l10n.shopTypeLoadMore), findsNothing);
  });

  testWidgets('the approved tab shows the decided type and note', (
    tester,
  ) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'approved:0': [approvedRequest()],
      },
    );
    final l10n = await pumpPage(tester, fake);

    await tester.tap(find.text(l10n.approved));
    await settle(tester);

    expect(find.text('ShowMasr Store'), findsOneWidget);
    expect(
      find.text(l10n.shopTypeApprovedType(l10n.typePerfumes)),
      findsOneWidget,
    );
    expect(
      find.text(l10n.shopTypeReviewNote('نشاط عطور واضح')),
      findsOneWidget,
    );
    // Decided rows carry no decision buttons.
    expect(find.byKey(const Key('shopTypeApprove-req-approved')), findsNothing);
  });

  group('notifier', () {
    test('loadMore appends pages until a short page ends the list', () async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [
            for (var i = 0; i < 50; i++) pendingRequest(id: 'req-$i'),
          ],
          'pending:50': [pendingRequest(id: 'req-last')],
        },
      );
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});

      final initial = await container.read(
        shopTypeRequestsProvider('pending').future,
      );
      expect(initial.items, hasLength(50));
      expect(initial.hasMore, isTrue);

      await container
          .read(shopTypeRequestsProvider('pending').notifier)
          .loadMore();
      final after = container.read(shopTypeRequestsProvider('pending')).value!;
      expect(after.items, hasLength(51));
      expect(after.hasMore, isFalse);
    });

    test('a fixable refusal returns the error without refreshing', () async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest()],
        },
        decideError: PostgrestException(message: 'Not a cashier type: grocery'),
      );
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});

      await container.read(shopTypeRequestsProvider('pending').future);
      final callsBefore = fake.listCalls;
      final error = await container
          .read(shopTypeRequestsProvider('pending').notifier)
          .decide(request: pendingRequest(), approve: true, type: 'grocery');

      expect(error, ShopTypeRequestError.notCashierType);
      expect(fake.listCalls, callsBefore);
    });

    test('a successful decision refreshes the queue', () async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest()],
        },
      );
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});

      await container.read(shopTypeRequestsProvider('pending').future);
      final callsBefore = fake.listCalls;
      final error = await container
          .read(shopTypeRequestsProvider('pending').notifier)
          .decide(request: pendingRequest(), approve: true, type: 'grocery');

      expect(error, isNull);
      expect(fake.listCalls, greaterThan(callsBefore));
    });
  });
}
