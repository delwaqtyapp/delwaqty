import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Who may see a member's phone number during an order (migration 640).
///
/// Hidden by default. Two ways to share: the standing preference
/// (`users.share_phone_with_orders`) or a one-order grant written by the
/// "show your number to the captain?" prompt. The server applies the same
/// rule in get_support_room_contact, so a client that asks anyway gets NULL.
class PhoneSharingRepository {
  PhoneSharingRepository(this._client);

  final SupabaseClient _client;

  String? get _uid => _client.auth.currentUser?.id;

  Future<bool> shareDuringOrders() async {
    final uid = _uid;
    if (uid == null) return false;
    final row = await _client
        .from('users')
        .select('share_phone_with_orders')
        .eq('id', uid)
        .maybeSingle();
    return row?['share_phone_with_orders'] as bool? ?? false;
  }

  Future<void> setShareDuringOrders(bool value) async {
    final uid = _uid;
    if (uid == null) return;
    await _client
        .from('users')
        .update({'share_phone_with_orders': value})
        .eq('id', uid);
  }

  /// Whether this member already shared their number for this order.
  Future<bool> hasOrderGrant(String orderId) async {
    final uid = _uid;
    if (uid == null) return false;
    final rows = await _client
        .from('order_number_shares')
        .select('order_id')
        .eq('order_id', orderId)
        .eq('user_id', uid)
        .limit(1);
    return rows.isNotEmpty;
  }

  Future<void> grantForOrder(String orderId) async {
    final uid = _uid;
    if (uid == null) return;
    await _client
        .from('order_number_shares')
        .upsert({'order_id': orderId, 'user_id': uid});
  }
}

final phoneSharingRepositoryProvider = Provider<PhoneSharingRepository>(
  (ref) => PhoneSharingRepository(ref.watch(supabaseClientProvider)),
);

/// The member's standing preference. False while loading, which is the safe
/// direction: nothing is shared until the server says it is on.
final sharePhoneDuringOrdersProvider = FutureProvider<bool>(
  (ref) => ref.watch(phoneSharingRepositoryProvider).shareDuringOrders(),
);

/// Whether this member already shared their number for one order.
final orderNumberGrantProvider = FutureProvider.family<bool, String>(
  (ref, orderId) =>
      ref.watch(phoneSharingRepositoryProvider).hasOrderGrant(orderId),
);
