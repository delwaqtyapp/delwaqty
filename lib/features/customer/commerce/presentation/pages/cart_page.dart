import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/cart_line_total.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/floating_glass_buttons.dart';
import 'package:delwaqty/shared/widgets/empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/utils/money_format.dart';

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
        title: Text(
          l10n.cart,
          style: AppTextStyles.titleLarge.copyWith(
            color: colorScheme.onSurface,
          ),
        ),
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
              child: Text(l10n.clearCart, style: AppTextStyles.labelLarge),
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
                formatMoney(shortfall),
                l10n.egp,
              );
              shortfallText = multi ? '${cart.merchantName}: $base' : base;
              break;
            }
          }

          // The merchant's real delivery time (merchants.delivery_time_min),
          // from the first store's merchant; 30-40 stays the fallback when
          // the merchant sets none (null or zero). One row for the whole
          // summary, not one per store.
          final deliveryMinutes = ref
              .watch(
                cartMerchantDeliveryMinutesProvider(active.first.merchantId),
              )
              .asData
              ?.value;
          final deliveryTimeValue =
              deliveryMinutes != null && deliveryMinutes > 0
              ? '$deliveryMinutes ${l10n.minutesShort}'
              : '30-40 ${l10n.minutesShort}';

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

          final canCheckout = shortfallText == null;

          // Everything under the app bar scrolls, the totals block included: it
          // is the last thing in the list, not a sibling of it. As a sibling it
          // took its height out of the body first, so at 3x text the totals were
          // taller than the body, the list collapsed to zero, and the confirm
          // button was laid out below the bottom edge with no way to reach it.
          // Last in the flow, the button is where a customer expects to pay and
          // the page scrolls to it.
          return ListView(
            // The insets are the ones the page has always had: the list pads the
            // top, each row carries the horizontal padding, and the totals keep
            // the one-step-wider inset they had as a sibling.
            padding: const EdgeInsets.only(top: AppSpacing.d16),
            children: [
              for (final child in children)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.d20,
                  ),
                  child: child,
                ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.d16,
                  ),
                  child: Column(
                    children: [
                      _SummaryRow(
                        label: l10n.subtotal,
                        value: '${formatMoney(subtotal)} ${l10n.egp}',
                      ),
                      if (deliveryFee > 0)
                        _SummaryRow(
                          label: l10n.deliveryFee,
                          value: '${formatMoney(deliveryFee)} ${l10n.egp}',
                        ),
                      // One delivery time everywhere: the merchant's real
                      // time, 30-40 only when the merchant sets none.
                      _SummaryRow(
                        label: l10n.deliveryTime,
                        value: deliveryTimeValue,
                      ),
                      if (discount > 0)
                        _SummaryRow(
                          label: l10n.discount,
                          value: '-${formatMoney(discount)} ${l10n.egp}',
                          color: colorScheme.primary,
                        ),
                      Divider(color: colorScheme.outlineVariant),
                      _SummaryRow(
                        label: l10n.total,
                        value: '${formatMoney(total)} ${l10n.egp}',
                        isBold: true,
                      ),
                      if (multi) ...[
                        const SizedBox(height: AppSpacing.sm),
                        // The +5 per extra store is computed by the server at
                        // checkout; the cart states it up front (672).
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          decoration: BoxDecoration(
                            color: _noteTint(colorScheme),
                            borderRadius: AppSpacing.borderRadiusLg,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.storefront_outlined,
                                size: AppSpacing.d20,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  l10n.cartMultiStoreFeeNote,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (shortfallText != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.errorContainer.withValues(
                              alpha: 0.35,
                            ),
                            borderRadius: AppSpacing.borderRadiusLg,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: AppSpacing.d20,
                                color: colorScheme.error,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  shortfallText,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      Opacity(
                        opacity: canCheckout ? 1 : 0.45,
                        child: Container(
                          width: double.infinity,
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: AlignmentDirectional.centerStart,
                              end: AlignmentDirectional.centerEnd,
                              colors: [
                                AppColors.brandViolet,
                                AppColors.brandPurple,
                                AppColors.brandPurpleDeep,
                              ],
                            ),
                            borderRadius: AppSpacing.borderRadiusButton,
                          ),
                          child: FilledButton(
                            onPressed: canCheckout
                                ? () => context.push('/market/checkout')
                                : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              foregroundColor:
                                  AppColors.surfaceContainerLowestLight,
                              disabledForegroundColor: AppColors
                                  .surfaceContainerLowestLight
                                  .withValues(alpha: 0.7),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.xl,
                                vertical: AppSpacing.md,
                              ),
                              shape: const RoundedRectangleBorder(
                                borderRadius: AppSpacing.borderRadiusButton,
                                side: BorderSide(color: Colors.white24),
                              ),
                            ),
                            child: Text(
                              l10n.proceedToCheckout,
                              style: AppTextStyles.titleMedium.copyWith(
                                color: AppColors.surfaceContainerLowestLight,
                              ),
                            ),
                          ),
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

/// Calm lavender tint for the multi-store note: lavender glass in light
/// mode, a soft plum tint in dark mode.
Color _noteTint(ColorScheme colorScheme) {
  if (colorScheme.brightness == Brightness.light) {
    return AppColors.brandLavender.withValues(alpha: 0.6);
  }
  return AppColors.brandPurpleDeep.withValues(alpha: 0.25);
}

/// The store name over its section of a multi-store cart (672). A
/// single-store cart shows no header, same as before.
class _StoreSectionHeader extends ConsumerWidget {
  const _StoreSectionHeader({required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = context.colorScheme;
    final isLight = colorScheme.brightness == Brightness.light;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm, top: AppSpacing.xs),
      child: Row(
        children: [
          Container(
            width: AppSpacing.d32,
            height: AppSpacing.d32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isLight
                  ? AppColors.brandLavender
                  : AppColors.brandPurpleDeep.withValues(alpha: 0.4),
            ),
            child: Icon(
              Icons.storefront,
              size: AppSpacing.d20,
              color: isLight
                  ? AppColors.brandPurpleDeep
                  : AppColors.brandLavender,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              cart.merchantName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.titleMedium.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
          ),
          // Clear just this store; the app-bar action still clears all.
          IconButton(
            tooltip: AppLocalizations.of(context).clearCart,
            icon: Icon(
              Icons.delete_outline,
              size: AppSpacing.d20,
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
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md, top: AppSpacing.d0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            l10n.subtotal,
            style: AppTextStyles.bodySmall.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            '${formatMoney(cart.subtotal)} ${l10n.egp}',
            style: AppTextStyles.bodySmall.copyWith(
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
    // The line total comes from the one shared rule, so the cart and the
    // checkout summary cannot disagree about what a line costs.
    final lineTotal = cartLineTotal(item);
    // Walk defect D3: without an explicit boundary the whole card merged
    // into one semantics node - the quantity buttons lost their own
    // actionable nodes and the line was never announced as a line. The
    // card is now one labelled container (name, unit price, quantity,
    // line total) with the +/- controls as separate button nodes inside.
    final lineLabel = [
      item.productName,
      if (item.variantName != null) item.variantName!,
      '${formatMoney(item.unitPrice)} ${l10n.egp} ${l10n.each}',
      '${l10n.quantity} ${item.quantity}',
      '${l10n.total} ${formatMoney(lineTotal)} ${l10n.egp}',
    ].join(', ');
    return Dismissible(
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: AppSpacing.xl),
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        decoration: BoxDecoration(
          color: colorScheme.error,
          borderRadius: AppSpacing.borderRadiusCard,
        ),
        child: Icon(Icons.delete_outline, color: colorScheme.onError),
      ),
      onDismissed: (_) async {
        await ref.read(cartProvider.notifier).removeItem(item.id);
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        padding: const EdgeInsets.all(AppSpacing.d20),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow.withValues(alpha: 0.7),
          borderRadius: AppSpacing.borderRadiusCard,
          border: Border.all(
            color: colorScheme.outline.withValues(alpha: 0.12),
          ),
        ),
        child: Semantics(
          container: true,
          label: lineLabel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Text(
                  item.productName,
                  style: AppTextStyles.titleMedium.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              if (item.variantName != null) ...[
                const SizedBox(height: AppSpacing.xs),
                ExcludeSemantics(
                  child: Text(
                    item.variantName!,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.xs),
              ExcludeSemantics(
                child: Text(
                  '${formatMoney(item.unitPrice)} ${l10n.egp} ${l10n.each}',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _QuantityAndTotal(
                quantity: item.quantity,
                totalLabel: '${formatMoney(lineTotal)} ${l10n.egp}',
                totalColor: colorScheme.primary,
                decreaseTooltip: l10n.decrease,
                increaseTooltip: l10n.increase,
                onDecrease: () async {
                  if (item.quantity <= 1) {
                    await ref.read(cartProvider.notifier).removeItem(item.id);
                  } else {
                    await ref
                        .read(cartProvider.notifier)
                        .updateQuantity(
                          cartItemId: item.id,
                          quantity: item.quantity - 1,
                        );
                  }
                },
                onIncrease: () async {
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
    final isLight = colorScheme.brightness == Brightness.light;
    final background = isLight
        ? AppColors.brandLavender
        : AppColors.brandPurpleDeep.withValues(alpha: 0.45);
    final foreground = isLight
        ? AppColors.brandPurpleDeep
        : AppColors.brandLavender;
    // Own semantics boundary: inside the cart line's labelled container
    // the control must stay a separate actionable button node, not merge
    // into the line's label.
    return Semantics(
      container: true,
      button: true,
      label: tooltip,
      onTap: onPressed,
      child: ExcludeSemantics(
        child: Tooltip(
          message: tooltip,
          child: Material(
            color: background,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: AppSpacing.d40,
                height: AppSpacing.d40,
                child: Icon(icon, size: AppSpacing.d20, color: foreground),
              ),
            ),
          ),
        ),
      ),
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
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style:
                  (isBold
                          ? AppTextStyles.titleMedium
                          : AppTextStyles.bodyMedium)
                      .copyWith(color: colorScheme.onSurface),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            value,
            style: (isBold ? AppTextStyles.price : AppTextStyles.bodyMedium)
                .copyWith(color: color ?? colorScheme.onSurface),
          ),
        ],
      ),
    );
  }
}

/// The quantity controls and the line total.
///
/// They share one line while they fit, and the total drops to its own line when
/// the text scale makes one line impossible: at 320dp and 3x the controls and
/// the figure need 304 points of the 238 the card gives them, and the row
/// overflowed by 65. The figure is the one thing on the row that has to stay
/// whole and legible, so the layout gives way, not the amount - the same rule
/// the supply receipt card follows at the same threshold.
class _QuantityAndTotal extends StatelessWidget {
  const _QuantityAndTotal({
    required this.quantity,
    required this.totalLabel,
    required this.totalColor,
    required this.decreaseTooltip,
    required this.increaseTooltip,
    required this.onDecrease,
    required this.onIncrease,
  });

  final int quantity;
  final String totalLabel;
  final Color totalColor;
  final String decreaseTooltip;
  final String increaseTooltip;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;

    // One list of children, laid out two ways. The single-line case keeps the
    // exact tree it had before the stacked case existed - the controls and the
    // total as siblings of one Row - so nothing about the ordinary screen moves,
    // down to the pixel: nesting them in a second Row was enough to shift the
    // text by a fraction and turn eight goldens red.
    final controls = <Widget>[
      _QuantityButton(
        icon: Icons.remove,
        tooltip: decreaseTooltip,
        onPressed: onDecrease,
      ),
      const SizedBox(width: AppSpacing.d16),
      ExcludeSemantics(
        child: Text(
          '$quantity',
          style: AppTextStyles.titleMedium.copyWith(
            color: colorScheme.onSurface,
          ),
        ),
      ),
      const SizedBox(width: AppSpacing.d16),
      _QuantityButton(
        icon: Icons.add,
        tooltip: increaseTooltip,
        onPressed: onIncrease,
      ),
    ];

    final total = ExcludeSemantics(
      child: Text(
        totalLabel,
        style: AppTextStyles.price.copyWith(color: totalColor),
      ),
    );

    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: controls),
          const SizedBox(height: AppSpacing.sm),
          Align(alignment: AlignmentDirectional.centerEnd, child: total),
        ],
      );
    }

    return Row(children: [...controls, const Spacer(), total]);
  }
}
