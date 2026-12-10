import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/features/customer/home/presentation/pages/all_services_page.dart';
import 'package:delwaqty/features/customer/home/presentation/pages/weekly_market_page.dart';
import 'package:delwaqty/features/customer/home/presentation/pages/home_page.dart';
import 'package:delwaqty/features/_shared/feature_tour/feature_tour_gate.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class HomeModule extends FeatureModule {
  @override
  String get id => 'home';

  @override
  String name(BuildContext context) => AppLocalizations.of(context).home;

  @override
  IconData get icon => Icons.home_outlined;

  @override
  bool get isNavModule => true;

  @override
  int get navPriority => 10;

  @override
  StatefulShellBranch? buildBranch() {
    return StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/home',
          name: 'home',
          builder: (context, state) =>
              const CustomerFirstUseTourGate(child: HomePage()),
        ),
      ],
    );
  }

  @override
  List<RouteBase> get standaloneRoutes => [
    GoRoute(
      path: '/services',
      name: 'all-services',
      builder: (context, state) => const AllServicesPage(),
    ),
    GoRoute(
      path: '/weekly-market',
      builder: (context, state) => const WeeklyMarketPage(),
    ),
  ];

  @override
  List<DrawerEntry> get drawerEntries => [
    DrawerEntry(
      id: 'services',
      label: (ctx) => AppLocalizations.of(ctx).allServices,
      icon: Icons.grid_view_rounded,
      onTap: (ctx, ref) {
        ctx.push('/services');
      },
    ),
  ];
}
