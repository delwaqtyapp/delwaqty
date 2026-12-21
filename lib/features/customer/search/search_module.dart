import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/features/customer/search/presentation/pages/search_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class SearchModule extends FeatureModule {
  @override
  String get id => 'search';

  @override
  String name(BuildContext context) => AppLocalizations.of(context).search;

  @override
  IconData? get icon => Icons.search_rounded;

  @override
  bool get isNavModule => true;

  @override
  int get navPriority => 20;

  @override
  Set<ModuleCapability> get capabilities => {ModuleCapability.searchable};

  // The cart used to share this branch (the old bar's second tab was
  // the cart). Since the Founder bar (2026-12-17) the cart lives in the
  // floating pill above the bar and opens /market/cart; /cart stays as
  // a redirect so old links keep landing on the cart.
  @override
  List<RouteBase> get standaloneRoutes => [
    GoRoute(path: '/cart', redirect: (context, state) => '/market/cart'),
  ];

  @override
  StatefulShellBranch? buildBranch() {
    return StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/search',
          name: 'search',
          builder: (context, state) => SearchPage(
            initialQuery:
                state.uri.queryParameters['q'] ??
                (state.extra is String ? state.extra! as String : ''),
          ),
        ),
      ],
    );
  }
}
