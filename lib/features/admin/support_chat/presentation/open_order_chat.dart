import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/features/admin/support_chat/data/order_chat_api.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/order_chat_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Opens an order chat room for the signed-in participant (customer,
/// merchant owner or assigned driver; the server decides). A chat that is
/// already closed opens read-only; refusals show the mapped copy.
Future<void> openOrderChat(
  BuildContext context,
  WidgetRef ref,
  String orderId, {
  required bool delivery,
}) async {
  final api = ref.read(orderChatApiProvider);
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  try {
    var roomId = await api.open(orderId, delivery: delivery);
    // 521 returns NULL for a chat that is already closed.
    roomId ??= await api.findRoom(orderId, delivery: delivery);
    if (roomId == null) throw const OrderChatException('ORDER_CHAT_CLOSED');
    await router.push('/support/room/$roomId');
  } catch (e) {
    if (extractOrderChatCode(e) == 'ORDER_CHAT_CLOSED') {
      try {
        final id = await api.findRoom(orderId, delivery: delivery);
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

/// Icon button for merchant/driver cards: "chat with the customer".
class OrderChatIconButton extends ConsumerWidget {
  const OrderChatIconButton({
    super.key,
    required this.orderId,
    required this.delivery,
  });
  final String orderId;
  final bool delivery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      tooltip: AppLocalizations.of(context).orderChatWithCustomer,
      icon: const Icon(Icons.forum_outlined, size: 20),
      onPressed: () => openOrderChat(context, ref, orderId, delivery: delivery),
    );
  }
}

/// Merchant's chat is offered once the order is past pending and not
/// cancelled (mirrors the server's ORDER_NOT_ACTIVE / cancelled rules).
bool showOrderChatForStatus(String status) =>
    status != 'pending' && status != 'cancelled';

/// The commerce order a delivery ride belongs to (rides.order_id); null for
/// plain courier deliveries, which have no order chat.
final rideOrderIdProvider = FutureProvider.autoDispose.family<String?, String>((
  ref,
  rideId,
) async {
  try {
    final row = await ref
        .watch(supabaseClientProvider)
        .from('rides')
        .select('order_id')
        .eq('id', rideId)
        .maybeSingle();
    return row?['order_id'] as String?;
  } catch (_) {
    return null;
  }
});

/// Driver-side chat entry once the ride is assigned.
bool showDriverChatForStatus(String rideStatus) =>
    const {'matched', 'arrived', 'inTrip', 'completed'}.contains(rideStatus);

class DriverOrderChatButton extends ConsumerWidget {
  const DriverOrderChatButton({
    super.key,
    required this.rideId,
    required this.rideStatus,
  });
  final String rideId;
  final String rideStatus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!showDriverChatForStatus(rideStatus)) return const SizedBox.shrink();
    final orderId = ref.watch(rideOrderIdProvider(rideId)).value;
    if (orderId == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: OutlinedButton.icon(
        key: const ValueKey('driverOrderChat'),
        icon: const Icon(Icons.forum_outlined),
        label: Text(AppLocalizations.of(context).orderChatWithCustomer),
        onPressed: () => openOrderChat(context, ref, orderId, delivery: true),
      ),
    );
  }
}
