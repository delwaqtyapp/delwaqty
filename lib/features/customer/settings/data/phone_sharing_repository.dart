import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/services/supabase/supabase_service.dart';

/// A person's per-order answer to the "show your number?" prompt.
enum OrderShareChoice { share, decline }

/// Who may see a member's phone number during an order (migration 640).
///
/// Hidden by default. Two ways to share: the standing preference
/// (`users.share_phone_with_orders`) or a one-order row in
/// `order_number_shares`. That row also records a decline, so the prompt does
/// not come back on every visit. The server applies the same rule in
/// get_support_room_contact, so a client that asks anyway gets NULL.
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
    if (uid == null) throw StateError('not signed in');
    await _client
        .from('users')
        .update({'share_phone_with_orders': value})
        .eq('id', uid);
  }

  /// This member's answer for one order: 'share', 'decline', or null when
  /// they have not been asked yet.
  Future<String?> orderChoice(String orderId) async {
    final uid = _uid;
    if (uid == null) return null;
    final row = await _client
        .from('order_number_shares')
        .select('decision')
        .eq('order_id', orderId)
        .eq('user_id', uid)
        .maybeSingle();
    return row?['decision'] as String?;
  }

  Future<void> setOrderChoice(String orderId, OrderShareChoice choice) async {
    final uid = _uid;
    if (uid == null) throw StateError('not signed in');
    await _client.from('order_number_shares').upsert({
      'order_id': orderId,
      'user_id': uid,
      'decision': choice.name,
      'decided_at': DateTime.now().toUtc().toIso8601String(),
    });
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

/// This member's answer for one order (see [PhoneSharingRepository.orderChoice]).
final orderShareChoiceProvider = FutureProvider.family<String?, String>(
  (ref, orderId) =>
      ref.watch(phoneSharingRepositoryProvider).orderChoice(orderId),
);
