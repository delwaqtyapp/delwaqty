import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/open_order_chat.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Whether the order chat entry is offered: not while pending (server says
/// ORDER_NOT_ACTIVE) and not for cancelled orders.
bool showMerchantChat(OrderStatus s) =>
    s != OrderStatus.pending && s != OrderStatus.cancelled;

/// Order page entry: chat with the store, and with the driver once one is
/// assigned. Closed chats open read-only (the room page shows the reason).
class OrderChatButtons extends ConsumerWidget {
  const OrderChatButtons({super.key, required this.order});
  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!showMerchantChat(order.status)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final ride = ref.watch(orderDeliveryRideProvider(order.id)).value;
    final hasDriver = ride != null && ride.driverId != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: LayoutBuilder(
        builder: (context, box) {
          // Large text or a narrow phone: stack the buttons so labels never
          // wrap inside a pill.
          final stacked =
              box.maxWidth < 360 ||
              MediaQuery.textScalerOf(context).scale(14) > 18;
          final store = OutlinedButton.icon(
            key: const ValueKey('orderChatStore'),
            icon: const Icon(Icons.storefront_outlined),
            label: Text(l10n.orderChatWithStore),
            onPressed: () =>
                openOrderChat(context, ref, order.id, delivery: false),
          );
          final driver = hasDriver
              ? OutlinedButton.icon(
                  key: const ValueKey('orderChatDriver'),
                  icon: const Icon(Icons.delivery_dining_outlined),
                  label: Text(l10n.orderChatWithDriver),
                  onPressed: () =>
                      openOrderChat(context, ref, order.id, delivery: true),
                )
              : null;
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                store,
                if (driver != null) ...[const SizedBox(height: 8), driver],
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: store),
              if (driver != null) ...[
                const SizedBox(width: 8),
                Expanded(child: driver),
              ],
            ],
          );
        },
      ),
    );
  }
}
