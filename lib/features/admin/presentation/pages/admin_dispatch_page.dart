import 'dart:async';

import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/admin/domain/entities/admin_models.dart';
import 'package:delwaqty/features/admin/member_management/presentation/member_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';

/// Admin dispatch (item 2): orders waiting for a captain, with a
/// captain picker that shows each online captain's last-known position
/// (ADM-010: the live-tracking path exists end-to-end — captain 45 s
/// heartbeat -> driver_update_location -> driver_locations — and the
/// picker reads it through memberDriverLocationProvider, never the
/// location_updates table the old live-tracking screen reads (R4-10).
/// Positions are missing only when no captain is online; that is an
/// operational fact, not a code gap, and the picker says so.)
///
/// Assign is a DIRECT assign (D-D1): the admin picks one captain and
/// the server assigns them via admin_assign_order_driver (714), which
/// mirrors accept_order (230) + merchant_dispatch_order_driver (335)
/// and admin_update_delivery_status (602) for permission + region
/// scope. No reassign in v1: an already-assigned order is refused
/// server-side with ALREADY_ASSIGNED. The assign is confirmed in a
/// dialog first (ADR-134: confirmation on irreversible actions).
final _undispatchedOrdersProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final adminService = ref.read(adminServiceProvider);
  return adminService.getUndispatchedOrders();
});

final _onlineCaptainsProvider = FutureProvider<List<DriverModel>>((ref) async {
  final adminService = ref.read(adminServiceProvider);
  return adminService.getActiveDrivers();
});

class AdminDispatchPage extends ConsumerStatefulWidget {
  const AdminDispatchPage({super.key});

  @override
  ConsumerState<AdminDispatchPage> createState() => _AdminDispatchPageState();
}

class _AdminDispatchPageState extends ConsumerState<AdminDispatchPage> {
  // Live data goes stale fast here (another admin may assign the same
  // order, a captain may go offline): re-fetch every 30 s while the
  // page is open, the same F2 pattern the live-tracking page uses.
  Timer? _refreshTimer;
  String? _assigningOrderId;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        ref.invalidate(_undispatchedOrdersProvider);
        ref.invalidate(_onlineCaptainsProvider);
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(_undispatchedOrdersProvider);
    ref.invalidate(_onlineCaptainsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ordersAsync = ref.watch(_undispatchedOrdersProvider);

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width < 1100
            ? const AdminMenuButton()
            : null,
        title: Text(l10n.dispatchTitle),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _refresh,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              0,
            ),
            child: Text(
              l10n.dispatchSubtitle,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          Expanded(
            child: ordersAsync.when(
              loading: () => ListView.builder(
                padding: const EdgeInsets.all(AppSpacing.lg),
                itemCount: 5,
                itemBuilder: (_, _) => const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: ShimmerCard(height: 100),
                ),
              ),
              error: (e, _) => Center(
                child: PremiumEmptyState(
                  art: GenieKind.error,
                  icon: Icons.error_outline_rounded,
                  title: l10n.error,
                  message: appErrorText(context, e),
                  actionLabel: l10n.retry,
                  onAction: _refresh,
                ),
              ),
              data: (orders) {
                if (orders.isEmpty) {
                  return Center(
                    child: PremiumEmptyState(
                      art: GenieKind.scooter,
                      icon: Icons.local_shipping_outlined,
                      title: l10n.dispatchTitle,
                      message: l10n.noUndispatchedOrders,
                      actionLabel: l10n.refresh,
                      onAction: _refresh,
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => _refresh(),
                  child: ListView.builder(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    itemCount: orders.length,
                    itemBuilder: (context, index) {
                      final order = orders[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AnimatedFadeIn(
                          child: _DispatchOrderCard(
                            order: order,
                            assigning:
                                _assigningOrderId == order['id'] as String?,
                            onAssign: () => _showCaptainPicker(context, order),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showCaptainPicker(
    BuildContext context,
    Map<String, dynamic> order,
  ) async {
    final l10n = AppLocalizations.of(context);
    final captainsAsync = await ref
        .read(_onlineCaptainsProvider.future)
        .catchError((_) => <DriverModel>[]);
    if (!context.mounted) return;
    final captains = captainsAsync.where((c) => c.isVerified).toList();
    await showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        if (captains.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: PremiumEmptyState(
              art: GenieKind.captainOffline,
              icon: Icons.local_shipping_outlined,
              title: l10n.chooseCaptain,
              message: l10n.noOnlineCaptains,
            ),
          );
        }
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.chooseCaptain,
                  style: Theme.of(sheetContext).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: captains.length,
                    itemBuilder: (itemContext, index) {
                      final captain = captains[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: GlassCard(
                          child: ListTile(
                            leading: const Icon(Icons.local_shipping_rounded),
                            title: Text(captain.fullName),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (captain.phone != null) Text(captain.phone!),
                                _CaptainLocation(
                                  userId: captain.userId,
                                  fallbackLat: captain.lastLocationLat,
                                  fallbackLng: captain.lastLocationLng,
                                ),
                              ],
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () {
                              // Pop the sheet first, then confirm with the
                              // page's context (the sheet's context is dead
                              // after the pop).
                              Navigator.of(sheetContext).pop();
                              _confirmAssign(context, order, captain);
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmAssign(
    BuildContext context,
    Map<String, dynamic> order,
    DriverModel captain,
  ) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.assignCaptain),
        content: Text(
          '${captain.fullName} · #${_shortId(order['id'] as String?)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.assignCaptain),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final orderId = order['id'] as String;
    setState(() => _assigningOrderId = orderId);
    final result = await ref
        .read(adminServiceProvider)
        .assignOrderDriver(orderId, captain.id);
    if (!mounted) return;
    setState(() => _assigningOrderId = null);
    if (result.ok) {
      _refresh();
      context.showAppSnackBar(l10n.dispatchAssigned);
    } else {
      context.showAppSnackBar(
        '${l10n.dispatchFailed} (${result.code})',
        isError: true,
      );
    }
  }
}

class _DispatchOrderCard extends StatelessWidget {
  const _DispatchOrderCard({
    required this.order,
    required this.assigning,
    required this.onAssign,
  });

  final Map<String, dynamic> order;
  final bool assigning;
  final VoidCallback onAssign;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final merchant =
        (order['merchants'] as Map<String, dynamic>?)?['name'] as String?;
    final customer =
        (order['users'] as Map<String, dynamic>?)?['full_name'] as String?;
    final total = (order['total_amount'] as num?)?.toDouble();
    final createdAt = DateTime.tryParse('${order['created_at'] ?? ''}');

    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    merchant ?? '#${_shortId(order['id'] as String?)}',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (total != null)
                  Text(
                    '${total.toStringAsFixed(2)} EGP',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: cs.primary,
                    ),
                  ),
              ],
            ),
            if (customer != null) ...[
              const SizedBox(height: 4),
              Text(customer, style: Theme.of(context).textTheme.bodyMedium),
            ],
            if (order['delivery_address'] is String) ...[
              const SizedBox(height: 4),
              Text(
                order['delivery_address'] as String,
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  '#${_shortId(order['id'] as String?)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (createdAt != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    _orderTime(createdAt),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const Spacer(),
                FilledButton(
                  onPressed: assigning ? null : onAssign,
                  child: assigning
                      ? AppLoader.small()
                      : Text(l10n.assignCaptain),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Last-known position for one captain, from driver_locations (the
/// captain heartbeat). Falls back to the drivers-row coordinates the
/// list query already carries; shows nothing when neither exists —
/// a captain who never sent a position has no position to show.
class _CaptainLocation extends ConsumerWidget {
  const _CaptainLocation({
    required this.userId,
    required this.fallbackLat,
    required this.fallbackLng,
  });

  final String userId;
  final double? fallbackLat;
  final double? fallbackLng;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locationAsync = ref.watch(memberDriverLocationProvider(userId));
    return locationAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) =>
          _positionLine(context, l10n, fallbackLat, fallbackLng, null),
      data: (row) {
        final lat = (row?['latitude'] as num?)?.toDouble() ?? fallbackLat;
        final lng = (row?['longitude'] as num?)?.toDouble() ?? fallbackLng;
        final updatedAt = row?['updated_at'] is String
            ? DateTime.tryParse(row!['updated_at'] as String)
            : null;
        return _positionLine(context, l10n, lat, lng, updatedAt);
      },
    );
  }

  Widget _positionLine(
    BuildContext context,
    AppLocalizations l10n,
    double? lat,
    double? lng,
    DateTime? updatedAt,
  ) {
    if (lat == null || lng == null) return const SizedBox.shrink();
    final seen = updatedAt == null ? '' : ' · ${_orderTime(updatedAt)}';
    return Text(
      '${l10n.lastKnownLocation}: ${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}$seen',
      style: Theme.of(context).textTheme.bodySmall,
    );
  }
}

String _shortId(String? id) {
  if (id == null || id.isEmpty) return '';
  return id.length > 8 ? id.substring(0, 8) : id;
}

String _orderTime(DateTime time) {
  final t = time.toLocal();
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}
