import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Set once the merchant home has asked in this app run, so navigation never
/// re-asks. The day check below is the real limit across launches.
bool merchantRegionPromptShownThisRun = false;

const merchantRegionPromptDayKey = 'merchant_region_prompt_last_day';

String _today() {
  final n = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${two(n.month)}-${two(n.day)}';
}

/// True when the prompt has not been shown yet on this calendar day (device
/// local date). One stored date: a merchant who dismisses it is asked at most
/// once per day until a region exists, never on every launch. The payout gate
/// (961) is the backstop.
Future<bool> merchantRegionPromptDueToday() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(merchantRegionPromptDayKey) != _today();
}

Future<void> markMerchantRegionPromptShownToday() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(merchantRegionPromptDayKey, _today());
}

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
