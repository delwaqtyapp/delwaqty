import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Set once the merchant home has asked (or tried to ask) for a region in
/// this app run, so the prompt appears once per app entry and never again
/// after navigation. Held in memory on purpose: a restart asks again, and the
/// payout gate (961) is the backstop for anyone who keeps dismissing it.
bool merchantRegionPromptShownThisRun = false;

/// Asks the merchant to set their location: a dismissible dialog, then the
/// existing region picker. No default and no pre-selected region; the picker
/// starts empty. Returns true when a region was saved.
Future<bool> askMerchantToSetRegion(BuildContext context) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context);
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(l10n.payoutRegionNeeded),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l10n.payoutSetLocation),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return false;
  final picked = await RegionPickerSheet.show(context);
  if (picked == null || !context.mounted) return false;
  try {
    await container.read(selectRegionProvider)(
      region: picked,
      source: RegionPreferenceSource.manual,
    );
    container.invalidate(currentUserRegionProvider);
    if (context.mounted) context.showAppSnackBar(l10n.payoutRegionSaved);
    return true;
  } catch (_) {
    if (context.mounted) {
      context.showAppSnackBar(l10n.payoutErrorGeneric, isError: true);
    }
    return false;
  }
}
