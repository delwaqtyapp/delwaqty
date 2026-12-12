import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:delwaqty/features/customer/commerce/presentation/pages/cart_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import 'package:delwaqty/features/admin/support_chat/support_chat_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/order_tracking_page.dart';
import 'package:delwaqty/features/customer/search/presentation/pages/search_page.dart';
import 'package:delwaqty/features/customer/search/search_module.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/shared/widgets/floating_glass_buttons.dart';

void main() {
  group('clean tester launch customer defects', () {
    testWidgets('/search builds a search page, not the cart', (tester) async {
      final branch = SearchModule().buildBranch()!;
      final router = GoRouter(
        initialLocation: '/search',
        routes: branch.routes,
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            routerConfig: router,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(SearchPage), findsOneWidget);
      expect(find.byType(CartPage), findsNothing);
    });

    test('captain section shows at pickedUp and live refresh stops at end', () {
      expect(orderTrackingShowsDriver(OrderStatus.pickedUp), isTrue);
      expect(orderTrackingShowsDriver(OrderStatus.inTransit), isTrue);
      expect(orderTrackingShowsDriver(OrderStatus.pending), isFalse);
      expect(orderTrackingShowsDriver(OrderStatus.delivered), isFalse);
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.pickedUp), isTrue);
      expect(orderTrackingNeedsLiveRefresh(null), isTrue);
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.delivered), isFalse);
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.cancelled), isFalse);
    });

    test('support chat registers a side-menu entry', () {
      final entries = SupportChatModule().drawerEntries;
      expect(entries.map((entry) => entry.id), contains('support_chat'));
      expect(
        entries.singleWhere((entry) => entry.id == 'support_chat').badgeStream,
        isNotNull,
      );
    });

    test('no tip wallet transaction type exists', () {
      // A tip is cash hand-to-hand outside the platform and is never
      // recorded (Founder correction 2026-12-12), so the wallet has
      // no tip line.
      expect(
        TransactionType.values.map((t) => t.name),
        isNot(contains('tip')),
      );
    });

    testWidgets('glass circle hit area is at least 44x44 at visual 36', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: FloatingGlassCircleButton(
                size: 36,
                tooltip: 'search',
                child: Icon(Icons.search_rounded),
              ),
            ),
          ),
        ),
      );
      final size = tester.getSize(find.byType(FloatingGlassCircleButton));
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    });
  });
}
