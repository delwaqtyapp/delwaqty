import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_review_section.dart'
    show isDuplicateReviewError;
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

const _dismissedKey = 'quick_rate_dismissed_orders';
const quickRateWindow = Duration(hours: 48);

/// The delivered order worth asking about: newest delivered order inside the
/// window that has no review yet and was not dismissed. Pure, so it is easy to
/// test. Cancelled and in-progress orders never qualify.
Order? pickUnratedOrder(
  List<Order> orders, {
  required Set<String> reviewedOrderIds,
  required Set<String> dismissedOrderIds,
  required DateTime now,
}) {
  Order? best;
  DateTime? bestAt;
  for (final o in orders) {
    if (o.status != OrderStatus.delivered) continue;
    if (reviewedOrderIds.contains(o.id) || dismissedOrderIds.contains(o.id)) {
      continue;
    }
    final at = o.deliveredAt ?? o.updatedAt ?? o.createdAt;
    if (now.difference(at) > quickRateWindow || at.isAfter(now)) continue;
    if (bestAt == null || at.isAfter(bestAt)) {
      best = o;
      bestAt = at;
    }
  }
  return best;
}

final unratedOrderProvider = FutureProvider.autoDispose<Order?>((ref) async {
  final auth = ref.watch(authStateProvider);
  if (auth is! AuthAuthenticated) return null;
  try {
    final orders = await ref
        .watch(orderRepositoryProvider)
        .getOrders(statuses: {OrderStatus.delivered}, limit: 5);
    if (orders.isEmpty) return null;
    final rows = await ref
        .watch(supabaseClientProvider)
        .from('reviews')
        .select('order_id')
        .inFilter('order_id', orders.map((o) => o.id).toList());
    final reviewed = rows
        .map((r) => r['order_id'] as String?)
        .whereType<String>()
        .toSet();
    final prefs = await SharedPreferences.getInstance();
    final dismissed = (prefs.getStringList(_dismissedKey) ?? const []).toSet();
    return pickUnratedOrder(
      orders,
      reviewedOrderIds: reviewed,
      dismissedOrderIds: dismissed,
      now: DateTime.now(),
    );
  } catch (_) {
    // A rating nudge must never surface an error to the customer.
    return null;
  }
});

Future<void> _dismiss(String orderId) async {
  final prefs = await SharedPreferences.getInstance();
  final list = prefs.getStringList(_dismissedKey) ?? <String>[];
  if (!list.contains(orderId)) list.add(orderId);
  // Keep the list short; only recent orders can qualify anyway.
  await prefs.setStringList(
    _dismissedKey,
    list.length > 50 ? list.sublist(list.length - 50) : list,
  );
}

/// Zero-size gate for the home page: once per delivered, unrated order, shows
/// a one-tap rating sheet (store stars, plus driver stars when the delivery
/// can be rated). Shown at most once per order, dismissible.
class QuickRatingGate extends ConsumerStatefulWidget {
  const QuickRatingGate({super.key});

  @override
  ConsumerState<QuickRatingGate> createState() => _QuickRatingGateState();
}

class _QuickRatingGateState extends ConsumerState<QuickRatingGate> {
  String? _handled;

  Future<void> _show(Order order) async {
    if (_handled == order.id) return;
    // Never stack over another modal or page; try again on the next rebuild.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _handled = order.id;
    // Mark as shown first: the sheet appears once even if it is swiped away.
    await _dismiss(order.id);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _QuickRatingSheet(order: order),
    );
    if (mounted) ref.invalidate(unratedOrderProvider);
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(unratedOrderProvider).value;
    if (order != null && _handled != order.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _show(order);
      });
    }
    return const SizedBox.shrink();
  }
}

class _QuickRatingSheet extends ConsumerStatefulWidget {
  const _QuickRatingSheet({required this.order});
  final Order order;

  @override
  ConsumerState<_QuickRatingSheet> createState() => _QuickRatingSheetState();
}

class _QuickRatingSheetState extends ConsumerState<_QuickRatingSheet> {
  int _store = 0;
  int _driver = 0;
  bool _busy = false;

  Future<void> _submit(String? rideId, String? driverId) async {
    if (_store < 1 || _busy) return;
    final auth = ref.read(authStateProvider);
    if (auth is! AuthAuthenticated) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final l10n = AppLocalizations.of(context);
    try {
      try {
        await ref
            .read(reviewRepositoryProvider)
            .submitReview(
              merchantId: widget.order.merchantId,
              userId: auth.user.id,
              orderId: widget.order.id,
              rating: _store.toDouble(),
            );
      } catch (e) {
        if (!isDuplicateReviewError(e)) rethrow;
      }
      if (_driver >= 1 && rideId != null && driverId != null) {
        try {
          await ref
              .read(deliveryRepositoryProvider)
              .rateDelivery(rideId, driverId, _driver);
        } catch (_) {
          // Store rating already saved; the driver card stays on the order page.
        }
      }
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.reviewSubmitted)),
      );
      if (nav.mounted) nav.pop();
    } catch (e) {
      if (mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final ride = ref.watch(orderDeliveryRideProvider(widget.order.id)).value;
    final canRateDriver =
        ride != null &&
        ride.isCompleted &&
        ride.driverId != null &&
        ride.rateable;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.quickRateTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.order.merchantName,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              _Stars(
                key: const ValueKey('quickRateStore'),
                value: _store,
                onChanged: (v) => setState(() => _store = v),
              ),
              if (canRateDriver) ...[
                const SizedBox(height: 16),
                Text(
                  l10n.rateDriverPrompt,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                _Stars(
                  key: const ValueKey('quickRateDriver'),
                  value: _driver,
                  onChanged: (v) => setState(() => _driver = v),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _store < 1 || _busy
                    ? null
                    : () => _submit(ride?.id, ride?.driverId),
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.submit),
              ),
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: Text(l10n.quickRateLater),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars({super.key, required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 1; i <= 5; i++)
          IconButton(
            iconSize: 38,
            tooltip: AppLocalizations.of(context).quickRateStarLabel(i),
            onPressed: () => onChanged(i),
            icon: Icon(
              i <= value ? Icons.star_rounded : Icons.star_outline_rounded,
              color: Colors.amber.shade700,
            ),
          ),
      ],
    );
  }
}
