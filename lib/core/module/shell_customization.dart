import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Per-app customization of the shared navigation shell.
///
/// The customer and driver apps leave both providers at `null` and keep the
/// static module list. The provider app overrides them so the bottom tabs and
/// the side menu follow the signed-in account type (restaurant,
/// shop, home services, teacher...). This is a UX layer only; server-side
/// authorization (RLS / RPC) stays the enforcement.
class ShellNavConfig {
  const ShellNavConfig({required this.visibleModuleIds, this.labelFor});

  /// Ordered ids of the nav modules to show. Modules not listed are hidden.
  final List<String> visibleModuleIds;

  /// Optional label override for a module id. Return `null` to keep the
  /// module's own name.
  final String? Function(String moduleId, AppLocalizations l10n)? labelFor;
}

/// Overridden by the provider app. `null` means "show every nav module".
final shellNavConfigProvider = Provider<ShellNavConfig?>((ref) => null);

/// Overridden by the provider app. `null` means "show every drawer entry".
final drawerEntryFilterProvider = Provider<bool Function(String id)?>(
  (ref) => null,
);

/// Which bottom navigation the shell renders. The customer app uses the
/// Founder floating icon row; the driver and provider apps keep the classic
/// glass pill bar.
enum ShellBottomNavStyle { classic, founder }

final shellBottomNavStyleProvider = Provider<ShellBottomNavStyle>(
  (ref) => ShellBottomNavStyle.classic,
);

/// Optional floating pill rendered above the bottom bar (the customer
/// app's cart pill). `null` renders nothing. The widget itself owns its
/// visibility (the cart pill hides while the cart is empty), so the
/// shared shell never imports customer commerce code.
final shellFloatingPillProvider = Provider<Widget?>((ref) => null);

/// Whether the Founder bar's orders destination carries its red dot.
///
/// The shared shell draws the bar and never imports customer code, so the
/// state arrives through this slot: the customer app fills it with the live
/// orders source (`hasActiveOrderProvider`). Default off, so an app that mounts
/// the Founder bar without a dot source shows no dot rather than a decoration.
final founderNavOrdersDotProvider = Provider<bool>((ref) => false);
