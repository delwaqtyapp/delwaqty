import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The cart's floating pill above the bottom bar (Founder bar change,
/// 2026-12-17): the cart left the bottom bar when the bar became the
/// five approved destinations, so it lives here instead -- visible
/// whenever the cart holds items, one tap from the cart page, showing
/// the item count and the cart total. An empty cart renders nothing.
class CartFloatingPill extends ConsumerWidget {
  const CartFloatingPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final carts = ref.watch(activeCartsProvider);
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;

    final count = ref.watch(cartItemCountProvider);
    var total = 0.0;
    for (final cart in carts) {
      total += cart.total;
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: animation, child: child),
      ),
      child: carts.isEmpty
          ? const SizedBox.shrink(key: ValueKey('cart-pill-hidden'))
          : Semantics(
              key: const ValueKey('cart-floating-pill'),
              container: true,
              button: true,
              label: l10n.viewCart,
              child: Material(
                color: cs.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: 0.32),
                  ),
                ),
                elevation: 0,
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                  onTap: () => context.push('/market/cart'),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: AppSpacing.d48,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.d16,
                        vertical: AppSpacing.d8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.shopping_cart_rounded,
                            size: AppSpacing.d24,
                            color: cs.onPrimary,
                          ),
                          const SizedBox(width: AppSpacing.d8),
                          Text(
                            '$count • ${formatMoney(total)} '
                            '${l10n.currencySymbol}',
                            style: TextStyle(
                              fontSize: AppSpacing.d16,
                              fontWeight: FontWeight.w700,
                              color: cs.onPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
