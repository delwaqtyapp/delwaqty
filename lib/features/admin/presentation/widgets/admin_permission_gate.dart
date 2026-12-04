import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart'
    show adminIsOwnerProvider;
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart'
    show myAdminPermissionsProvider;
import 'package:delwaqty/l10n/app_localizations.dart';

/// F24: route-level permission gate for the admin module.
///
/// Only the sensitive clusters are gated -- financial pages on
/// FINANCIAL_VIEW, platform-config on SETTINGS_VIEW, the owner
/// dashboard on the owner -- because the server default matrix already
/// grants every active admin the read codes for orders, members,
/// merchants, drivers, analytics and audit log, so gating those would
/// hide nothing. While the permissions are loading the gate shows a
/// spinner (no flash of guarded content); on any read error it fails
/// closed to the forbidden page. The server still enforces every
/// mutation; this gate is navigation only.
///
/// The owner always passes: since 648/651 get_admin_permissions lists
/// all 49 codes in the owner's effective set, including FINANCIAL_VIEW
/// and SETTINGS_VIEW; the owner check is still OR-ed in explicitly.
class AdminPermissionGate extends ConsumerWidget {
  const AdminPermissionGate({
    required this.child,
    this.requiredPermission,
    this.ownerOnly = false,
    super.key,
  }) : assert(
         requiredPermission != null || ownerOnly,
         'AdminPermissionGate needs a permission or ownerOnly',
       );

  final Widget child;

  /// The permission code the viewer must hold (ignored when ownerOnly).
  final String? requiredPermission;

  /// When true, only the owner may open the page.
  final bool ownerOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context);
    final ownerAsync = ref.watch(adminIsOwnerProvider);
    // Both watches live at the top of build so the permissions
    // subscription is stable: watching myAdminPermissionsProvider only
    // inside the ownerAsync.when(data:) branch re-subscribed on every
    // owner-state transition.
    final permsAsync = ref.watch(myAdminPermissionsProvider);
    return ownerAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => _forbidden(context, loc),
      data: (isOwner) {
        if (ownerOnly) {
          return isOwner ? child : _forbidden(context, loc);
        }
        if (isOwner) return child;
        return permsAsync.when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (_, _) => _forbidden(context, loc),
          data: (codes) => codes.contains(requiredPermission)
              ? child
              : _forbidden(context, loc),
        );
      },
    );
  }

  Widget _forbidden(BuildContext context, AppLocalizations loc) {
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 48),
              const SizedBox(height: 12),
              Text(
                loc.adminForbiddenTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(loc.adminForbiddenBody, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
