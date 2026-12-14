import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/cart_page.dart';
import 'package:delwaqty/features/customer/search/presentation/pages/search_page.dart';
import 'package:delwaqty/features/customer/search/search_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  testWidgets('/market/search lands on a search page, not the cart', (
    tester,
  ) async {
    // Both modules are registered in the customer app
    // (lib/customer/module_registry.dart); /market/search is a legacy
    // nested route that used to build CartPage.
    final router = GoRouter(
      initialLocation: '/market/search',
      routes: [
        ...CommerceModule().standaloneRoutes,
        ...SearchModule().buildBranch()!.routes,
      ],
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
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    expect(find.byType(CartPage), findsNothing);
  });
}
