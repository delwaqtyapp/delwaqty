import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';

/// Opens [RegionPickerSheet] bounded by the signed-in admin's own footprint.
///
/// Every screen that hands a region to an admin call opens the picker this way.
/// Migration 1303 refuses a region outside the caller's scope, so a picker that
/// lists the whole country offers an admin scoped to one branch a choice the
/// server will reject - a dead end dressed up as a control.
///
/// The scope is read, not assumed. An admin whose scope cannot be loaded comes
/// back as [AdminRegionScope.restricted] with no ids, and the picker then shows
/// nothing selectable rather than everything: failing closed here means "ask
/// the owner", failing open means "hand out a branch you do not run".
Future<Region?> showScopedRegionPicker(
  BuildContext context,
  WidgetRef ref, {
  String? selectedRegionId,
}) async {
  final scope = await ref.read(adminRegionScopeProvider.future);
  final restricted = !scope.unrestricted;
  final roots = restricted
      ? await ref.read(adminScopeRootsProvider.future)
      : const <Region>[];
  if (!context.mounted) return null;
  return RegionPickerSheet.show(
    context,
    selectedRegionId: selectedRegionId,
    roots: restricted ? roots : null,
    allowedIds: restricted ? scope.regionIds : null,
  );
}
