import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_order_card.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/order_transfer_flow.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/readable_fit_text.dart';
import 'package:delwaqty/shared/widgets/delivery_handoff_button.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cancel_order_button.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_review_section.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/order_live_map_section.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/order_chat_buttons.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/refund_request_section.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/features/_shared/order_payments/customer_order_payments_card.dart';
import 'package:delwaqty/features/_shared/privacy/phone_share_prompt.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/driver_rating_bar.dart';

final _orderFutureProvider = FutureProvider.family<Order?, String>((
  ref,
  orderId,
) async {
  final repo = ref.watch(orderRepositoryProvider);
  return repo.getOrderById(orderId);
});

class OrderTrackingPage extends ConsumerStatefulWidget {
  const OrderTrackingPage({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<OrderTrackingPage> createState() => _OrderTrackingPageState();
}

class _OrderTrackingPageState extends ConsumerState<OrderTrackingPage>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final orderAsync = ref.watch(_orderFutureProvider(widget.orderId));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.orderTracking)),
      body: orderAsync.when(
        data: (order) {
          if (order == null) {
            return Center(child: Text(l10n.noData));
          }
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(_orderFutureProvider(widget.orderId));
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _TimelineSection(order: order, pulseAnimation: _pulseAnimation),
                const SizedBox(height: 24),
                _OrderDetailsCard(order: order),
                OrderTransferFlow(
                  orderId: order.id,
                  actor: DirectActor.customer,
                  revision: order.status,
                  legacy: CustomerOrderPaymentsCard(
                    orderId: order.id,
                    merchantId: order.merchantId,
                    closed: order.status == OrderStatus.cancelled,
                  ),
                ),
                RefundRequestSection(order: order),
                CancelOrderButton(
                  order: order,
                  onCancelled: () =>
                      ref.invalidate(_orderFutureProvider(widget.orderId)),
                ),
                if (order.status == OrderStatus.inTransit)
                  DeliveryHandoffButton(orderId: order.id, pickup: false),
                const SizedBox(height: 24),
                if (order.status == OrderStatus.inTransit)
                  PhoneSharePrompt(orderId: order.id),
                OrderLiveMapSection(orderId: order.id),
                OrderChatButtons(order: order),
                _EstimatedArrivalSection(order: order),
                // Cash handoff (migration 392): after the captain collected
                // the cash, the customer rates the delivery driver here.
                if (order.status == OrderStatus.delivered) ...[
                  const SizedBox(height: 24),
                  DriverRatingSection(orderId: order.id),
                  const SizedBox(height: 12),
                  MerchantReviewSection(
                    orderId: order.id,
                    merchantId: order.merchantId,
                  ),
                ],
                if (const {
                  OrderStatus.confirmed,
                  OrderStatus.preparing,
                  OrderStatus.ready,
                  OrderStatus.pickedUp,
                  OrderStatus.inTransit,
                }.contains(order.status))
                  OrderDriverStatusSection(order: order),
              ],
            ),
          );
        },
        loading: () => _buildSkeleton(context),
        error: (e, _) => Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const GenieArt(kind: GenieKind.error, size: 48, artSize: 67),
              const SizedBox(height: 16),
              Text(l10n.error),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: () {
                  ref.invalidate(_orderFutureProvider(widget.orderId));
                },
                child: Text(l10n.retry),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSkeleton(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: List.generate(
        4,
        (index) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Container(
            height: index == 0 ? 280.0 : 120.0,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimelineSection extends StatelessWidget {
  const _TimelineSection({required this.order, required this.pulseAnimation});

  final Order order;
  final Animation<double> pulseAnimation;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final steps = _buildSteps(l10n, order);
    final currentStatusIndex = _getCurrentStepIndex(order.status);

    return AnimatedFadeIn(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.orderTimeline,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              if (order.status == OrderStatus.cancelled)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.cancel_outlined,
                        color: colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          [
                                l10n.orderCancelled,
                                localizedCancelReason(
                                  l10n,
                                  order.cancellationReason,
                                ),
                              ]
                              .whereType<String>()
                              .where((e) => e.isNotEmpty)
                              .join(' - '),
                          style: textTheme.titleSmall?.copyWith(
                            color: colorScheme.onErrorContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ...List.generate(steps.length, (index) {
                  final step = steps[index];
                  final isCompleted = index < currentStatusIndex;
                  final isCurrent = index == currentStatusIndex;
                  final isPending = index > currentStatusIndex;
                  final isLast = index == steps.length - 1;

                  return _TimelineStep(
                    step: step,
                    isCompleted: isCompleted,
                    isCurrent: isCurrent,
                    isPending: isPending,
                    isLast: isLast,
                    colorScheme: colorScheme,
                    pulseAnimation: pulseAnimation,
                    textTheme: textTheme,
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  List<_TimelineStepData> _buildSteps(AppLocalizations l10n, Order order) {
    return [
      _TimelineStepData(
        title: l10n.orderConfirmed,
        icon: Icons.check_circle_outline,
        filledIcon: Icons.check_circle,
        timestamp: order.confirmedAt,
      ),
      _TimelineStepData(
        title: l10n.preparing,
        icon: Icons.restaurant_outlined,
        filledIcon: Icons.restaurant,
        timestamp: order.preparingAt,
      ),
      _TimelineStepData(
        title: l10n.ready,
        icon: Icons.done_outline,
        filledIcon: Icons.done_all,
        timestamp: order.readyAt,
      ),
      _TimelineStepData(
        title: l10n.outForDelivery,
        icon: Icons.local_shipping_outlined,
        filledIcon: Icons.local_shipping,
      ),
      _TimelineStepData(
        title: l10n.delivered,
        icon: Icons.home_outlined,
        filledIcon: Icons.home,
        timestamp: order.deliveredAt,
      ),
    ];
  }

  int _getCurrentStepIndex(OrderStatus status) {
    return switch (status) {
      OrderStatus.confirmed => 0,
      OrderStatus.preparing => 1,
      OrderStatus.ready => 2,
      OrderStatus.pickedUp => 3,
      OrderStatus.inTransit => 3,
      OrderStatus.delivered => 4,
      OrderStatus.pending => -1,
      OrderStatus.cancelled => -1,
    };
  }
}

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({
    required this.step,
    required this.isCompleted,
    required this.isCurrent,
    required this.isPending,
    required this.isLast,
    required this.colorScheme,
    required this.pulseAnimation,
    required this.textTheme,
  });

  final _TimelineStepData step;
  final bool isCompleted;
  final bool isCurrent;
  final bool isPending;
  final bool isLast;
  final ColorScheme colorScheme;
  final Animation<double> pulseAnimation;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final activeColor = colorScheme.primary;
    final pendingColor = colorScheme.outlineVariant;

    final circleColor = isCompleted
        ? activeColor
        : isCurrent
        ? activeColor
        : pendingColor;

    final iconColor = isCompleted || isCurrent
        ? colorScheme.onPrimary
        : pendingColor;

    final lineColor = isCompleted ? activeColor : pendingColor;

    final icon = isCompleted || isCurrent ? step.filledIcon : step.icon;

    Widget circle;
    if (isCurrent) {
      circle = AnimatedBuilder(
        animation: pulseAnimation,
        builder: (context, child) {
          return Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: circleColor.withValues(
                alpha: 0.2 + (pulseAnimation.value * 0.3),
              ),
              shape: BoxShape.circle,
            ),
            child: child,
          );
        },
        child: Icon(icon, size: 20, color: iconColor),
      );
    } else {
      circle = Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: circleColor, shape: BoxShape.circle),
        child: Icon(icon, size: 20, color: iconColor),
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              circle,
              if (!isLast)
                Expanded(child: Container(width: 2, color: lineColor)),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step.title,
                    style: textTheme.bodyLarge?.copyWith(
                      fontWeight: isCompleted || isCurrent
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: isPending
                          ? colorScheme.onSurface.withValues(alpha: 0.4)
                          : colorScheme.onSurface,
                    ),
                  ),
                  if (step.timestamp != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      _formatTimestamp(step.timestamp!),
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(DateTime dt) {
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}/${dt.month}/${dt.year} $hour:$minute';
  }
}

class _TimelineStepData {
  const _TimelineStepData({
    required this.title,
    required this.icon,
    required this.filledIcon,
    this.timestamp,
  });

  final String title;
  final IconData icon;
  final IconData filledIcon;
  final DateTime? timestamp;
}

class _OrderDetailsCard extends StatelessWidget {
  const _OrderDetailsCard({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AnimatedFadeIn(
      delay: const Duration(milliseconds: 100),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.orderDetails,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                order.merchantName,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.primary,
                ),
              ),
              const Divider(height: 32),
              ...order.items.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          '${item.quantity}x ${item.productName}',
                          style: textTheme.bodyMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        flex: 2,
                        child: ReadableFitText(
                          '${item.totalPrice.toStringAsFixed(2)} ${l10n.egp}',
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 32),
              _PriceRow(
                label: l10n.subtotal,
                value: '${order.subtotal.toStringAsFixed(2)} ${l10n.egp}',
                textTheme: textTheme,
              ),
              const SizedBox(height: 8),
              _PriceRow(
                label: l10n.deliveryFee,
                value: '${order.deliveryFee.toStringAsFixed(2)} ${l10n.egp}',
                textTheme: textTheme,
              ),
              if (order.discount > 0) ...[
                const SizedBox(height: 8),
                _PriceRow(
                  label: l10n.discount,
                  value: '-${order.discount.toStringAsFixed(2)} ${l10n.egp}',
                  textTheme: textTheme,
                ),
              ],
              const Divider(height: 24),
              _PriceRow(
                label: l10n.total,
                value: '${order.total.toStringAsFixed(2)} ${l10n.egp}',
                textTheme: textTheme,
                isBold: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({
    required this.label,
    required this.value,
    required this.textTheme,
    this.isBold = false,
  });

  final String label;
  final String value;
  final TextTheme textTheme;
  final bool isBold;

  @override
  Widget build(BuildContext context) {
    // Label keeps the flexible share; the value scales down on its own
    // bounded slot so the two never collide at large text scales.
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          flex: 2,
          child: ReadableFitText(
            value,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _EstimatedArrivalSection extends StatelessWidget {
  const _EstimatedArrivalSection({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final statusLabel = _statusLabel(l10n, order.status);
    final IconData statusIcon;
    final Color statusColor;
    switch (order.status) {
      case OrderStatus.delivered:
        statusIcon = Icons.check_circle_outline_rounded;
        statusColor = colorScheme.primary;
      case OrderStatus.cancelled:
        statusIcon = Icons.cancel_outlined;
        statusColor = colorScheme.error;
      case OrderStatus.pickedUp:
      case OrderStatus.inTransit:
        statusIcon = Icons.local_shipping_outlined;
        statusColor = colorScheme.primary;
      case OrderStatus.ready:
        statusIcon = Icons.done_all_rounded;
        statusColor = colorScheme.primary;
      case OrderStatus.confirmed:
      case OrderStatus.preparing:
        statusIcon = Icons.restaurant_outlined;
        statusColor = colorScheme.primary;
      case OrderStatus.pending:
        statusIcon = Icons.schedule_rounded;
        statusColor = colorScheme.onSurfaceVariant;
    }

    final GenieKind? genie = switch (order.status) {
      OrderStatus.delivered => GenieKind.orderDelivered,
      OrderStatus.pending || OrderStatus.confirmed => GenieKind.orderPlaced,
      OrderStatus.pickedUp || OrderStatus.inTransit => GenieKind.trackOnway,
      _ => null,
    };

    return AnimatedFadeIn(
      delay: const Duration(milliseconds: 200),
      child: Stack(
        children: [
          Card(
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                20,
                20,
                genie != null ? 96 : 20,
                20,
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(statusIcon, color: statusColor),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.orderStatus,
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          statusLabel,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: statusColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (genie != null)
            PositionedDirectional(
              top: 12,
              bottom: 12,
              end: 12,
              child: IgnorePointer(child: GenieArt(kind: genie, size: 64)),
            ),
        ],
      ),
    );
  }

  String _statusLabel(AppLocalizations l10n, OrderStatus status) {
    return switch (status) {
      OrderStatus.pending => l10n.pending,
      OrderStatus.confirmed => l10n.orderConfirmed,
      OrderStatus.preparing => l10n.preparing,
      OrderStatus.ready => l10n.ready,
      OrderStatus.pickedUp => l10n.outForDelivery,
      OrderStatus.inTransit => l10n.outForDelivery,
      OrderStatus.delivered => l10n.delivered,
      OrderStatus.cancelled => l10n.cancelled,
    };
  }
}

/// Driver card on the tracking page (R4-03). The old card was a static const
/// that always said "driver will be assigned soon", even while the live map
/// below it showed the captain moving towards the customer. The card now
/// reads the order's delivery ride: a known driver is shown by name with the
/// real state, and an in-transit/picked-up order never claims the driver is
/// "yet to be assigned" — the driver has the order by then.
class OrderDriverStatusSection extends ConsumerWidget {
  const OrderDriverStatusSection({super.key, required this.order});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final ride = ref
        .watch(orderDeliveryRideProvider(order.id))
        .maybeWhen(data: (ride) => ride, orElse: () => null);
    final driverName = ride?.driverName?.trim();
    final hasDriver = ride?.driverId != null;
    final onWay =
        order.status == OrderStatus.inTransit ||
        order.status == OrderStatus.pickedUp;
    final statusText = hasDriver
        ? (onWay ? l10n.driverOnWay : l10n.driverAssigned)
        : (onWay ? l10n.driverOnWay : l10n.driverAssignedPending);

    return AnimatedFadeIn(
      delay: const Duration(milliseconds: 300),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.local_shipping_outlined,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.deliveryStatus,
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          statusText,
                          style: textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (driverName != null && driverName.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(driverName, style: textTheme.bodyMedium),
                        ],
                      ],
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

/// Post-delivery driver rating (migration 392). The commerce order itself
/// carries no rating UI; the customer rates the actual linked delivery
/// driver — stars plus a written comment — once the delivery is completed.
/// Cash orders wait for the captain's "تم التحصيل" collection stamp.
class DriverRatingSection extends ConsumerStatefulWidget {
  const DriverRatingSection({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<DriverRatingSection> createState() =>
      _DriverRatingSectionState();
}

class _DriverRatingSectionState extends ConsumerState<DriverRatingSection> {
  int _rating = 0;
  bool _submitted = false;
  bool _submitting = false;
  final _commentController = TextEditingController();

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submit(String rideId, String driverId) async {
    if (_rating == 0 || _submitting) return;
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(deliveryRepositoryProvider)
          .rateDelivery(
            rideId,
            driverId,
            _rating,
            comment: _commentController.text.isEmpty
                ? null
                : _commentController.text,
          );
      if (mounted) setState(() => _submitted = true);
      messenger.showTrackedSnackBar(SnackBar(content: Text(l10n.success)));
    } catch (e) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(appErrorText(context, e))),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final rideAsync = ref.watch(orderDeliveryRideProvider(widget.orderId));
    return rideAsync.maybeWhen(
      data: (ride) {
        if (ride == null || !ride.isCompleted || ride.driverId == null) {
          return const SizedBox.shrink();
        }
        if (!ride.rateable) {
          // Cash order awaiting the captain's collection stamp.
          return AnimatedFadeIn(
            delay: const Duration(milliseconds: 200),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Icon(Icons.payments_outlined),
                    const SizedBox(width: 12),
                    Expanded(child: Text(l10n.rateDriverAfterCollection)),
                  ],
                ),
              ),
            ),
          );
        }
        if (_submitted) {
          return AnimatedFadeIn(
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(l10n.reviewSubmitted)),
                  ],
                ),
              ),
            ),
          );
        }
        return AnimatedFadeIn(
          delay: const Duration(milliseconds: 200),
          child: Card(
            key: const ValueKey('driverRatingCard'),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text(
                    l10n.rateDriverPrompt,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                if (ride.driverName != null && ride.driverName!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Text(
                      ride.driverName!,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                DriverRatingBar(
                  rating: _rating,
                  onRatingChanged: (r) => setState(() => _rating = r),
                  controller: _commentController,
                  onSubmit: () => _submit(ride.id, ride.driverId!),
                ),
              ],
            ),
          ),
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}
