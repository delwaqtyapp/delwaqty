import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/orders_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class OrdersModule extends FeatureModule {
  @override
  String get id => 'orders';

  @override
  String name(BuildContext context) => AppLocalizations.of(context).orders;

  @override
  IconData? get icon => Icons.receipt_long_outlined;

  // Orders left the bottom bar with the Founder bar (2026-12-17): the
  // bar holds the five approved destinations, and orders stay one tap
  // away from the side menu (the drawer entry below) and from the
  // account page's previous-orders action. /orders is a standalone
  // route now, like /market/orders already was.
  @override
  bool get isNavModule => false;

  @override
  int get navPriority => 30;

  @override
  Set<ModuleCapability> get capabilities => {};

  @override
  List<String> get dependsOn => ['commerce'];

  @override
  List<DrawerEntry> get drawerEntries => [
    DrawerEntry(
      id: 'orders',
      label: (ctx) => AppLocalizations.of(ctx).orders,
      icon: Icons.receipt_long_outlined,
      onTap: (ctx, ref) {
        // push, not go: /orders is standalone now, and back must
        // return to the shell instead of exiting the app.
        ctx.push('/orders');
      },
    ),
  ];

  @override
  List<RouteBase> get standaloneRoutes => [
    GoRoute(
      path: '/orders',
      name: 'orders',
      builder: (context, state) => const OrdersPage(),
    ),
  ];
}
