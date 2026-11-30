import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Server codes raised by the order chat RPCs (migration 521).
const orderChatCodes = <String>[
  'ORDER_NOT_ACTIVE',
  'ORDER_CHAT_CLOSED',
  'DELIVERY_NOT_ASSIGNED',
  'ALREADY_CLOSED',
  'ALREADY_COMPLAINED',
  'INVALID_CATEGORY',
  'INVALID_RATING',
  'NOT_RATEABLE_YET',
  'FORBIDDEN',
  'NOT_FOUND',
];

/// An order chat refusal carrying the server code.
class OrderChatException implements Exception {
  const OrderChatException(this.code);
  final String code;
  @override
  String toString() => 'OrderChatException($code)';
}

/// Finds the 521 code in an error: our own exception, or a Postgrest error
/// whose message/details carries the raised code.
String? extractOrderChatCode(Object e) {
  if (e is OrderChatException) return e.code;
  final text = e is PostgrestException
      ? '${e.message} ${e.details ?? ''}'
      : '$e';
  for (final c in orderChatCodes) {
    if (text.contains(c)) return c;
  }
  // Raw messages from the chat RPCs and the closed-room trigger (521/520).
  if (text.contains('chat room is closed')) return 'ORDER_CHAT_CLOSED';
  if (text.contains('Not authorized')) return 'FORBIDDEN';
  if (text.contains('Room not found') ||
      text.contains('ORDER_CHAT_NOT_FOUND') ||
      text.contains('ORDER_NOT_FOUND')) {
    return 'NOT_FOUND';
  }
  return null;
}

/// The phone to dial in an order chat, from get_support_room_contact. Null
/// when the chat is closed (phone_hidden) or the server only had the support
/// number to offer (it substitutes it when the other person has none); order
/// chats must not fall back to support.
String? orderRoomPhone(Map<dynamic, dynamic>? contact) {
  if (contact == null || contact['phone_hidden'] == true) return null;
  final phone = (contact['other_phone'] as String?)?.trim() ?? '';
  if (phone.isEmpty) return null;
  final support = (contact['support_phone'] as String?)?.trim() ?? '';
  if (support.isNotEmpty && phone == support) return null;
  return phone;
}

/// Which RPC closes an order chat for this caller. Admins go through
/// close_support_chat (521 handles order rooms under admin scope);
/// order_chat_close only accepts the merchant owner / assigned driver.
/// Null = not an order room (legacy direct update).
String? orderChatCloseRpc({required bool isAdmin, required bool isOrderRoom}) {
  if (!isOrderRoom) return null;
  return isAdmin ? 'close_support_chat' : 'order_chat_close';
}

const orderChatComplaintCategories = <String>[
  'chat_conduct',
  'not_as_expected',
];

class OrderChatApi {
  OrderChatApi(this._client);
  final SupabaseClient _client;

  /// Opens (or returns) the order's chat room. Null means the chat is already
  /// closed; the caller then loads the closed room read-only.
  Future<String?> open(String orderId, {required bool delivery}) async {
    final res = await _client.rpc(
      delivery ? 'order_chat_open_delivery' : 'order_chat_open',
      params: {'p_order_id': orderId},
    );
    return res as String?;
  }

  /// The existing room for an order chat, even if closed (customer can read
  /// their own rooms). Null when none was ever created.
  Future<String?> findRoom(String orderId, {required bool delivery}) async {
    final rows = await _client
        .from('chat_rooms')
        .select('id')
        .eq('room_type', 'order')
        .eq('order_id', orderId)
        .eq('order_chat_kind', delivery ? 'delivery' : 'merchant')
        .limit(1);
    if (rows.isEmpty) return null;
    return rows.first['id'] as String?;
  }

  Future<void> close(String roomId) async {
    await _client.rpc(
      orderChatCloseRpc(isAdmin: false, isOrderRoom: true)!,
      params: {'p_room_id': roomId},
    );
  }

  /// Admin-panel close of an order room (admin scope, closed_by recorded).
  Future<void> closeAsAdmin(String roomId) async {
    await _client.rpc(
      orderChatCloseRpc(isAdmin: true, isOrderRoom: true)!,
      params: {'p_room_id': roomId},
    );
  }

  Future<void> rate(String roomId, int stars, {String? comment}) async {
    final res = await _client.rpc(
      'order_chat_rate',
      params: {'p_room_id': roomId, 'p_stars': stars, 'p_comment': comment},
    );
    if (res is Map && res['ok'] != true) {
      throw OrderChatException((res['reason'] as String?) ?? 'FORBIDDEN');
    }
  }

  Future<void> complain(
    String roomId,
    String category, {
    String? description,
  }) async {
    await _client.rpc(
      'order_chat_complain',
      params: {
        'p_room_id': roomId,
        'p_category': category,
        'p_description': description,
      },
    );
  }
}

final orderChatApiProvider = Provider<OrderChatApi>(
  (ref) => OrderChatApi(ref.watch(supabaseClientProvider)),
);

/// The dialable number for an order chat (null = hide the phone button).
/// Keyed by room and open state so it refreshes when the chat closes.
final orderRoomPhoneProvider = FutureProvider.autoDispose
    .family<String?, (String, bool)>((ref, key) async {
      if (!key.$2) return null;
      try {
        final res = await ref
            .watch(supabaseClientProvider)
            .rpc('get_support_room_contact', params: {'p_room_id': key.$1});
        return orderRoomPhone(res is Map ? res : null);
      } catch (_) {
        return null;
      }
    });
