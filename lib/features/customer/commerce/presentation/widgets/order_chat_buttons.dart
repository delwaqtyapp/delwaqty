import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/features/admin/support_chat/data/order_chat_api.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/order_chat_text.dart';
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
            onPressed: () => _open(context, ref, delivery: false),
          );
          final driver = hasDriver
              ? OutlinedButton.icon(
                  key: const ValueKey('orderChatDriver'),
                  icon: const Icon(Icons.delivery_dining_outlined),
                  label: Text(l10n.orderChatWithDriver),
                  onPressed: () => _open(context, ref, delivery: true),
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

  Future<void> _open(
    BuildContext context,
    WidgetRef ref, {
    required bool delivery,
  }) async {
    final api = ref.read(orderChatApiProvider);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    try {
      var roomId = await api.open(order.id, delivery: delivery);
      // Closed chats come back empty: load the room for read-only viewing.
      roomId ??= await api.findRoom(order.id, delivery: delivery);
      if (roomId == null) throw const OrderChatException('ORDER_CHAT_CLOSED');
      await router.push('/support/room/$roomId');
    } catch (e) {
      // A refusal on a chat that already exists still deserves to be readable.
      if (extractOrderChatCode(e) == 'ORDER_CHAT_CLOSED') {
        try {
          final id = await api.findRoom(order.id, delivery: delivery);
          if (id != null) {
            await router.push('/support/room/$id');
            return;
          }
        } catch (_) {}
      }
      if (context.mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(orderChatErrorText(context, e))),
        );
      }
    }
  }
}
