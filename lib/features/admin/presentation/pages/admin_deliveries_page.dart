import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_card.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/shared/widgets/edge_fade.dart';

final _adminDeliveriesProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String?>((
      ref,
      serviceType,
    ) async {
      final adminService = ref.read(adminServiceProvider);
      final deliveries = await adminService.getRecentDeliveries(
        serviceType: serviceType,
      );
      return deliveries
          .map(
            (d) => {
              'id': d.id,
              'service_type': d.serviceType,
              'status': d.status,
              'sender_name': d.senderName ?? '',
              'receiver_name': d.receiverName ?? '',
              'items_description': d.itemDescription ?? '',
              'created_at': d.createdAt.toIso8601String(),
            },
          )
          .toList();
    });

class AdminDeliveriesPage extends ConsumerStatefulWidget {
  const AdminDeliveriesPage({super.key});

  @override
  ConsumerState<AdminDeliveriesPage> createState() =>
      _AdminDeliveriesPageState();
}

class _AdminDeliveriesPageState extends ConsumerState<AdminDeliveriesPage> {
  String _serviceFilter = '';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final deliveriesAsync = ref.watch(
      _adminDeliveriesProvider(_serviceFilter.isEmpty ? null : _serviceFilter),
    );

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width < 1100
            ? const AdminMenuButton()
            : null,
        title: Text(l10n.deliveryManagement),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(
              _adminDeliveriesProvider(
                _serviceFilter.isEmpty ? null : _serviceFilter,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: PremiumCard(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: EdgeFade(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      _ServiceChip(
                        label: l10n.all,
                        selected: _serviceFilter.isEmpty,
                        onTap: () => setState(() => _serviceFilter = ''),
                        cs: cs,
                      ),
                      _ServiceChip(
                        label: l10n.food,
                        selected: _serviceFilter == 'food',
                        onTap: () => setState(() => _serviceFilter = 'food'),
                        cs: cs,
                      ),
                      _ServiceChip(
                        label: l10n.grocery,
                        selected: _serviceFilter == 'grocery',
                        onTap: () => setState(() => _serviceFilter = 'grocery'),
                        cs: cs,
                      ),
                      _ServiceChip(
                        label: l10n.parcel,
                        selected: _serviceFilter == 'parcel',
                        onTap: () => setState(() => _serviceFilter = 'parcel'),
                        cs: cs,
                      ),
                      _ServiceChip(
                        label: l10n.package,
                        selected: _serviceFilter == 'direct_delivery',
                        onTap: () =>
                            setState(() => _serviceFilter = 'direct_delivery'),
                        cs: cs,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: deliveriesAsync.when(
              loading: () => const Center(child: AppLoaderCircular()),
              error: (e, _) => Center(
                child: PremiumEmptyState(
                  art: GenieKind.error,
                  icon: Icons.error_outline_rounded,
                  title: l10n.error,
                  message: l10n.errorLoading,
                  actionLabel: l10n.retry,
                  onAction: () => ref.invalidate(
                    _adminDeliveriesProvider(
                      _serviceFilter.isEmpty ? null : _serviceFilter,
                    ),
                  ),
                ),
              ),
              data: (deliveries) {
                // Already filtered server-side by the provider (F10/F12).
                final filtered = deliveries;

                if (filtered.isEmpty) {
                  return PremiumEmptyState(
                    art: GenieKind.scooter,
                    icon: Icons.inventory_2_outlined,
                    title: l10n.noDeliveriesFound,
                    message: _serviceFilter.isEmpty
                        ? l10n.noDeliveriesCreated
                        : l10n.noDeliveriesSelectedType,
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final delivery = filtered[index];
                    return AnimatedFadeIn(
                      delay: Duration(milliseconds: index * 50),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _DeliveryGlassTile(
                          delivery: delivery,
                          cs: cs,
                          l10n: l10n,
                          onStatusChanged: (status) async {
                            // Every change through this path needs a reason
                            // (602): the dialog collects it and refuses an
                            // empty one; the server returns a coded refusal
                            // for anything it does not allow.
                            final reason = await showAdminDeliveryStatusDialog(
                              context,
                              l10n,
                              status,
                            );
                            if (reason == null) return;
                            if (!context.mounted) return;
                            final adminService = ref.read(adminServiceProvider);
                            final res = await adminService.updateDeliveryStatus(
                              delivery['id'] as String,
                              status,
                              reason: reason,
                            );
                            ref.invalidate(
                              _adminDeliveriesProvider(
                                _serviceFilter.isEmpty ? null : _serviceFilter,
                              ),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showTrackedSnackBar(
                              SnackBar(
                                content: Text(
                                  res.ok
                                      ? l10n.updatedSuccessfully
                                      : adminDeliveryStatusMessage(
                                          res.code,
                                          l10n,
                                        ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceChip extends StatelessWidget {
  const _ServiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.cs,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    colors: [
                      AppColors.brandPurple,
                      AppColors.brandPurple.withValues(alpha: 0.8),
                    ],
                  )
                : null,
            color: selected
                ? null
                : cs.surfaceContainerHighest.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? AppColors.brandPurple.withValues(alpha: 0.5)
                  : cs.outline.withValues(alpha: 0.1),
            ),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              color: selected ? Colors.white : cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _DeliveryGlassTile extends StatelessWidget {
  const _DeliveryGlassTile({
    required this.delivery,
    required this.cs,
    required this.l10n,
    required this.onStatusChanged,
  });

  final Map<String, dynamic> delivery;
  final ColorScheme cs;
  final AppLocalizations l10n;
  final Function(String) onStatusChanged;

  @override
  Widget build(BuildContext context) {
    final serviceType = delivery['service_type'] as String? ?? 'delivery';
    final status = delivery['status'] as String? ?? 'pending';
    final senderName =
        delivery['sender_name'] as String? ??
        delivery['sender']?['name'] as String? ??
        '';
    final receiverName =
        delivery['receiver_name'] as String? ??
        delivery['receiver']?['name'] as String? ??
        '';
    final items =
        delivery['items_description'] as String? ??
        delivery['description'] as String? ??
        '';
    final idShort = (delivery['id'] as String? ?? '').length > 8
        ? (delivery['id'] as String).substring(0, 8)
        : (delivery['id'] as String? ?? '');

    final statusColor = switch (status) {
      'searching' => const Color(0xFFFF9500),
      'matched' => const Color(0xFF007AFF),
      'arrived' => const Color(0xFF5AC8FA),
      'inTrip' => const Color(0xFF5856D6),
      'completed' => const Color(0xFF34C759),
      'cancelled' => const Color(0xFFFF3B30),
      _ => const Color(0xFF8E8E93),
    };

    final statusLabel = adminDeliveryStatusLabel(status, l10n);

    final icon = switch (serviceType) {
      'food' => Icons.restaurant_rounded,
      'grocery' => Icons.shopping_basket_rounded,
      'direct_delivery' => Icons.inventory_2_rounded,
      _ => Icons.local_shipping_rounded,
    };

    return PremiumCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: statusColor, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${l10n.deliveryNumber}$idShort',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      _serviceTypeLabel(l10n, serviceType),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: statusColor.withValues(alpha: 0.3)),
                ),
                child: Text(
                  statusLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.person_outline_rounded,
                size: 16,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${l10n.from}: $senderName',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(Icons.person_rounded, size: 16, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${l10n.to}: $receiverName',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.inventory_rounded,
                  size: 16,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    items,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          // Proof of delivery is only reachable once the ride is
          // completed (rides.status); delivery_status 'delivered' is the
          // synced display value of the same state.
          if (status == 'completed')
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(l10n.podTitle),
                  content: SingleChildScrollView(
                    child: DeliveryProofCard(
                      rideId: delivery['id'] as String,
                      admin: true,
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(l10n.close),
                    ),
                  ],
                ),
              ),
              child: Text(l10n.podTitle),
            ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              PopupMenuButton<String>(
                onSelected: onStatusChanged,
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: cs.primary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.swap_horiz_rounded,
                        size: 16,
                        color: cs.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        l10n.updateStatus,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                itemBuilder: (context) => [
                  for (final target in adminDeliveryActions(status))
                    PopupMenuItem(
                      value: target,
                      child: Text(
                        _deliveryActionLabel(target, l10n),
                        style: target == 'cancelled'
                            ? TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              )
                            : null,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _serviceTypeLabel(AppLocalizations l10n, String serviceType) {
  switch (serviceType) {
    case 'food':
      return l10n.food;
    case 'grocery':
      return l10n.grocery;
    case 'direct_delivery':
      return l10n.directDelivery;
    case 'delivery':
      return l10n.delivery;
    default:
      return serviceType.replaceAll('_', ' ');
  }
}

/// Delivery status vocabulary is `rides.status` (searching / matched /
/// arrived / inTrip / completed / cancelled) — NOT the `delivery_status`
/// enum the old menu used. `delivery_status` is synced from `rides.status`
/// by the DB trigger (inTrip -> in_transit, completed -> delivered).
@visibleForTesting
String adminDeliveryStatusLabel(String status, AppLocalizations l10n) =>
    switch (status) {
      'searching' => l10n.pending,
      'matched' => l10n.confirmed,
      'arrived' => l10n.arrived,
      'inTrip' => l10n.inTransit,
      'completed' => l10n.delivered,
      'cancelled' => l10n.cancelled,
      _ => status,
    };

/// Legal next states for a delivery, mirroring migration 602
/// (admin_update_delivery_status). Terminal deliveries offer none.
@visibleForTesting
List<String> adminDeliveryActions(String status) => switch (status) {
  'searching' => const ['matched', 'cancelled'],
  'matched' => const ['arrived', 'cancelled'],
  'arrived' => const ['inTrip', 'cancelled'],
  'inTrip' => const ['completed'],
  _ => const [],
};

String _deliveryActionLabel(String target, AppLocalizations l10n) =>
    switch (target) {
      'matched' => l10n.confirm,
      'arrived' => l10n.arrived,
      'inTrip' => l10n.markInTransit,
      'completed' => l10n.markDelivered,
      'cancelled' => l10n.cancel,
      _ => target,
    };

/// Localized text for an admin_update_delivery_status result code.
@visibleForTesting
String adminDeliveryStatusMessage(String code, AppLocalizations l10n) =>
    switch (code) {
      'UNAUTHENTICATED' => l10n.adminOrderMsgUnauthenticated,
      'NOT_FOUND' => l10n.adminOrderMsgNotFound,
      'FORBIDDEN' => l10n.adminOrderMsgForbidden,
      'INVALID_STATUS' => l10n.adminOrderMsgInvalidStatus,
      'TERMINAL_STATE' => l10n.adminOrderMsgTerminal,
      'INVALID_TRANSITION' => l10n.adminOrderMsgInvalidTransition,
      'DRIVER_REQUIRED' => l10n.adminOrderMsgDriverRequired,
      'MISSING_REASON' => l10n.adminOrderMsgReasonRequired,
      'LINKED_TO_ORDER' => l10n.adminDeliveryMsgLinkedToOrder,
      'NOT_A_DELIVERY' => l10n.adminDeliveryMsgNotDelivery,
      'PROOF_REQUIRED' => l10n.adminDeliveryMsgProofRequired,
      'PAYMENT_SETTLED' => l10n.adminDeliveryMsgPaymentSettled,
      'IN_CUSTODY' => l10n.adminDeliveryMsgInCustody,
      _ => l10n.somethingWentWrong,
    };

/// Ask for the reason behind a delivery status change, then confirm.
/// Every change through this path needs a non-empty reason (migration
/// 602 rejects the call without one), so the dialog returns the trimmed
/// reason, or null when the admin dismisses it. Terminal moves
/// (delivered / cancelled) cannot be undone, hence the extra warning.
@visibleForTesting
Future<String?> showAdminDeliveryStatusDialog(
  BuildContext context,
  AppLocalizations l10n,
  String status,
) {
  return showDialog<String>(
    context: context,
    builder: (_) => _DeliveryStatusDialog(status: status, l10n: l10n),
  );
}

/// Owns its reason controller so it is disposed with the dialog's own
/// state, after the exit animation, not right after the route pops.
class _DeliveryStatusDialog extends StatefulWidget {
  const _DeliveryStatusDialog({required this.status, required this.l10n});

  final String status;
  final AppLocalizations l10n;

  @override
  State<_DeliveryStatusDialog> createState() => _DeliveryStatusDialogState();
}

class _DeliveryStatusDialogState extends State<_DeliveryStatusDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    final status = widget.status;
    final reason = _controller.text.trim();
    return AlertDialog(
      title: Text(
        status == 'cancelled'
            ? l10n.adminDeliveryCancelTitle
            : _deliveryActionLabel(status, l10n),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (status == 'completed' || status == 'cancelled')
            Text(l10n.areYouSure),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            decoration: InputDecoration(
              labelText: l10n.reason,
              hintText: l10n.enterReason,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      // Same layout for every status: confirm on top, back below, both
      // full width, so it holds at any width or text scale.
      actions: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              onPressed: reason.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(reason),
              child: Text(
                status == 'cancelled'
                    ? l10n.adminDeliveryCancelTitle
                    : l10n.confirm,
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.back),
            ),
          ],
        ),
      ],
    );
  }
}
