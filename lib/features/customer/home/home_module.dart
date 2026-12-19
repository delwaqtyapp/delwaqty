import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_module.dart';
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
  IconData? get selectedIcon => Icons.home_rounded;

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

  // «جميع الخدمات» page removed by Founder direction 2026-12-11
  // 17:01 EET: no /services route and no drawer entry point, so no
  // dead navigation remains. Categories live on the home strip.
}
