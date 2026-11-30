import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/driver_stats.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _targetKey(String driverId) => 'driver_daily_target_egp_$driverId';
const _kEarnedTypes = {'trip', 'bonus', 'tip'};

/// Sum of today's (device local day) positive earnings of the earned types.
double todayEarnings(Iterable<DriverEarning> earnings, DateTime now) {
  var total = 0.0;
  for (final e in earnings) {
    final d = e.createdAt.toLocal();
    if (d.year == now.year &&
        d.month == now.month &&
        d.day == now.day &&
        _kEarnedTypes.contains(e.type) &&
        e.amount > 0) {
      total += e.amount;
    }
  }
  return total;
}

final todayEarningsProvider = FutureProvider.autoDispose.family<double, String>(
  (ref, driverId) async {
    final rows = await ref
        .watch(dispatchRepositoryProvider)
        .getEarnings(driverId, limit: 300);
    return todayEarnings(rows, DateTime.now());
  },
);

final dailyTargetProvider = FutureProvider.autoDispose.family<double?, String>((
  ref,
  driverId,
) async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getDouble(_targetKey(driverId));
});

/// Whole numbers show without decimals, fractions with two.
String formatEgp(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

/// Today's earnings with an optional personal target and progress bar.
/// Local-only target (no server), shown above the balance.
class DailyTargetCard extends ConsumerWidget {
  const DailyTargetCard({super.key, required this.driverId});

  final String driverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final earned = ref.watch(todayEarningsProvider(driverId)).value;
    final target = ref.watch(dailyTargetProvider(driverId)).value;
    if (earned == null) return const SizedBox.shrink();
    final hasTarget = target != null && target > 0;
    final progress = hasTarget ? (earned / target).clamp(0.0, 1.0) : 0.0;
    final reached = hasTarget && earned >= target;
    String money(double v) =>
        l10n.amountWithCurrency(formatEgp(v), l10n.currencySymbol);

    return Card(
      key: const Key('dailyTargetCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.earningsToday,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                TextButton(
                  key: const Key('dailyTargetEdit'),
                  onPressed: () => _editTarget(context, ref, target),
                  child: Text(
                    hasTarget
                        ? l10n.dailyTargetEditButton
                        : l10n.dailyTargetSet,
                  ),
                ),
              ],
            ),
            Text(
              money(earned),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (hasTarget) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: AppSpacing.borderRadiusMd,
                child: LinearProgressIndicator(
                  key: const Key('dailyTargetBar'),
                  value: progress,
                  minHeight: 10,
                  color: reached ? AppColors.successLight : null,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                reached
                    ? l10n.dailyTargetReached
                    : l10n.dailyTargetProgress(money(earned), money(target)),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _editTarget(
    BuildContext context,
    WidgetRef ref,
    double? current,
  ) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(
      text: current == null ? '' : formatEgp(current),
    );
    final result = await showDialog<double?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final v = double.tryParse(
            controller.text.trim().replaceAll(',', '.'),
          );
          final valid = v != null && v > 0 && v <= 100000;
          return AlertDialog(
            title: Text(l10n.dailyTargetEdit),
            content: TextField(
              key: const Key('dailyTargetField'),
              controller: controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(suffixText: l10n.currencySymbol),
            ),
            actions: [
              if (current != null)
                TextButton(
                  key: const Key('dailyTargetClear'),
                  onPressed: () => Navigator.pop(ctx, -1.0),
                  child: Text(l10n.clear),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const Key('dailyTargetSave'),
                onPressed: valid ? () => Navigator.pop(ctx, v) : null,
                child: Text(l10n.save),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (result == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (result < 0) {
      await prefs.remove(_targetKey(driverId));
    } else {
      await prefs.setDouble(_targetKey(driverId), result);
    }
    ref.invalidate(dailyTargetProvider(driverId));
  }
}
