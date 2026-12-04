import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/floating_glass_buttons.dart';
import 'package:delwaqty/shared/widgets/empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

final _cartFutureProvider = Provider<AsyncValue<List<Cart>>>((ref) {
  return ref.watch(cartProvider);
});

class CartPage extends ConsumerWidget {
  const CartPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A snackbar queued on an earlier page (e.g. add-to-cart) must never
    // overlay the checkout button; drop it as the cart opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
      }
    });
    final l10n = AppLocalizations.of(context);
    final colorScheme = context.colorScheme;
    final textTheme = context.textTheme;
    final cartAsync = ref.watch(_cartFutureProvider);

    final hasItems = (cartAsync.value ?? const <Cart>[]).any(
      (c) => c.items.isNotEmpty,
    );

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leadingWidth: 64,
        leading: const Padding(
          padding: EdgeInsetsDirectional.only(start: 12),
          child: Center(child: FloatingMenuCircleButton(size: 40)),
        ),
        title: Text(l10n.cart),
        actions: [
          if (hasItems)
            TextButton(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  barrierColor: kGlassBarrierColor,
                  builder: (dialogContext) => GlassDialog(
                    genieAsset: GenieKind.emptyCart.path,
                    title: Text(l10n.clearCartTitle),
                    content: Text(l10n.clearCartConfirm),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: Text(l10n.cancel),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        child: Text(l10n.clearCart),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) {
                  await ref.read(cartProvider.notifier).clear();
                }
              },
              child: Text(l10n.clearCart),
            ),
          const Padding(
            padding: EdgeInsetsDirectional.only(end: 12),
            child: Center(child: FloatingNotificationCircleButton(size: 40)),
          ),
        ],
      ),
      body: cartAsync.when(
        data: (carts) {
          final active = carts.where((c) => c.items.isNotEmpty).toList();
          if (active.isEmpty) {
            return EmptyState(
              art: GenieKind.emptyCart,
              icon: Icons.shopping_cart_outlined,
              title: l10n.emptyCart,
              message: l10n.emptyCartMessage,
              actionLabel: l10n.browseMerchants,
              onAction: () => context.push('/market'),
            );
          }

          final multi = active.length > 1;

          // Every store's minimum must be met before checkout; the server
          // enforces the same floor per order (create_order), this only
          // surfaces it earlier. One cart keeps the single-store message.
          String? shortfallText;
          for (final cart in active) {
            final minOrderAsync = ref.watch(
              cartMerchantMinOrderProvider(cart.merchantId),
            );
            final shortfall = minOrderShortfall(
              cart.subtotal,
              minOrderAsync.asData?.value,
            );
            if (shortfall != null) {
              final base = l10n.addMoreToReachMinOrder(
                shortfall.toStringAsFixed(0),
                l10n.egp,
              );
              shortfallText = multi ? '${cart.merchantName}: $base' : base;
              break;
            }
          }

          final subtotal = active.fold<double>(0, (sum, c) => sum + c.subtotal);
          final deliveryFee = active.fold<double>(
            0,
            (sum, c) => sum + c.deliveryFee,
          );
          final discount = active.fold<double>(0, (sum, c) => sum + c.discount);
          final total = active.fold<double>(0, (sum, c) => sum + c.total);

          // One flat list: per-store headers and subtotals wrap the same
          // item cards a single-store cart shows on its own.
          final children = <Widget>[];
          var fadeIndex = 0;
          for (final cart in active) {
            if (multi) {
              children.add(_StoreSectionHeader(cart: cart));
            }
            for (final item in cart.items) {
              children.add(
                AnimatedFadeIn(
                  delay: Duration(milliseconds: 80 * fadeIndex),
                  child: _CartItemCard(item: item),
                ),
              );
              fadeIndex++;
            }
            if (multi) {
              children.add(_StoreSubtotalRow(cart: cart));
            }
          }

          return Column(
            children: [
              // Loose + shrinkWrap: with few items the totals sit right under
              // the list instead of a screen of empty space (batch 7 item 6);
              // with many items the list still takes the room and scrolls.
              Flexible(
                fit: FlexFit.loose,
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  children: children,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  boxShadow: [
                    BoxShadow(
                      color: colorScheme.shadow.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      _SummaryRow(
                        label: l10n.subtotal,
                        value: '${subtotal.toStringAsFixed(0)} ${l10n.egp}',
                      ),
                      if (deliveryFee > 0)
                        _SummaryRow(
                          label: l10n.deliveryFee,
                          value:
                              '${deliveryFee.toStringAsFixed(0)} ${l10n.egp}',
                        ),
                      if (discount > 0)
                        _SummaryRow(
                          label: l10n.discount,
                          value: '-${discount.toStringAsFixed(0)} ${l10n.egp}',
                          color: colorScheme.primary,
                        ),
                      Divider(color: colorScheme.outlineVariant),
                      _SummaryRow(
                        label: l10n.total,
                        value: '${total.toStringAsFixed(0)} ${l10n.egp}',
                        isBold: true,
                      ),
                      if (multi) ...[
                        const SizedBox(height: 8),
                        // The +5 per extra store is computed by the server at
                        // checkout; the cart states it up front (672).
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer.withValues(
                              alpha: 0.35,
                            ),
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusLg,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.storefront_outlined,
                                size: 18,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  l10n.cartMultiStoreFeeNote,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (shortfallText != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.errorContainer.withValues(
                              alpha: 0.35,
                            ),
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusLg,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: 18,
                                color: colorScheme.error,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  shortfallText,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: shortfallText != null
                              ? null
                              : () => context.push('/market/checkout'),
                          child: Text(l10n.proceedToCheckout),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
        loading: () => Center(child: AppLoader.circular()),
        error: (e, _) => ErrorState(
          art: GenieKind.error,
          title: l10n.error,
          message: appErrorText(context, e),
          onRetry: () => ref.invalidate(cartProvider),
          retryLabel: l10n.retry,
        ),
      ),
    );
  }
}

/// The store name over its section of a multi-store cart (672). A
/// single-store cart shows no header, same as before.
class _StoreSectionHeader extends ConsumerWidget {
  const _StoreSectionHeader({required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = context.colorScheme;
    final textTheme = context.textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Row(
        children: [
          Icon(Icons.storefront, size: 18, color: colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              cart.merchantName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          // Clear just this store; the app-bar action still clears all.
          IconButton(
            tooltip: AppLocalizations.of(context).clearCart,
            icon: Icon(
              Icons.delete_outline,
              size: 20,
              color: colorScheme.error,
            ),
            onPressed: () async {
              await ref
                  .read(cartProvider.notifier)
                  .clear(merchantId: cart.merchantId);
            },
          ),
        ],
      ),
    );
  }
}

class _StoreSubtotalRow extends StatelessWidget {
  const _StoreSubtotalRow({required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = context.colorScheme;
    final textTheme = context.textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            l10n.subtotal,
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            '${cart.subtotal.toStringAsFixed(0)} ${l10n.egp}',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// One cart line: swipe to remove, +/- quantity. Identical for every store
/// section and for a single-store cart.
class _CartItemCard extends ConsumerWidget {
  const _CartItemCard({required this.item});

  final CartItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = context.colorScheme;
    final textTheme = context.textTheme;
    return Dismissible(
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 24),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: colorScheme.error,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(Icons.delete_outline, color: colorScheme.onError),
      ),
      onDismissed: (_) async {
        await ref.read(cartProvider.notifier).removeItem(item.id);
      },
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 0,
        color: colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.productName,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (item.variantName != null) ...[
                const SizedBox(height: 4),
                Text(
                  item.variantName!,
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Text(
                '${item.unitPrice.toStringAsFixed(0)} ${l10n.egp} ${l10n.each}',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _QuantityButton(
                    icon: Icons.remove_circle_outline,
                    tooltip: AppLocalizations.of(context).decrease,
                    onPressed: () async {
                      if (item.quantity <= 1) {
                        await ref
                            .read(cartProvider.notifier)
                            .removeItem(item.id);
                      } else {
                        await ref
                            .read(cartProvider.notifier)
                            .updateQuantity(
                              cartItemId: item.id,
                              quantity: item.quantity - 1,
                            );
                      }
                    },
                  ),
                  const SizedBox(width: 16),
                  Text(
                    '${item.quantity}',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 16),
                  _QuantityButton(
                    icon: Icons.add_circle_outline,
                    tooltip: AppLocalizations.of(context).increase,
                    onPressed: () async {
                      await ref
                          .read(cartProvider.notifier)
                          .updateQuantity(
                            cartItemId: item.id,
                            quantity: item.quantity + 1,
                          );
                    },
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

class _QuantityButton extends StatelessWidget {
  const _QuantityButton({
    required this.icon,
    required this.onPressed,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback onPressed;

  /// Required so the +/- controls stay readable to a screen reader.
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
      style: IconButton.styleFrom(foregroundColor: colorScheme.primary),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.color,
    this.isBold = false,
  });

  final String label;
  final String value;
  final Color? color;
  final bool isBold;

  @override
  Widget build(BuildContext context) {
    final textTheme = context.textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: textTheme.bodyMedium?.copyWith(
              color: color,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}
