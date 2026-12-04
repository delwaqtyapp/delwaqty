import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/features/customer/driver/domain/entities/driver_incident.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

final _incidentsProvider = FutureProvider<List<DriverIncident>>((ref) {
  return ref.watch(dispatchRepositoryProvider).getMyIncidents();
});

/// R4-CAP-08: the captain's own problem reports with their status. A report
/// used to be a black hole — filed, "reported", then nothing. Now he sees
/// each report and its resolution when support closes it.
class DriverIncidentsPage extends ConsumerWidget {
  const DriverIncidentsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final incidentsAsync = ref.watch(_incidentsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.myIncidents)),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(_incidentsProvider),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            incidentsAsync.when(
              loading: () =>
                  const Center(child: GenieLoader(kind: GenieKind.loaderBox)),
              error: (e, _) => ErrorState(
                art: GenieKind.error,
                message: appErrorText(context, e),
                retryLabel: AppLocalizations.of(context).errorRetryCta,
                onRetry: () => ref.invalidate(_incidentsProvider),
              ),
              data: (incidents) {
                if (incidents.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(child: Text(l10n.noIncidents)),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final incident in incidents) ...[
                      _IncidentCard(incident: incident),
                      const SizedBox(height: 12),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _IncidentCard extends StatelessWidget {
  const _IncidentCard({required this.incident});
  final DriverIncident incident;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    _kindLabel(l10n, incident.kind),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  incident.isResolved
                      ? l10n.incidentResolved
                      : l10n.incidentOpen,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            if (incident.note != null && incident.note!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(incident.note!, style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: 8),
            Text(
              _formatDate(incident.createdAt),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (incident.isResolved &&
                incident.resolution != null &&
                incident.resolution!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${l10n.incidentResolution}: ${incident.resolution}',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _kindLabel(AppLocalizations l10n, String kind) {
    switch (kind) {
      case 'breakdown':
        return l10n.incidentKindBreakdown;
      case 'accident':
        return l10n.incidentKindAccident;
      case 'goods_damaged':
        return l10n.incidentKindGoodsDamaged;
      case 'customer_unreachable':
        return l10n.incidentKindCustomerUnreachable;
      default:
        return l10n.incidentKindOther;
    }
  }

  String _formatDate(DateTime d) {
    final month = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    final hour = d.hour.toString().padLeft(2, '0');
    final minute = d.minute.toString().padLeft(2, '0');
    return '${d.year}-$month-$day $hour:$minute';
  }
}
