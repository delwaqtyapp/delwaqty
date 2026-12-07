import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The region a scoped admin is looking at, in words, for the header of a list
/// that the server narrows by region.
///
/// The scope itself comes from the server (`admin_my_scope_region_ids`, 373)
/// and never from a guess: a client-side copy of the region rule is a copy
/// that goes wrong the day the rule moves. The names come from the same roots
/// the pickers already use, so nothing here resolves a region on its own.
///
/// This exists because the server filters out-of-scope rows silently: an admin
/// scoped to one governorate who sees an empty list cannot tell "there are no
/// merchants here" from "I am not allowed to see these". Naming the region in
/// the header, and again in the empty state, is the whole fix.
String adminScopeRegionLabel(
  AppLocalizations l10n, {
  required AdminRegionScope? scope,
  required List<Region>? roots,
  required bool loading,
  required String language,
}) {
  if (scope == null) {
    return loading ? l10n.adminScopeLoading : l10n.adminScopeUnknown;
  }
  if (scope.unrestricted) return l10n.adminScopeAllRegions;
  final names = (roots ?? const <Region>[])
      .map((r) => r.displayName(language).trim())
      .where((n) => n.isNotEmpty)
      .toList();
  // A restricted scope with no resolvable root is not "everything" and not a
  // region either. Say so rather than leaving the header blank.
  if (names.isEmpty) return l10n.adminScopeUnknown;
  return names.join(' · ');
}

/// One line above a region-scoped admin list: which region the rows are from.
class AdminScopeHeader extends ConsumerWidget {
  const AdminScopeHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scopeAsync = ref.watch(adminRegionScopeProvider);
    final rootsAsync = ref.watch(adminScopeRootsProvider);
    final label = adminScopeRegionLabel(
      l10n,
      scope: scopeAsync.value,
      roots: rootsAsync.value,
      loading: scopeAsync.isLoading,
      language: Localizations.localeOf(context).languageCode,
    );
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: scheme.surfaceContainerHighest,
      child: Row(
        children: [
          Icon(Icons.public_rounded, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.adminScopeShowing(label),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
