import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/orders/presentation/providers/active_orders_provider.dart';
import 'package:delwaqty/services/realtime/realtime_channel_constants.dart';
import 'package:delwaqty/services/realtime/realtime_service.dart';

/// Keeps [activeOrdersProvider] live for the signed-in customer.
///
/// `public.orders` is already in the supabase_realtime publication (baseline
/// 25437) and its RLS policy "Users can view own orders" is `user_id =
/// auth.uid()`, so a filter on that column is both permitted and narrow. Every
/// change to one of the customer's orders re-reads the live list, which is
/// what makes the orders dot mean something without a refresh.
///
/// A dot that only updated when the page was pulled would be worse than no
/// dot: it would sit there after the order was delivered.
class ActiveOrdersWatch extends ConsumerStatefulWidget {
  const ActiveOrdersWatch({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<ActiveOrdersWatch> createState() => _ActiveOrdersWatchState();
}

class _ActiveOrdersWatchState extends ConsumerState<ActiveOrdersWatch> {
  RealtimeService? _realtime;
  String? _userId;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authStateProvider);
    if (auth is AuthAuthenticated) _subscribe(auth.user.id);
  }

  void _subscribe(String userId) {
    _userId = userId;
    final realtime = ref.read(realtimeServiceProvider);
    _realtime = realtime;
    realtime.subscribe(
      channelName: RealtimeChannels.customerOrders,
      opts: [
        RealtimeChannelFilter(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'orders',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (_) => ref.invalidate(activeOrdersProvider),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _realtime?.unsubscribe(RealtimeChannels.customerOrders);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Signing in after the shell is up attaches the listener then; signing
    // out drops it, so a guest never holds a channel on someone's orders.
    ref.listen(authStateProvider, (previous, next) {
      if (next is AuthAuthenticated && next.user.id != _userId) {
        _subscribe(next.user.id);
      } else if (next is! AuthAuthenticated && _userId != null) {
        _realtime?.unsubscribe(RealtimeChannels.customerOrders);
        _userId = null;
        ref.invalidate(activeOrdersProvider);
      }
    });
    return widget.child;
  }
}
