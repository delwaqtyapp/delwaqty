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

// Day the prompt was last started in this process. Keyed to the calendar day,
// not the process, so a long-running app asks again on a later day.
String? _promptDayInMemory;

// One lock for the whole set-location flow, taken synchronously (no await
// before the check-and-set). Both entry points, the dashboard prompt and the
// payout recovery, go through it, so two dialogs can never be open or pending
// at once.
bool _flowBusy = false;

String _today() {
  final n = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${two(n.month)}-${two(n.day)}';
}

/// Asks a merchant with no region to set one: at most once per calendar day
/// (one stored local date, plus an in-memory copy for the current process),
/// dismissible. The payout gate (961) is the backstop for anyone who keeps
/// dismissing it. [merchantId] is read lazily; empty means no merchant.
Future<void> maybeAskMerchantRegion(
  BuildContext context, {
  required Future<String> Function() merchantId,
}) async {
  if (_flowBusy) return;
  _flowBusy = true;
  try {
    if (_promptDayInMemory == _today()) return;
    final container = ProviderScope.containerOf(context);
    final id = await merchantId();
    if (!context.mounted || id.isEmpty) return;
    final region = await container.read(currentUserRegionProvider.future);
    if (!context.mounted || region != null) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(merchantRegionPromptDayKey) == _today()) {
      _promptDayInMemory = _today();
      return;
    }
    // The day is read at the moment of the write, not at the start of the
    // flow, so a midnight rollover during the awaits above records the day
    // the prompt is actually shown. Written before the dialog opens:
    // dismissing, or backgrounding mid dialog, still counts for the day.
    final writeDay = _today();
    _promptDayInMemory = writeDay;
    await prefs.setString(merchantRegionPromptDayKey, writeDay);
    if (!context.mounted) return;
    await _runAsk(context);
  } catch (_) {
    // A failed read must not block the dashboard; the payout gate still holds.
  } finally {
    _flowBusy = false;
  }
}

/// Payout recovery entry: asks the merchant to set their location. Returns
/// true only when the server confirms the region for the merchant who started
/// the flow. Returns false at once if another set-location flow is running.
Future<bool> askMerchantToSetRegion(BuildContext context) async {
  if (_flowBusy) {
    // Another set-location prompt is already open or pending. The payout was
    // refused for want of a region, so say that, never leave a bare refusal.
    context.showAppSnackBar(AppLocalizations.of(context).payoutRegionNeeded);
    return false;
  }
  _flowBusy = true;
  try {
    return await _runAsk(context);
  } finally {
    _flowBusy = false;
  }
}

/// A dismissible dialog, then the existing region picker. No default and no
/// pre-selected region; the picker starts empty.
///
/// The write targets the merchant who started the flow (their user id is
/// captured first, and the write goes through the repository for that id, not
/// through the selection provider, which would save to a guest device
/// preference if the session had gone). Before writing, the signed-in user
/// must still be that merchant and their saved region must still be what the
/// picker opened with. After writing, the value is read back from the server
/// for that merchant; success is shown only if it equals the pick.
/// Compare-then-write is still client-side: a change landing between the
/// re-read and the upsert is not excluded without a conditional server write.
Future<bool> _runAsk(BuildContext context) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context);
  String? currentUserId() {
    final a = container.read(authStateProvider);
    return a is AuthAuthenticated ? a.user.id : null;
  }

  final userId = currentUserId();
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

  void failed() {
    if (context.mounted) {
      context.showAppSnackBar(l10n.payoutErrorGeneric, isError: true);
    }
  }

  try {
    final openedWith = (await repository.getUserRegion(userId))?.regionId;
    if (!context.mounted) return false;
    final picked = await RegionPickerSheet.show(
      context,
      selectedRegionId: openedWith,
    );
    if (picked == null || !context.mounted) return false;
    if (currentUserId() != userId) {
      failed();
      return false;
    }
    final before = (await repository.getUserRegion(userId))?.regionId;
    if (before != openedWith) {
      container.invalidate(currentUserRegionProvider);
      if (context.mounted) context.showAppSnackBar(l10n.payoutRegionChanged);
      return false;
    }
    try {
      await repository.setUserRegion(
        userId: userId,
        regionId: picked.id,
        source: RegionPreferenceSource.manual,
      );
    } catch (_) {
      // The write may or may not have landed: drop the cached region so the
      // app re-reads the server instead of showing a stale value.
      container.invalidate(currentUserRegionProvider);
      rethrow;
    }
    // The write returned without error, so the server has the pick. Refresh
    // the app's region from the server now, before and independent of the
    // confirmation read below; a failed confirmation must not leave the old
    // value on screen.
    container.invalidate(currentUserRegionProvider);
    String? saved;
    try {
      saved = (await repository.getUserRegion(userId))?.regionId;
    } catch (_) {
      if (context.mounted) {
        context.showAppSnackBar(l10n.payoutRegionUnconfirmed, isError: true);
      }
      return false;
    }
    if (saved != picked.id) {
      failed();
      return false;
    }
    if (context.mounted) context.showAppSnackBar(l10n.payoutRegionSaved);
    return true;
  } catch (_) {
    failed();
    return false;
  }
}
