import 'package:delwaqty/features/_shared/order_payments/merchant_order_payments_sheet.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/readable_fit_text.dart';

import 'dart:async';

import 'package:delwaqty/shared/widgets/delivery_handoff_button.dart';
import 'package:delwaqty/core/utils/rpc_result.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/my_commission_rate_provider.dart';
import 'package:delwaqty/features/provider/merchant/merchant_module.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/open_order_chat.dart';
import 'package:delwaqty/features/provider/merchant/domain/entities/merchant_order.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/services/realtime/realtime_channel_constants.dart';
import 'package:delwaqty/services/realtime/realtime_service.dart';

final _merchantIdProvider = providerMerchantIdProvider;

final _ordersFilterProvider = StateProvider<String?>((ref) => null);

final _ordersProvider = FutureProvider<List<MerchantOrder>>((ref) async {
  final repo = ref.watch(merchantDashboardRepositoryProvider);
  final merchantId = await ref.watch(_merchantIdProvider.future);
  final status = ref.watch(_ordersFilterProvider);
  return repo.getMerchantOrders(merchantId, status: status);
});

class MerchantOrdersPage extends ConsumerStatefulWidget {
  const MerchantOrdersPage({super.key});

  @override
  ConsumerState<MerchantOrdersPage> createState() => _MerchantOrdersPageState();
}

class _MerchantOrdersPageState extends ConsumerState<MerchantOrdersPage> {
  RealtimeService? _realtimeService;
  // Batch 16 #1: orders with a dispatch RPC in flight; the dispatch button
  // is disabled for these so one tap can never fire the RPC twice.
  final Set<String> _dispatchingIds = {};
  @override
  void initState() {
    super.initState();
    _subscribeRealtime();
  }

  Future<void> _subscribeRealtime() async {
    try {
      final merchantId = await ref.read(providerMerchantIdProvider.future);
      if (!mounted || merchantId.isEmpty) return;
      final realtime = ref.read(realtimeServiceProvider);
      _realtimeService = realtime;
      realtime.subscribe(
        channelName: RealtimeChannels.providerOrders,
        opts: [
          RealtimeChannelFilter(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'merchant_id',
              value: merchantId,
            ),
            callback: (_) => ref.invalidate(_ordersProvider),
          ),
        ],
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _realtimeService?.unsubscribe(RealtimeChannels.providerOrders);
    super.dispose();
  }

  /// 801: the shop cancels an order it already accepted. The reason is
  /// required here and on the server, and the server owns the rules: it
  /// allows confirmed / preparing / ready, refuses an order on its way to
  /// the customer, and refuses once a captain has accepted because that trip
  /// costs someone. Its code is shown as it is instead of a generic failure,
  /// so the shop knows whether to try another route or call support.
  Future<void> _cancelOrder(BuildContext context, String orderId) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Text(l10n.cancelOrder),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 300,
          maxLines: 2,
          decoration: InputDecoration(
            labelText: l10n.cancelOrderReason,
            hintText: l10n.cancelOrderReasonHint,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: Text(l10n.no),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(controller.text.trim()),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dlgCtx).colorScheme.error,
            ),
            child: Text(l10n.yes),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null) return;
    if (reason.isEmpty) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.cancelOrderReasonRequired)),
      );
      return;
    }
    messenger.hideCurrentSnackBar();
    try {
      await ref
          .read(merchantDashboardRepositoryProvider)
          .cancelOrder(orderId, reason);
      ref.invalidate(_ordersProvider);
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.updatedSuccessfully)),
      );
    } catch (e) {
      final msg = e.toString();
      final text = msg.contains('CAPTAIN_ASSIGNED')
          ? l10n.cancelOrderCaptainAssigned
          : msg.contains('OUT_FOR_DELIVERY')
          ? l10n.cancelOrderOutForDelivery
          : msg.contains('REASON_REQUIRED')
          ? l10n.cancelOrderReasonRequired
          : msg.contains('USE_REJECT')
          ? l10n.cancelOrderUseReject
          : l10n.somethingWentWrong;
      messenger.showTrackedSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ordersAsync = ref.watch(_ordersProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.orders),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(_ordersProvider),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildFilterChips(ref, l10n),
          Expanded(
            child: ordersAsync.when(
              loading: () => ListView.builder(
                padding: const EdgeInsets.all(16),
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
                  message: l10n.errorLoading,
                  actionLabel: l10n.retry,
                  onAction: () => ref.invalidate(_ordersProvider),
                ),
              ),
              data: (orders) {
                if (orders.isEmpty) {
                  return Center(
                    child: PremiumEmptyState(
                      art: GenieKind.scooter,
                      icon: Icons.receipt_long_rounded,
                      title: l10n.noOrdersFound,
                      message: l10n.noOrdersFoundHint,
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(_ordersProvider),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                    itemCount: orders.length,
                    itemBuilder: (context, index) {
                      final order = orders[index];
                      return AnimatedFadeIn(
                        delay: Duration(milliseconds: index * 50),
                        child: _OrderCard(
                          order: order,
                          dispatching: _dispatchingIds.contains(order.id),
                          onCancelOrder: () => _cancelOrder(context, order.id),
                          onDispatchDriver: () async {
                            if (_dispatchingIds.contains(order.id)) return;
                            final messenger = ScaffoldMessenger.of(context);
                            messenger.hideCurrentSnackBar();
                            setState(() => _dispatchingIds.add(order.id));
                            try {
                              final result = checkedRpcResult(
                                await Supabase.instance.client.rpc(
                                  'merchant_dispatch_order_driver',
                                  params: {'p_order_id': order.id},
                                ),
                                onFailure: Exception.new,
                              );
                              final dispatch = result['dispatch'];
                              final noDrivers =
                                  dispatch is Map &&
                                  dispatch['reason'] == 'no_drivers_available';
                              ref.invalidate(_ordersProvider);
                              messenger.showTrackedSnackBar(
                                SnackBar(
                                  content: Text(
                                    noDrivers
                                        ? l10n.noDriversFound
                                        : l10n.driverDispatchedSuccess,
                                  ),
                                ),
                              );
                            } catch (e) {
                              if (context.mounted) {
                                messenger.showTrackedSnackBar(
                                  SnackBar(
                                    content: Text(appErrorText(context, e)),
                                  ),
                                );
                              }
                            } finally {
                              if (mounted) {
                                setState(
                                  () => _dispatchingIds.remove(order.id),
                                );
                              }
                            }
                          },
                          onStatusChanged: (status) async {
                            final repo = ref.read(
                              merchantDashboardRepositoryProvider,
                            );
                            final messenger = ScaffoldMessenger.of(context);
                            messenger.hideCurrentSnackBar();
                            try {
                              await repo.updateOrderStatus(order.id, status);
                              ref.invalidate(_ordersProvider);
                              messenger.showTrackedSnackBar(
                                SnackBar(
                                  content: Text(l10n.updatedSuccessfully),
                                ),
                              );
                            } catch (e) {
                              if (context.mounted) {
                                messenger.showTrackedSnackBar(
                                  SnackBar(
                                    content: Text(appErrorText(context, e)),
                                  ),
                                );
                              }
                            }
                          },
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

  Widget _buildFilterChips(WidgetRef ref, AppLocalizations l10n) {
    final currentFilter = ref.watch(_ordersFilterProvider);
    final filters = <MapEntry<String?, String?>>[
      MapEntry(null, l10n.all),
      MapEntry('pending', l10n.pending),
      MapEntry('confirmed', l10n.confirmed),
      MapEntry('preparing', l10n.preparing),
      MapEntry('ready', l10n.ready),
      MapEntry('delivering', l10n.inTransit),
      MapEntry('delivered', l10n.delivered),
      MapEntry('cancelled', l10n.cancelled),
    ];

    return SizedBox(
      height: 56,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        scrollDirection: Axis.horizontal,
        itemCount: filters.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final filter = filters[index];
          final isSelected = currentFilter == filter.key;
          return FilterChip(
            label: Text(filter.value ?? ''),
            selected: isSelected,
            onSelected: (_) {
              ref.read(_ordersFilterProvider.notifier).state = filter.key;
            },
          );
        },
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.onStatusChanged,
    required this.onDispatchDriver,
    required this.onCancelOrder,
    this.dispatching = false,
  });

  final MerchantOrder order;
  final Function(String) onStatusChanged;
  final VoidCallback onDispatchDriver;

  /// 801: the shop's own cancel after it accepted the order. The page owns
  /// the reason dialog and the server call.
  final VoidCallback onCancelOrder;
  final bool dispatching;

  Future<void> _callCustomer(String phone) async {
    final cleaned = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (cleaned.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: cleaned);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _whatsappCustomer(String phone) async {
    var digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('01') && digits.length == 11) {
      digits = '2$digits';
    }
    if (digits.isEmpty) return;
    final uri = Uri.parse('https://wa.me/$digits');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    final statusColor = switch (order.status) {
      'delivered' => AppColors.successLight,
      'delivering' => AppColors.orderInTransit,
      'ready' => AppColors.orderReady,
      'preparing' => AppColors.infoLight,
      'confirmed' || 'accepted' => AppColors.orderConfirmed,
      'pending' => AppColors.warningLight,
      'cancelled' => AppColors.errorLight,
      _ => theme.colorScheme.onSurfaceVariant,
    };

    final statusLabel = switch (order.status) {
      'pending' => l10n.pending,
      'confirmed' || 'accepted' => l10n.accepted,
      'preparing' => l10n.preparing,
      'ready' => l10n.ready,
      'delivering' => l10n.startOrderDelivery,
      'delivered' => l10n.delivered,
      'cancelled' => l10n.cancelled,
      _ => l10n.pending,
    };

    final itemsSummary = order.items
        .map(
          (item) =>
              '${item.quantity}x ${item.productName}${item.modifiers.isNotEmpty ? ' (${item.modifiers.join(', ')})' : ''}',
        )
        .join(', ');
    final createdLocal = order.createdAt.toLocal();
    final age = DateTime.now().difference(createdLocal);
    final String relativeTime;
    if (age.inMinutes < 1) {
      relativeTime = l10n.sinceMinutesAgo('1');
    } else if (age.inHours < 1) {
      relativeTime = l10n.sinceMinutesAgo('${age.inMinutes}');
    } else if (age.inHours < 24) {
      relativeTime = l10n.sinceHoursAgo('${age.inHours}');
    } else if (age.inDays < 2) {
      relativeTime = l10n.yesterday;
    } else {
      relativeTime = DateFormat('yyyy-MM-dd HH:mm').format(createdLocal);
    }
    final deliveryAddress = order.deliveryAddress?.trim() ?? '';
    final notes = order.notes?.trim() ?? '';
    final customerPhone = order.customerPhone?.trim() ?? '';
    // Dispatch/handoff only before a driver is assigned; once a driver is
    // on the order the merchant no longer dispatches (batch 14 item B).
    final canDispatchDriver =
        order.driverId == null &&
        const {
          'confirmed',
          'accepted',
          'preparing',
          'ready',
        }.contains(order.status);

    final isPending = order.status == 'pending';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        elevation: isPending ? 2 : null,
        shadowColor: isPending
            ? AppColors.warningLight.withValues(alpha: 0.35)
            : null,
        shape: isPending
            ? RoundedRectangleBorder(
                borderRadius: AppSpacing.borderRadiusCard,
                side: const BorderSide(color: AppColors.warningLight, width: 2),
              )
            : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.customerName ??
                            (customerPhone.isNotEmpty
                                ? customerPhone
                                : l10n.customer),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        // Same short ref the customer sees on their
                        // confirmation screen (batch 14 item A).
                        '#${order.id.length > 6 ? order.id.substring(order.id.length - 6).toUpperCase() : order.id.toUpperCase()} · $relativeTime',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (customerPhone.isNotEmpty) ...[
                        IconButton(
                          tooltip: l10n.callCustomer,
                          icon: const Icon(Icons.phone_outlined, size: 20),
                          onPressed: () => _callCustomer(customerPhone),
                        ),
                        IconButton(
                          tooltip: l10n.whatsappCustomer,
                          icon: const Icon(Icons.chat_bubble_outline, size: 20),
                          onPressed: () => _whatsappCustomer(customerPhone),
                        ),
                      ],
                      // In-app order chat (521), after the call and WhatsApp icons so
                      // those keep their position.
                      if (showOrderChatForStatus(order.status))
                        OrderChatIconButton(orderId: order.id, delivery: false),
                      _ElapsedPill(
                        createdAt: order.createdAt,
                        pending: isPending,
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.1),
                          borderRadius: AppSpacing.borderRadiusMd,
                        ),
                        child: Text(
                          statusLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                itemsSummary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (deliveryAddress.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        '${l10n.orderDeliveryAddress}: $deliveryAddress',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (notes.isNotEmpty) ...[
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.notes_rounded,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        '${l10n.orderSpecialNotes}: $notes',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (order.hasLinkedDelivery &&
                  order.driverId != null &&
                  const {'ready', 'delivering'}.contains(order.status))
                DeliveryHandoffButton(orderId: order.id, pickup: true),
              if (canDispatchDriver) ...[
                // Batch 16 #2: a failed dispatch used to be invisible once
                // the snackbar faded. While the order waits in
                // PENDING_DISPATCH the card keeps an honest "still
                // searching" banner; the dispatch button doubles as retry.
                if (order.driverId == null &&
                    order.dispatchStatus == 'PENDING_DISPATCH') ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.warningLight.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      border: Border.all(
                        color: AppColors.warningLight.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.hourglass_top_rounded,
                          size: 16,
                          color: AppColors.warningLight,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.noDriversYetAutoRetry,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    onPressed: dispatching ? null : onDispatchDriver,
                    icon: dispatching
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.delivery_dining_rounded, size: 18),
                    label: Text(l10n.dispatchDeliveryDriver),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              // Amount on its own scaled line; the actions wrap on an
              // end-aligned row below so neither overflows the card.
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ReadableFitText(
                  '${l10n.currencySymbol} ${order.totalAmount.toStringAsFixed(2)}',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              if (order.status == 'delivered')
                OrderCommissionLines(orderId: order.id),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (order.status == 'pending') ...[
                    _ActionButton(
                      label: l10n.accept,
                      color: AppColors.successLight,
                      // The lifecycle is pending -> confirmed -> preparing
                      // -> ready -> delivering -> delivered. Jumping
                      // straight to 'preparing' skipped 'confirmed',
                      // which the DB CHECK allows and the filter chips
                      // expect.
                      onPressed: () => onStatusChanged('confirmed'),
                    ),
                    const SizedBox(width: 8),
                    _ActionButton(
                      label: l10n.reject,
                      color: theme.colorScheme.error,
                      outlined: true,
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (dlgCtx) => AlertDialog(
                            title: Text(l10n.cancelOrder),
                            content: Text(l10n.areYouSure),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(dlgCtx).pop(false),
                                child: Text(l10n.no),
                              ),
                              TextButton(
                                onPressed: () => Navigator.of(dlgCtx).pop(true),
                                style: TextButton.styleFrom(
                                  foregroundColor: Theme.of(dlgCtx)
                                      .colorScheme
                                      .error,
                                ),
                                child: Text(l10n.yes),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true) {
                          onStatusChanged('cancelled');
                        }
                      },
                    ),
                  ] else if (order.status == 'confirmed' ||
                      order.status == 'accepted') ...[
                    _ActionButton(
                      label: l10n.startPreparing,
                      color: AppColors.orderPreparing,
                      onPressed: () => onStatusChanged('preparing'),
                    ),
                  ] else if (order.status == 'preparing') ...[
                    _ActionButton(
                      label: l10n.markReady,
                      color: AppColors.orderReady,
                      onPressed: () => onStatusChanged('ready'),
                    ),
                  ] else if (order.status == 'ready' &&
                      order.driverId != null &&
                      !order.hasLinkedDelivery) ...[
                    // Batch 16 #3: out-for-delivery only exists once a
                    // driver is on the order; before that the card offers
                    // dispatch, not a phantom handoff. Mark Delivered
                    // belongs to the delivering state (item B).
                    _ActionButton(
                      label: l10n.startOrderDelivery,
                      color: AppColors.orderInTransit,
                      onPressed: () => onStatusChanged('delivering'),
                    ),
                  ] else if (order.status == 'delivering' &&
                      !order.hasLinkedDelivery) ...[
                    _ActionButton(
                      label: l10n.markDelivered,
                      color: AppColors.successLight,
                      onPressed: () => onStatusChanged('delivered'),
                    ),
                  ],
                  // 801: a shop that accepted an order and then cannot fill
                  // it needs a way out. The server allows confirmed,
                  // preparing and ready, refuses once a captain has accepted,
                  // and requires a reason.
                  if (order.status == 'confirmed' ||
                      order.status == 'accepted' ||
                      order.status == 'preparing' ||
                      order.status == 'ready')
                    _ActionButton(
                      label: l10n.cancelOrder,
                      color: theme.colorScheme.error,
                      outlined: true,
                      onPressed: onCancelOrder,
                    ),
                  if (order.status != 'cancelled')
                    _ActionButton(
                      label: l10n.opPaymentsButton,
                      color: theme.colorScheme.primary,
                      outlined: true,
                      onPressed: () => showMerchantOrderPaymentsSheet(
                        context,
                        orderId: order.id,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Goods, commission and net for a delivered order, from the settlement
/// record. Hidden until the order is settled or if the read is unavailable.
@visibleForTesting
class OrderCommissionLines extends ConsumerWidget {
  const OrderCommissionLines({required this.orderId});
  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(myOrderCommissionProvider(orderId)).asData?.value;
    if (c == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final sym = l10n.currencySymbol;
    Widget row(String label, String value, {bool bold = false}) => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: bold ? FontWeight.bold : null,
              ),
            ),
          ),
          // Isolate as LTR so a leading minus stays in front of the number
          // in RTL instead of jumping behind it.
          Text(
            '\u2066$value\u2069',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: bold ? FontWeight.bold : null,
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          row(l10n.merchantOrderGoods, '${c.gross.toStringAsFixed(2)} $sym'),
          row(
            l10n.merchantOrderCommission(formatRatePercent(c.rate)),
            '-${c.commission.toStringAsFixed(2)} $sym',
          ),
          row(
            l10n.merchantOrderNet,
            '${c.net.toStringAsFixed(2)} $sym',
            bold: true,
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.color,
    required this.onPressed,
    this.outlined = false,
  });

  final String label;
  final Color color;
  final VoidCallback onPressed;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final textStyle = AppTextStyles.labelMedium.copyWith(
      fontWeight: FontWeight.bold,
    );
    if (outlined) {
      return OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withValues(alpha: 0.5)),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const RoundedRectangleBorder(
            borderRadius: AppSpacing.borderRadiusMd,
          ),
        ),
        child: Text(label, style: textStyle),
      );
    }
    // Primary next-step: solid fill in the status color.
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusMd,
        ),
      ),
      child: Text(label, style: textStyle.copyWith(color: Colors.white)),
    );
  }
}

/// "منذ ٣ دقائق" style pill that re-ticks every 30 seconds; turns red once a
/// pending order is older than 2 minutes.
class _ElapsedPill extends StatefulWidget {
  const _ElapsedPill({required this.createdAt, required this.pending});

  final DateTime createdAt;
  final bool pending;

  @override
  State<_ElapsedPill> createState() => _ElapsedPillState();
}

class _ElapsedPillState extends State<_ElapsedPill> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final age = DateTime.now().difference(widget.createdAt);
    final minutes = age.inMinutes < 1 ? 1 : age.inMinutes;
    final late = widget.pending && age.inMinutes >= 2;
    final color = late
        ? AppColors.errorLight
        : theme.colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: AppSpacing.borderRadiusMd,
      ),
      child: Text(
        age.inHours >= 1
            ? l10n.sinceHoursAgo('${age.inHours}')
            : l10n.sinceMinutesAgo('$minutes'),
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
