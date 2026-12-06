import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

const merchantRegionPromptDayKey = 'merchant_region_prompt_last_day';

// Day the prompt was last started in this process, and a guard that is set
// synchronously so two overlapping dashboard launches cannot both open it.
// Keyed to the calendar day, not the process, so a long-running app asks
// again on a later day.
String? _promptDayInMemory;
bool _promptBusy = false;

String _today() {
  final n = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${two(n.month)}-${two(n.day)}';
}

/// Asks a merchant with no region to set one: at most once per calendar day
/// (one stored local date, plus an in-memory copy for the current process),
/// never twice at the same time, dismissible. The payout gate (961) is the
/// backstop for anyone who keeps dismissing it.
///
/// [merchantId] is read lazily; an empty id means no merchant, no prompt.
Future<void> maybeAskMerchantRegion(
  BuildContext context, {
  required Future<String> Function() merchantId,
}) async {
  if (_promptBusy) return; // sync check-and-set: no await before this line
  _promptBusy = true;
  try {
    final today = _today();
    if (_promptDayInMemory == today) return;
    final container = ProviderScope.containerOf(context);
    final id = await merchantId();
    if (!context.mounted || id.isEmpty) return;
    final region = await container.read(currentUserRegionProvider.future);
    if (!context.mounted || region != null) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(merchantRegionPromptDayKey) == today) {
      _promptDayInMemory = today;
      return;
    }
    // Written before the dialog opens: dismissing, or backgrounding mid
    // dialog, still counts for the day.
    _promptDayInMemory = today;
    await prefs.setString(merchantRegionPromptDayKey, today);
    if (!context.mounted) return;
    await askMerchantToSetRegion(context);
  } catch (_) {
    // A failed read must not block the dashboard; the payout gate still holds.
  } finally {
    _promptBusy = false;
  }
}

/// Asks the merchant to set their location: a dismissible dialog, then the
/// existing region picker. No default and no pre-selected region; the picker
/// starts empty. Returns true when a region was saved.
///
/// The write is guarded on the region the picker was opened with: the
/// merchant's saved region is read fresh before the picker opens and again
/// right before the write, and if it changed underneath (saved elsewhere
/// while the picker was open) nothing is overwritten. The region decides who
/// can review the merchant's payouts, so a stale picker must not move it.
/// This is a client-side compare-then-write: a change landing between the
/// re-read and the upsert is not excluded (that would need a conditional
/// write on the server).
Future<bool> askMerchantToSetRegion(BuildContext context) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context);
  final auth = container.read(authStateProvider);
  final userId = auth is AuthAuthenticated ? auth.user.id : null;
  if (userId == null) return false;
  final repository = container.read(regionRepositoryProvider);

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

  try {
    final openedWith = (await repository.getUserRegion(userId))?.regionId;
    if (!context.mounted) return false;
    final picked = await RegionPickerSheet.show(
      context,
      selectedRegionId: openedWith,
    );
    if (picked == null || !context.mounted) return false;
    final now = (await repository.getUserRegion(userId))?.regionId;
    if (now != openedWith) {
      container.invalidate(currentUserRegionProvider);
      if (context.mounted) context.showAppSnackBar(l10n.payoutRegionChanged);
      return false;
    }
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
