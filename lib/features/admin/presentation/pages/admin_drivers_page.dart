import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/admin/domain/entities/admin_models.dart';
import 'package:delwaqty/features/admin/presentation/widgets/driver_document_review_dialog.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/driver_stats.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class AdminDriversPage extends ConsumerStatefulWidget {
  const AdminDriversPage({super.key});

  @override
  ConsumerState<AdminDriversPage> createState() => _AdminDriversPageState();
}

class _AdminDriversPageState extends ConsumerState<AdminDriversPage> {
  final _searchController = TextEditingController();
  // Page size, not a fixed cap: grows by 50 on every load-more tap and the
  // repository ranges [0, limit) server-side (F13).
  int _limit = 50;

  Future<void> _reviewDriver(String driverId) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final rows = await Supabase.instance.client
          .from('driver_documents')
          .select()
          .eq('driver_id', driverId)
          .order('created_at', ascending: false);
      if (!mounted) return;
      final approved = await showDialog<bool>(
        context: context,
        builder: (_) => DriverDocumentReviewDialog(
          documents: List<Map<String, dynamic>>.from(rows),
          loadDocument: (path) {
            if (path.contains('://'))
              throw StateError('Invalid private document path');
            return Supabase.instance.client.storage
                .from('driver-documents')
                .download(path);
          },
        ),
      );
      if (approved != true || !mounted) return;
      final ok = await ref
          .read(adminServiceProvider)
          .verifyDriver(driverId: driverId, isVerified: true);
      ref.invalidate(allDriversProvider(_currentQuery()));
      messenger.showTrackedSnackBar(
        SnackBar(
          content: Text(
            ok ? l10n.updatedSuccessfully : l10n.verificationDecisionFailed,
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, error))),
        );
      }
    }
  }

  // 718: per-captain money — earnings from get_driver_earnings_summary
  // (617, already country-admin capable) and debts from
  // get_driver_obligations_summary (718). No table reads: driver_earnings
  // RLS hides rows from everyone except the owner, so the admin must go
  // through the RPCs.
  Future<void> _showDriverFinances(String driverId, String name) async {
    await showDialog<void>(
      context: context,
      builder: (_) =>
          _DriverFinancesDialog(driverId: driverId, driverName: name),
    );
  }

  AdminDriversQuery _currentQuery() => AdminDriversQuery(
    search: ref.read(adminDriversSearchProvider).trim().isEmpty
        ? null
        : ref.read(adminDriversSearchProvider).trim(),
    limit: _limit,
  );

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final search = ref.watch(adminDriversSearchProvider);
    final driversAsync = ref.watch(
      allDriversProvider(
        AdminDriversQuery(
          search: search.trim().isEmpty ? null : search.trim(),
          limit: _limit,
        ),
      ),
    );
    // Stats are over the loaded page only: the full table is no longer
    // downloaded, so a global total cannot be derived here (F13).
    final drivers = driversAsync.asData?.value ?? const <DriverModel>[];
    final totalDrivers = drivers.length;
    final activeDrivers = drivers.where((d) => d.isActive).length;
    final pendingDrivers = drivers.where((d) => !d.isVerified).length;
    final ratedDrivers = drivers.where((d) => d.rating > 0).toList();
    final avgRating = ratedDrivers.isEmpty
        ? '--'
        : (ratedDrivers.map((d) => d.rating).reduce((a, b) => a + b) /
                  ratedDrivers.length)
              .toStringAsFixed(1);

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width < 1100
            ? const AdminMenuButton()
            : null,
        title: Text(l10n.driverManagement),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () =>
                ref.invalidate(allDriversProvider(_currentQuery())),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: GlassCard(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _StatItem(
                    label: l10n.total,
                    value: '$totalDrivers',
                    icon: Icons.people_outline_rounded,
                    color: cs.primary,
                    cs: cs,
                  ),
                  _StatItem(
                    label: l10n.active,
                    value: '$activeDrivers',
                    icon: Icons.check_circle_outline_rounded,
                    color: AppColors.successLight,
                    cs: cs,
                  ),
                  _StatItem(
                    label: l10n.pending,
                    value: '$pendingDrivers',
                    icon: Icons.pending_outlined,
                    color: AppColors.warningLight,
                    cs: cs,
                  ),
                  _StatItem(
                    label: l10n.rating,
                    value: avgRating,
                    icon: Icons.star_outline_rounded,
                    color: AppColors.brandGold,
                    cs: cs,
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: l10n.searchDrivers,
                prefixIcon: const Icon(Icons.search_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                filled: true,
                fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.3),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onChanged: (value) {
                setState(() => _limit = 50);
                ref.read(adminDriversSearchProvider.notifier).update(value);
              },
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: driversAsync.when(
              loading: () => const Center(child: AppLoaderCircular()),
              error: (e, _) => Center(
                child: PremiumEmptyState(
                  art: GenieKind.error,
                  icon: Icons.error_outline_rounded,
                  title: l10n.error,
                  message: l10n.errorLoading,
                  actionLabel: l10n.retry,
                  onAction: () =>
                      ref.invalidate(allDriversProvider(_currentQuery())),
                ),
              ),
              data: (drivers) {
                // Search already ran server-side; no client-side filter
                // over a downloaded table any more (F13).
                if (drivers.isEmpty) {
                  return PremiumEmptyState(
                    art: GenieKind.captainHub,
                    icon: Icons.person_off_outlined,
                    title: l10n.noAdminDriversFound,
                    message: l10n.noDriversMatch,
                  );
                }

                final hasMore = drivers.length >= _limit;
                return Column(
                  children: [
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: drivers.length,
                        itemBuilder: (context, index) {
                          final model = drivers[index];
                          // The tile still takes the legacy map shape;
                          // 'rejected' collapses to 'pending' here (F15,
                          // unchanged): DriverModel only carries isVerified.
                          final driver = <String, dynamic>{
                            'id': model.id,
                            'name': model.fullName,
                            'phone': model.phone ?? '',
                            'is_active': model.isActive,
                            'is_online': model.isAvailable,
                            'verification_status': model.isVerified
                                ? 'verified'
                                : 'pending',
                            'rating': model.rating,
                            'trips_count': model.totalTrips,
                            'vehicle': {
                              'model': model.vehicleType ?? '',
                              'plate': model.vehiclePlate ?? '',
                            },
                          };
                          return AnimatedFadeIn(
                            delay: Duration(milliseconds: index * 50),
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: AdminDriverGlassTile(
                                driver: driver,
                                cs: cs,
                                l10n: l10n,
                                onVerify: () =>
                                    _reviewDriver(driver['id'] as String),
                                onFinances: () => _showDriverFinances(
                                  model.id,
                                  model.fullName,
                                ),
                                onSuspend: () async {
                                  final l10n = AppLocalizations.of(context);
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  final confirmed = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: Text(l10n.areYouSure),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      content: Text(
                                        l10n.suspendDriverBody(
                                          driver['name'] as String? ?? '',
                                        ),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.of(ctx).pop(false),
                                          child: Text(l10n.cancel),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.of(ctx).pop(true),
                                          child: Text(l10n.suspend),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirmed != true || !context.mounted)
                                    return;

                                  final adminService = ref.read(
                                    adminServiceProvider,
                                  );
                                  final ok = await adminService
                                      .updateDriverOnlineStatus(
                                        driverId: driver['id'] as String,
                                        isActive: false,
                                      );
                                  ref.invalidate(
                                    allDriversProvider(_currentQuery()),
                                  );
                                  messenger.showTrackedSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ok
                                            ? l10n.updatedSuccessfully
                                            : l10n.somethingWentWrong,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (hasMore)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: FilledButton.tonalIcon(
                          onPressed: () => setState(() => _limit += 50),
                          icon: const Icon(Icons.expand_more_rounded),
                          label: Text(l10n.loadMore),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.cs,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(height: 4),
        Text(
          value,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class AdminDriverGlassTile extends StatelessWidget {
  const AdminDriverGlassTile({
    required this.driver,
    required this.cs,
    required this.l10n,
    required this.onVerify,
    required this.onSuspend,
    required this.onFinances,
  });

  final Map<String, dynamic> driver;
  final ColorScheme cs;
  final AppLocalizations l10n;
  final VoidCallback onVerify;
  final VoidCallback onSuspend;
  final VoidCallback onFinances;

  @override
  Widget build(BuildContext context) {
    final name = driver['name'] as String? ?? '';
    final phone = driver['phone'] as String? ?? '';
    final isActive = driver['is_active'] as bool? ?? false;
    final verificationStatus =
        driver['verification_status'] as String? ?? 'pending';
    final rating = (driver['rating'] as num?)?.toDouble() ?? 0.0;
    final tripsCount = (driver['trips_count'] as int?) ?? 0;
    final vehicle = driver['vehicle'] as Map<String, dynamic>?;
    final vehicleModel = vehicle?['model'] as String? ?? '';
    final vehiclePlate = vehicle?['plate'] as String? ?? '';

    Color statusColor;
    String statusLabel;
    switch (isActive ? verificationStatus : 'suspended') {
      case 'verified':
        statusColor = Colors.green;
        statusLabel = l10n.verified;
        break;
      case 'rejected':
        statusColor = Colors.red;
        statusLabel = l10n.rejected;
        break;
      case 'suspended':
        statusColor = Colors.red;
        statusLabel = l10n.suspended;
        break;
      default:
        statusColor = Colors.orange;
        statusLabel = l10n.pending;
    }

    return GlassCard(
      padding: const EdgeInsets.all(12),
      borderRadius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The header wraps: on narrow widths the status badge drops below
          // the name instead of squeezing it into single-word lines.
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : '?',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: statusColor,
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (phone.isNotEmpty)
                    Text(
                      phone,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: statusColor.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isActive) ...[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Colors.green,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      statusLabel,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Metric chips wrap onto extra lines instead of overflowing.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _DriverInfoChip(
                icon: Icons.star_rounded,
                label: rating.toStringAsFixed(1),
                color: Colors.amber,
              ),
              _DriverInfoChip(
                icon: Icons.route_rounded,
                label: '$tripsCount ${l10n.tripsLabel}',
                color: cs.primary,
              ),
              if (vehicleModel.isNotEmpty)
                _DriverInfoChip(
                  icon: Icons.directions_car_rounded,
                  label: vehicleModel,
                  color: cs.secondary,
                ),
            ],
          ),
          if (vehiclePlate.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '${l10n.plateLabel} $vehiclePlate',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: onFinances,
                icon: const Icon(Icons.wallet_rounded, size: 18),
                label: Text(l10n.earnings),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
              if (verificationStatus != 'verified')
                TextButton.icon(
                  onPressed: onVerify,
                  icon: const Icon(Icons.verified_rounded, size: 18),
                  label: Text(l10n.verify),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.green,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                ),
              if (isActive)
                TextButton.icon(
                  onPressed: onSuspend,
                  icon: const Icon(Icons.block_rounded, size: 18),
                  label: Text(l10n.suspend),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.red,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DriverInfoChip extends StatelessWidget {
  const _DriverInfoChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }
}

String _obligationKindLabel(AppLocalizations l10n, String kind) =>
    switch (kind) {
      'goods' => l10n.obligationGoods,
      'commission' => l10n.obligationCommission,
      'reversal' => l10n.obligationReversal,
      // kinds are CHECK-constrained to the three above; unreachable.
      _ => l10n.adjustment,
    };

String _shortDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 718: what one captain earned and owes, for the admin. Earnings come from
/// get_driver_earnings_summary (617, already country-admin capable); debts
/// from get_driver_obligations_summary (718). The admin issues the
/// settlement code here; the code itself is handed to the captain off-app,
/// so it is shown once in a dialog, not stored anywhere.
class _DriverFinancesDialog extends ConsumerWidget {
  const _DriverFinancesDialog({
    required this.driverId,
    required this.driverName,
  });

  final String driverId;
  final String driverName;

  Future<void> _issueCode(
    BuildContext context,
    WidgetRef ref,
    String obligationId,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final code = await ref
          .read(dispatchRepositoryProvider)
          .createSettlementCode(obligationId);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.settlementCode),
          content: Text(
            code,
            textAlign: TextAlign.center,
            style: Theme.of(ctx).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.ok),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(appErrorText(context, e))),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final earningsAsync = ref.watch(driverEarningsSummaryProvider(driverId));
    final obligationsAsync = ref.watch(
      driverObligationsSummaryProvider(driverId),
    );
    return AlertDialog(
      title: Text(driverName),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            earningsAsync.when(
              data: (s) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _FinancesRow(
                    label: l10n.driverTripNetEarnings,
                    value:
                        '${s.tripNet.toStringAsFixed(2)} ${l10n.currencySymbol}',
                  ),
                  _FinancesRow(
                    label: l10n.driverTotalEarnings,
                    value:
                        '${s.total.toStringAsFixed(2)} ${l10n.currencySymbol}',
                  ),
                ],
              ),
              loading: () => const SizedBox.shrink(),
              error: (e, _) => Text(appErrorText(context, e)),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.amountYouOwe,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            obligationsAsync.when(
              data: (o) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${o.openTotal.toStringAsFixed(2)} ${l10n.currencySymbol}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (o.earliestDueAt != null)
                    Text(
                      '${l10n.directDueDate}: ${_shortDate(o.earliestDueAt!)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ...o.obligations.map(
                    (ob) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _obligationKindLabel(l10n, ob.kind),
                                ),
                              ),
                              Text(
                                '${ob.kind == 'reversal' ? '-' : ''}${ob.amount.toStringAsFixed(2)} ${l10n.currencySymbol}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${ob.owedTo == 'merchant' ? l10n.owedToMerchant : l10n.owedToPlatform} · ${l10n.directDueDate} ${_shortDate(ob.dueAt)}',
                            style: theme.textTheme.bodySmall,
                          ),
                          if (ob.owedTo == 'platform' && ob.kind != 'reversal')
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: TextButton(
                                onPressed: () =>
                                    _issueCode(context, ref, ob.id),
                                child: Text(l10n.issueSettlementCode),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              loading: () => const SizedBox.shrink(),
              error: (e, _) => Text(appErrorText(context, e)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }
}

class _FinancesRow extends StatelessWidget {
  const _FinancesRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
