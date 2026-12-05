import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/admin/orders/presentation/pages/admin_order_detail_page.dart';
import 'package:delwaqty/features/admin/orders/presentation/pages/admin_orders_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Admin order recovery screens (workstream E, migration 813).
///
/// Before this, the admin app had no order list and no order detail at all -
/// only status counts - so an admin could not open the order a customer was
/// complaining about.
class AdminOrdersModule extends FeatureModule {
  @override
  String get id => 'admin_orders';

  @override
  String name(BuildContext context) =>
      AppLocalizations.of(context).adminOrdersTitle;

  @override
  IconData? get icon => Icons.receipt_long_rounded;

  @override
  bool get isNavModule => false;

  @override
  int get navPriority => 84;

  @override
  List<RouteBase> get standaloneRoutes => <RouteBase>[
    GoRoute(
      path: '/admin/orders',
      pageBuilder: (BuildContext context, GoRouterState state) =>
          CustomTransitionPage<void>(
            key: const ValueKey('AdminOrdersPage-null'),
            transitionDuration: const Duration(milliseconds: 320),
            reverseTransitionDuration: const Duration(milliseconds: 220),
            transitionsBuilder:
                (
                  BuildContext context,
                  Animation<double> animation,
                  Animation<double> secondaryAnimation,
                  Widget child,
                ) {
                  return SlideTransition(
                    position:
                        Tween<Offset>(
                          begin: const Offset(0.04, 0),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutCubic,
                          ),
                        ),
                    child: child,
                  );
                },
            child: const AdminShell(child: AdminOrdersPage()),
          ),
    ),
    GoRoute(
      path: '/admin/orders/:id',
      pageBuilder: (BuildContext context, GoRouterState state) {
        final String orderId = state.pathParameters['id'] ?? '';
        return CustomTransitionPage<void>(
          key: ValueKey<String>('AdminOrderDetailPage-$orderId'),
          transitionDuration: const Duration(milliseconds: 320),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          transitionsBuilder:
              (
                BuildContext context,
                Animation<double> animation,
                Animation<double> secondaryAnimation,
                Widget child,
              ) {
                return SlideTransition(
                  position:
                      Tween<Offset>(
                        begin: const Offset(0.04, 0),
                        end: Offset.zero,
                      ).animate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                        ),
                      ),
                  child: child,
                );
              },
          child: AdminShell(child: AdminOrderDetailPage(orderId: orderId)),
        );
      },
    ),
  ];
}
