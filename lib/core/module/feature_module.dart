import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:go_router/go_router.dart';

enum DrawerPosition { header, body, settings, footer }

enum ModuleCapability {
  searchable,
  hasNotifications,
  hasLocation,
  hasPayments,
  hasAI,
  hasOfflineMode,
  hasDeepLinks,
  requiresMap,
  requiresPayments,
  requiresDelivery,
  requiresChat,
  requiresWallet,
}

class DrawerEntry {
  const DrawerEntry({
    required this.id,
    required this.label,
    required this.icon,
    required this.onTap,
    this.position = DrawerPosition.body,
    this.badgeStream,
    this.featureKey,
  });

  final String id;
  final String Function(BuildContext) label;
  final IconData icon;
  final void Function(BuildContext, WidgetRef) onTap;
  final DrawerPosition position;
  final Stream<int>? Function(Ref)? badgeStream;

  /// When set, the entry is offered only while this platform feature is on.
  /// An entry that cannot prove its feature is on is not offered: the menu is
  /// a door, and a door to a switched-off feature should not be drawn.
  final String? featureKey;
}

/// The entries whose platform feature is on. An entry with no
/// [DrawerEntry.featureKey] is always offered; one with a key is offered only
/// when [isOn] reports that feature on.
List<DrawerEntry> drawerEntriesFor(
  Iterable<DrawerEntry> entries,
  bool Function(String key) isOn,
) => entries
    .where((entry) => entry.featureKey == null || isOn(entry.featureKey!))
    .toList(growable: false);

abstract class FeatureModule {
  String get id;

  String name(BuildContext context);

  IconData? get icon;

  bool get isNavModule;

  int get navPriority;

  List<RouteBase> get standaloneRoutes => [];

  StatefulShellBranch? buildBranch() => null;

  List<RouteBase> get shellSubRoutes => [];

  List<DrawerEntry> get drawerEntries => [];

  List<Override> providerOverrides(Ref ref) => [];

  Future<void> onRegister() async {}

  Future<void> onActivate() async {}

  Future<void> onDeactivate() async {}

  List<String> get dependsOn => [];

  Set<ModuleCapability> get capabilities => {};

  Stream<int>? badgeStream(Ref ref) => null;
}
