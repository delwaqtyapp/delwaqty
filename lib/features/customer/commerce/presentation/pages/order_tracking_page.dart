import 'dart:async';

import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/utils/bidi_text.dart' show isolateLtr;
import 'package:url_launcher/url_launcher.dart';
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
import 'package:delwaqty/features/customer/delivery/data/datasources/remote/delivery_trip_tracking_source.dart';
import 'package:delwaqty/features/customer/ride/domain/entities/ride.dart';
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

/// The captain section shows from confirmation until delivery, including
/// pickedUp: the captain has the order then, so hiding him at exactly that
/// step left the customer with no captain while the food was on its way.
bool orderTrackingShowsDriver(OrderStatus status) => const {
  OrderStatus.confirmed,
  OrderStatus.preparing,
  OrderStatus.ready,
  OrderStatus.pickedUp,
  OrderStatus.inTransit,
}.contains(status);

/// The dropoff handoff code and the phone-share offer show once the
/// captain has the order: pickedUp as well as inTransit. Gating both on
/// inTransit alone hid the recipient code (and the number-sharing choice)
/// for the whole pickedUp step, even though the server already allows the
/// dropoff code while the ride is matched/arrived/inTrip and the captain
/// side offers number sharing for every live order.
bool orderTrackingShowsHandoffAndPhoneShare(OrderStatus status) =>
    status == OrderStatus.pickedUp || status == OrderStatus.inTransit;

/// Headline label per status. pickedUp and inTransit must read
/// differently: the captain collecting the order and the order being on
/// its way to the customer are two moments, and one shared label made
/// the second look like nothing had happened (#1534).
String orderTrackingStatusLabel(AppLocalizations l10n, OrderStatus status) {
  return switch (status) {
    OrderStatus.pending => l10n.pending,
    OrderStatus.confirmed => l10n.orderConfirmed,
    OrderStatus.preparing => l10n.preparing,
    OrderStatus.ready => l10n.ready,
    OrderStatus.pickedUp => l10n.captainPickedUpOrder,
    OrderStatus.inTransit => l10n.onTheWayToYou,
    OrderStatus.delivered => l10n.delivered,
    OrderStatus.cancelled => l10n.cancelled,
  };
}

/// When the out-for-delivery step happened. The orders row the customer
/// reads carries no picked-up stamp; the server stamps the linked ride's
/// started_at and picked_up_at in the same update when the captain takes
/// the order, and started_at is already in the columns this page selects,
/// so it is the pickup time shown on the timeline. Null before pickup (or
/// with no linked ride) keeps the step unstamped rather than inventing one.
DateTime? orderTrackingOutForDeliveryTimestamp(
  OrderStatus status,
  DateTime? rideStartedAt,
) => switch (status) {
  OrderStatus.pickedUp ||
  OrderStatus.inTransit ||
  OrderStatus.delivered => rideStartedAt,
  _ => null,
};

/// Timeline stamps are read from TIMESTAMPTZ columns, so Dart hands them
/// over as UTC values, while the customer reads the timeline in device
/// time. Convert to local before formatting, or Cairo sees every step two
/// hours behind and the date flips near midnight.
String orderTrackingFormatTimestamp(DateTime dt) {
  final local = dt.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.day}/${local.month}/${local.year} $hour:$minute';
}

/// Live refresh runs while the order can still change; delivered and
/// cancelled are terminal, so polling them would only burn battery/data.
bool orderTrackingNeedsLiveRefresh(OrderStatus? status) =>
    status != OrderStatus.delivered && status != OrderStatus.cancelled;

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
  Timer? _liveRefreshTimer;
  OrderStatus? _lastStatus;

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
    // The order fetch is one-shot; without this the screen only changed on
    // pull-to-refresh, so a status change by merchant/captain never showed
    // while the customer watched. Poll while the order is non-terminal.
    _liveRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted || !orderTrackingNeedsLiveRefresh(_lastStatus)) return;
      ref.invalidate(_orderFutureProvider(widget.orderId));
    });
  }

  @override
  void dispose() {
    _liveRefreshTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final orderAsync = ref.watch(_orderFutureProvider(widget.orderId));
    _lastStatus = orderAsync.asData?.value?.status ?? _lastStatus;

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
              padding: const EdgeInsets.all(AppSpacing.d16),
              children: [
                // Glanceable first: big status + ETA, captain, code, map.
                _EstimatedArrivalSection(order: order),
                const SizedBox(height: AppSpacing.d16),
                if (orderTrackingShowsDriver(order.status)) ...[
                  _DriverSection(orderId: order.id),
                  const SizedBox(height: AppSpacing.d16),
                ],
                if (orderTrackingShowsHandoffAndPhoneShare(order.status)) ...[
                  DeliveryHandoffButton(orderId: order.id, pickup: false),
                  const SizedBox(height: AppSpacing.d16),
                ],
                OrderLiveMapSection(orderId: order.id),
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
                const SizedBox(height: 24),
                if (orderTrackingShowsHandoffAndPhoneShare(order.status))
                  PhoneSharePrompt(orderId: order.id),
                OrderChatButtons(order: order),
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

class _TimelineSection extends ConsumerWidget {
  const _TimelineSection({required this.order, required this.pulseAnimation});

  final Order order;
  final Animation<double> pulseAnimation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final linked = ref.watch(orderDeliveryRideProvider(order.id)).value;
    final ride = linked == null
        ? null
        : ref.watch(deliveryTripStreamProvider(linked.id)).value;
    final steps = _buildSteps(l10n, order, ride?.startedAt);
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

  List<_TimelineStepData> _buildSteps(
    AppLocalizations l10n,
    Order order,
    DateTime? rideStartedAt,
  ) {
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
        timestamp: orderTrackingOutForDeliveryTimestamp(
          order.status,
          rideStartedAt,
        ),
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

  String _formatTimestamp(DateTime dt) => orderTrackingFormatTimestamp(dt);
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
                          atomic: true,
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
            atomic: true,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _EstimatedArrivalSection extends ConsumerWidget {
  const _EstimatedArrivalSection({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    // The live ride's real ETA; 30-40 is only the fallback when no ride
    // is linked yet or it carries no estimate (null or zero). Shown only
    // while the order is still on its way.
    final linked = ref.watch(orderDeliveryRideProvider(order.id)).value;
    final ride = linked == null
        ? null
        : ref.watch(deliveryTripStreamProvider(linked.id)).value;
    final etaMinutes = ride?.estimatedMinutes;
    final etaLabel = etaMinutes != null && etaMinutes > 0
        ? l10n.estimatedDeliveryTime('$etaMinutes')
        : l10n.estimatedDeliveryTime('30-40');

    final statusLabel = orderTrackingStatusLabel(l10n, order.status);
    final IconData statusIcon;
    switch (order.status) {
      case OrderStatus.delivered:
        statusIcon = Icons.check_circle_outline_rounded;
      case OrderStatus.cancelled:
        statusIcon = Icons.cancel_outlined;
      case OrderStatus.pickedUp:
      case OrderStatus.inTransit:
        statusIcon = Icons.local_shipping_outlined;
      case OrderStatus.ready:
        statusIcon = Icons.done_all_rounded;
      case OrderStatus.confirmed:
      case OrderStatus.preparing:
        statusIcon = Icons.restaurant_outlined;
      case OrderStatus.pending:
        statusIcon = Icons.schedule_rounded;
    }

    final GenieKind? genie = switch (order.status) {
      OrderStatus.delivered => GenieKind.orderDelivered,
      OrderStatus.pending || OrderStatus.confirmed => GenieKind.orderPlaced,
      OrderStatus.pickedUp || OrderStatus.inTransit => GenieKind.trackOnway,
      _ => null,
    };

    final showEta =
        order.status != OrderStatus.delivered &&
        order.status != OrderStatus.cancelled;

    return AnimatedFadeIn(
      delay: const Duration(milliseconds: 200),
      child: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppColors.brandViolet,
                  AppColors.brandPurple,
                  AppColors.brandPurpleDeep,
                ],
              ),
              borderRadius: AppSpacing.borderRadiusCard,
            ),
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                AppSpacing.d20,
                AppSpacing.d20,
                genie != null ? AppSpacing.d96 : AppSpacing.d20,
                AppSpacing.d20,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: AppSpacing.d48,
                        height: AppSpacing.d48,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceContainerLowestLight
                              .withValues(alpha: 0.2),
                          borderRadius: AppSpacing.borderRadiusLg,
                        ),
                        child: Icon(
                          statusIcon,
                          color: AppColors.surfaceContainerLowestLight,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.d16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.orderStatus,
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.surfaceContainerLowestLight
                                    .withValues(alpha: 0.8),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.d4),
                            Text(
                              statusLabel,
                              style: AppTextStyles.titleLarge.copyWith(
                                color: AppColors.surfaceContainerLowestLight,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (showEta) ...[
                    const SizedBox(height: AppSpacing.d16),
                    Row(
                      children: [
                        const Icon(
                          Icons.timer_outlined,
                          color: AppColors.surfaceContainerLowestLight,
                        ),
                        const SizedBox(width: AppSpacing.d12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.deliveryTime,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.surfaceContainerLowestLight
                                      .withValues(alpha: 0.8),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.d4),
                              Text(
                                etaLabel,
                                style: AppTextStyles.headlineSmall.copyWith(
                                  color: AppColors.surfaceContainerLowestLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (genie != null)
            PositionedDirectional(
              top: AppSpacing.d12,
              bottom: AppSpacing.d12,
              end: AppSpacing.d12,
              child: IgnorePointer(child: GenieArt(kind: genie, size: 64)),
            ),
        ],
      ),
    );
  }

}

/// Captain card: real name, photo, vehicle and call button from the live
/// delivery ride linked to this order (same providers as the live map).
/// Nothing is hardcoded — no name, rating or photo is invented here. While
/// no captain is assigned yet, it keeps the previous "assigned soon" state.
/// The whole card disappears once the trip ends (Abqar 02:13 EET, name and
/// photo included — the rule is not half-applied).
class _DriverSection extends ConsumerWidget {
  const _DriverSection({required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;

    final linked = ref.watch(orderDeliveryRideProvider(orderId)).value;
    final ride = linked == null
        ? null
        : ref.watch(deliveryTripStreamProvider(linked.id)).value;

    // One snapshot for ALL driver data: the live trip. The linked row is
    // only the lookup key (order -> trip id); its driver fields must not
    // mix with the trip's, or the card can claim a driver from one
    // snapshot while showing another snapshot's photo, phone or vehicle
    // (or none at all). Before the trip's first event the card keeps the
    // "assigned soon" state.
    //
    // And the two snapshots must AGREE on who the captain is. The trip
    // poll can still hold a previous assignment after the lookup already
    // reports no driver (or a different driver after a reassignment):
    // showing that snapshot's photo, vehicle and call button would let
    // the customer call the WRONG person. When they disagree the card
    // withholds the captain and keeps "assigned soon" instead.
    final linkedDriverId = linked?.driverId;
    final tripDriverId = ride?.driverId;
    final hasDriver = linkedDriverId != null && linkedDriverId == tripDriverId;
    final driverName = ride?.driverName;
    // The whole card disappears once the trip ends: name and photo go
    // with the vehicle and the call button (Abqar 02:13 EET, completed
    // 02:39 — the rule is not half-applied). Same terminal-ride
    // condition as the map's driver card (shouldShowLiveMap).
    final tripEnded = ride?.status.isTerminal ?? false;
    if (tripEnded) return const SizedBox.shrink();
    final vehicleLabel = ride == null
        ? ''
        : [
            ride.vehicleType,
            ride.vehicleColor,
            ride.vehiclePlate,
          ].where((e) => e != null && e.isNotEmpty).join(' · ');

    return AnimatedFadeIn(
      delay: const Duration(milliseconds: 300),
      child: Card(
        shape: const RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusCard,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.d20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.yourDriver,
                style: AppTextStyles.bodySmall.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: AppSpacing.d12),
              if (!hasDriver)
                Row(
                  children: [
                    Container(
                      width: AppSpacing.d48,
                      height: AppSpacing.d48,
                      decoration: BoxDecoration(
                        color: AppColors.brandLavender,
                        borderRadius: AppSpacing.borderRadiusLg,
                      ),
                      child: const Icon(
                        Icons.local_shipping_outlined,
                        color: AppColors.brandPurple,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.d16),
                    Expanded(
                      child: Text(
                        l10n.driverAssignedPending,
                        style: AppTextStyles.bodyLarge.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    CircleAvatar(
                      radius: AppSpacing.d28,
                      backgroundColor: AppColors.brandLavender,
                      backgroundImage: ride?.driverPhoto != null
                          ? NetworkImage(ride!.driverPhoto!)
                          : null,
                      onBackgroundImageError: ride?.driverPhoto != null
                          ? (_, _) {}
                          : null,
                      child: ride?.driverPhoto == null
                          ? const Icon(
                              Icons.person_rounded,
                              color: AppColors.brandPurple,
                            )
                          : null,
                    ),
                    const SizedBox(width: AppSpacing.d16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            driverName?.isNotEmpty == true
                                ? isolateLtr(driverName!)
                                : l10n.driver,
                            style: AppTextStyles.titleMedium.copyWith(
                              color: colorScheme.onSurface,
                            ),
                          ),
                          if (vehicleLabel.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.d4),
                            Text(
                              vehicleLabel,
                              style: AppTextStyles.bodySmall.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (ride?.driverPhone != null &&
                        ride!.driverPhone!.isNotEmpty)
                      FilledButton.icon(
                        onPressed: () async {
                          final uri = Uri.parse('tel:${ride.driverPhone!}');
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(uri);
                          }
                        },
                        icon: const Icon(Icons.phone_rounded),
                        label: Text(l10n.callDriver),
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
