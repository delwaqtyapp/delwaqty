import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/features/customer/pharmacy/pharmacy_flags.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/pages/pharmacy_directory_page.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/pages/pharmacy_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class PharmacyModule extends FeatureModule {
  PharmacyModule({
    this.directoryEntryEnabled = PharmacyFlags.directoryEntryEnabled,
  });

  /// Whether the directory is reachable and named in the shell.
  ///
  /// Off by default, because the directory cannot show anything until the
  /// merchant type admits pharmacy and a pharmacy merchant exists: an entry
  /// point would open an empty screen. The value comes from a compile-time
  /// constant when the module is constructed, before the registry freezes, so
  /// no frame can paint the row before the answer is known.
  ///
  /// It gates the drawer entry and the routes together: hiding the row while
  /// leaving /pharmacy in the router would still land a deep link or a push
  /// notification on the empty directory. With the flag off no entry object is
  /// built at all, so there is no blank row to render.
  final bool directoryEntryEnabled;

  @override
  String get id => 'pharmacy';

  @override
  String name(BuildContext context) =>
      AppLocalizations.of(context).pharmaciesTitle;

  @override
  IconData? get icon => Icons.local_pharmacy_outlined;

  @override
  bool get isNavModule => false;

  @override
  int get navPriority => 0;

  @override
  List<RouteBase> get standaloneRoutes => directoryEntryEnabled
      ? [
          GoRoute(
            path: '/pharmacy',
            name: 'pharmacy-directory',
            builder: (context, state) => const PharmacyDirectoryPage(),
            routes: [
              GoRoute(
                path: ':id',
                name: 'pharmacy-detail',
                builder: (context, state) =>
                    PharmacyPage(pharmacyId: state.pathParameters['id']!),
              ),
            ],
          ),
        ]
      : const [];

  @override
  List<DrawerEntry> get drawerEntries => directoryEntryEnabled
      ? [
          DrawerEntry(
            id: 'pharmacy',
            label: (context) => AppLocalizations.of(context).pharmaciesTitle,
            icon: Icons.local_pharmacy_outlined,
            onTap: (context, ref) {
              context.push('/pharmacy');
            },
          ),
        ]
      : const [];
}
