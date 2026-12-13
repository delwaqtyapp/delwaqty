import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/features/admin/radar/data/radar_api.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';

/// The few rows behind one signal. The server sends masked data only: short
/// id, first name, last three phone digits, status, age.
class RadarDrilldownPage extends ConsumerWidget {
  const RadarDrilldownPage({super.key, required this.signal});
  final String signal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final rows = ref.watch(radarDrilldownProvider(signal));
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.problemRadarDetailsTitle),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(radarDrilldownProvider(signal)),
          ),
        ],
      ),
      body: rows.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => AdminErrorState(
          message: appErrorText(context, e),
          onRetry: () => ref.invalidate(radarDrilldownProvider(signal)),
        ),
        data: (list) => list.isEmpty
            ? AdminEmptyState(message: l10n.problemRadarNoRows)
            : RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(radarDrilldownProvider(signal));
                  await ref.read(radarDrilldownProvider(signal).future);
                },
                child: ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsetsDirectional.all(AppSpacing.d16),
                  itemCount: list.length + 1,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.d8),
                  itemBuilder: (_, i) => i == 0
                      ? Text(
                          radarSignalName(l10n, signal),
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        )
                      : _RowCard(row: list[i - 1]),
                ),
              ),
      ),
    );
  }
}

class _RowCard extends StatelessWidget {
  const _RowCard({required this.row});
  final RadarRow row;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final who = [
      if ((row.firstName ?? '').isNotEmpty) row.firstName!,
      // U+2066 LRI + U+2069 PDI: isolate the masked phone tail so it renders LTR in RTL.
      if ((row.phoneTail ?? '').isNotEmpty) '\u2066•••${row.phoneTail}\u2069',
    ].join('  ');
    final details = <(IconData, String)>[
      if ((row.merchantName ?? '').isNotEmpty)
        (Icons.storefront_rounded, row.merchantName!),
      if (who.isNotEmpty) (Icons.person_rounded, who),
      if ((row.status ?? '').isNotEmpty)
        (Icons.flag_rounded, radarStatusLabel(l10n, row.status!)),
      if ((row.code ?? '').isNotEmpty)
        // U+2066 LRI + U+2069 PDI: isolate the code so it renders LTR in RTL.
        (Icons.tag_rounded, '\u2066${row.code!}\u2069'),
    ];
    return PremiumCard(
      pressAnimation: false,
      padding: const EdgeInsetsDirectional.all(AppSpacing.d16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            // U+2066 LRI + U+2069 PDI: isolate the ref so it renders LTR in RTL.
            l10n.problemRadarRef('\u2066${row.ref}\u2069'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          for (final d in details) ...[
            const SizedBox(height: AppSpacing.d4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(d.$1, size: 16, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: AppSpacing.d8),
                Expanded(child: Text(d.$2, style: theme.textTheme.bodyMedium)),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.d8),
          RadarPill(
            label: radarAgeLabel(l10n, row.ageMinutes),
            color: theme.colorScheme.primary,
            icon: Icons.schedule_rounded,
          ),
        ],
      ),
    );
  }
}
