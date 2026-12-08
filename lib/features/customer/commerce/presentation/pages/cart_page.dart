import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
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
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/shared/widgets/readable_fit_text.dart';
import 'package:delwaqty/shared/widgets/summary_row.dart';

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

    // A 320dp bar cannot hold the title and the words "Clear Cart" together,
    // at 1x in Arabic or at 2x in either language.
    final compactActions =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.3;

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
            // The title tells the customer where they are; the clear action is
            // recoverable twice over (tooltip, then a confirm dialog), so the
            // action is what compresses. At 320dp the Arabic title is already
            // clipped at 1x by the words "تفريغ السلة" - the title box measured
            // 81.2dp against 121.2dp of text - so the words become the icon the
            // app already uses for delete below 360dp or above 1.3x text.
            if (compactActions)
              IconButton(
                tooltip: l10n.clearCart,
                icon: Icon(Icons.delete_outline, color: colorScheme.error),
                onPressed: () => _confirmClearCart(context, ref, l10n),
              )
            else
              TextButton(
                onPressed: () => _confirmClearCart(context, ref, l10n),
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

          return Column(
            children: [
              // Loose + shrinkWrap: with few items the totals sit right under
              // the list instead of a screen of empty space (batch 7 item 6);
              // with many items the list still takes the room and scrolls.
              Flexible(
                fit: FlexFit.loose,
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.d20,
                    AppSpacing.d16,
                    AppSpacing.d20,
                    AppSpacing.d0,
                  ),
                  children: children,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(AppSpacing.d16),
                decoration: BoxDecoration(
                  gradient: _summaryBarGradient(colorScheme),
                  boxShadow: const [
                    BoxShadow(
                      color: AppColors.shadowFloat,
                      blurRadius: AppSpacing.d16,
                      offset: Offset(0, -4),
                    ),
                  ],
                ),
                child: SafeArea(
                  top: false,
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
                        isMoney: false,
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
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.shadowBrand,
                                blurRadius: AppSpacing.d16,
                                offset: Offset(0, 6),
                              ),
                            ],
                          ),
                          child: FilledButton(
                            onPressed: canCheckout
                                ? () => context.push('/market/checkout')
                                : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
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

  /// Clearing the whole cart, from the app bar: words or icon, the same
  /// confirm dialog and the same call.
  Future<void> _confirmClearCart(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) async {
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
  }
}

/// Warm wash behind the totals bar: the approved gold wash in light mode,
/// a soft warm plum tint in dark mode — never black.
LinearGradient _summaryBarGradient(ColorScheme colorScheme) {
  if (colorScheme.brightness == Brightness.light) {
    return const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [AppColors.goldSurfaceStart, AppColors.goldSurfaceEnd],
    );
  }
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      AppColors.brandPurpleDeep.withValues(alpha: 0.32),
      colorScheme.surfaceContainerHigh,
    ],
  );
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
    // The server-provided line total when present, otherwise qty x price.
    // A zero total is missing, not a price: it bypasses the ?? fallback
    // and would show 0 EGP, so treat 0 like null.
    final serverTotal = item.totalPrice;
    final lineTotal = serverTotal == null || serverTotal == 0
        ? item.unitPrice * item.quantity
        : serverTotal;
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.productName,
              style: AppTextStyles.titleMedium.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
            if (item.variantName != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                item.variantName!,
                style: AppTextStyles.bodySmall.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${formatMoney(item.unitPrice)} ${l10n.egp} ${l10n.each}',
              style: AppTextStyles.bodySmall.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints c) {
                final String amountText =
                    '${formatMoney(lineTotal)} ${l10n.egp}';
                final TextScaler scaler = MediaQuery.textScalerOf(context);
                final TextStyle amountStyle = AppTextStyles.price.copyWith(
                  color: colorScheme.primary,
                );
                // The stepper's own width, measured rather than assumed: two
                // 40dp buttons and two 16dp gaps around the quantity, whose
                // width depends on the digit count and the text scale.
                final double stepper =
                    AppSpacing.d40 * 2 +
                    AppSpacing.d16 * 2 +
                    _measureText(
                      '${item.quantity}',
                      AppTextStyles.titleMedium,
                      scaler,
                    );
                final double available = c.maxWidth - stepper;
                final double natural = _measureText(
                  amountText,
                  amountStyle,
                  scaler,
                );
                // Below this the figure is no longer the size the reader asked
                // for: at 320dp Arabic 2x a seven-digit total was 224.4dp
                // painted into 90.2dp, a 40.2% fit, smaller than the quantity
                // beside it.
                final bool stackAmount =
                    available <= 0 || natural > available * _minAmountFit;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _QuantityButton(
                          icon: Icons.remove,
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
                        const SizedBox(width: AppSpacing.d16),
                        Text(
                          '${item.quantity}',
                          style: AppTextStyles.titleMedium.copyWith(
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.d16),
                        _QuantityButton(
                          icon: Icons.add,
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
                        // Inline, the total takes what the stepper leaves and
                        // shrinks rather than pushing the minus button off the
                        // card. It stays inline only while that leaves it
                        // readable; past the floor it takes a line of its own
                        // rather than being painted at four tenths of its size.
                        if (!stackAmount)
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: ReadableFitText(
                                amountText,
                                atomic: true,
                                style: amountStyle,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (stackAmount) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: ReadableFitText(
                          amountText,
                          atomic: true,
                          style: amountStyle,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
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
    return Tooltip(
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
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.color,
    this.isBold = false,
    this.isMoney = true,
  });

  final String label;
  final String value;
  final Color? color;
  final bool isBold;

  /// False for the delivery time, which is words: it wraps instead of
  /// staying on one line the way a money amount must.
  final bool isMoney;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: SummaryRow(
        label: label,
        value: value,
        isMoney: isMoney,
        labelStyle:
            (isBold ? AppTextStyles.titleMedium : AppTextStyles.bodyMedium)
                .copyWith(color: colorScheme.onSurface),
        valueStyle: (isBold ? AppTextStyles.price : AppTextStyles.bodyMedium)
            .copyWith(color: color ?? colorScheme.onSurface),
      ),
    );
  }
}

/// A text's width at the size it will actually paint, so a layout can decide
/// before it paints. Resolve the style against the ambient default first: a
/// painter without a family measures the fallback at roughly one em per
/// character and doubles every word.
double _measureText(String text, TextStyle style, TextScaler scaler) {
  final TextPainter painter = TextPainter(
    text: TextSpan(text: text, style: style),
    maxLines: 1,
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();
  final double w = painter.width;
  painter.dispose();
  return w;
}

/// The smallest share of its natural width a money figure may be painted at
/// before it takes a line of its own instead.
const double _minAmountFit = 0.8;
