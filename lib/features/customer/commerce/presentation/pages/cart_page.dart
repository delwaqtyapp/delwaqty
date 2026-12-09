import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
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

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leadingWidth: 64,
        leading: const Padding(
          padding: EdgeInsetsDirectional.only(start: 12),
          child: Center(child: FloatingMenuCircleButton(size: 40)),
        ),
        // One line, always: a title that wraps is clipped by the 56dp
        // toolbar and the customer sees the top half of a word. Where the
        // whole string cannot fit it ends in an ellipsis instead of
        // disappearing. Arabic at 320dp with 2x text is that case: the string
        // needs 273.7dp in Cairo and the bar has 256dp even with nothing but
        // the menu beside it.
        // The bar's own title spacing is 16dp on each side: 32dp the title
        // cannot use once the clear-cart action has given way. Dropping it
        // only widens the middle, and with `centerTitle` the title stays
        // centred in whatever the bar leaves it, so nothing shifts on screen.
        titleSpacing: hasItems && !_clearCartLabelFits(context, l10n)
            ? AppSpacing.d0
            : null,
        title: Text(
          l10n.cart,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.titleLarge.copyWith(
            color: colorScheme.onSurface,
          ),
        ),
        actions: [
          if (hasItems)
            if (_clearCartLabelFits(context, l10n))
              TextButton(
                onPressed: () => _confirmClearAll(context, ref, l10n),
                child: Text(l10n.clearCart, style: AppTextStyles.labelLarge),
              )
            else
              IconButton(
                tooltip: l10n.clearCart,
                color: colorScheme.error,
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _confirmClearAll(context, ref, l10n),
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

/// Opens the clear-all confirmation and clears when it is confirmed.
Future<void> _confirmClearAll(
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

/// What the bar spends before the title gets anything: the 64dp menu slot,
/// the 40dp notification button and its 12dp end padding.
const double _barReserved = AppSpacing.d64 + AppSpacing.d40 + AppSpacing.md;

/// The label's own horizontal padding at 1x (a text button pads 12dp each
/// side), plus slack so the label is not kept on a rounding error and lost on
/// the next font.
const double _labelChrome = AppSpacing.d24 + AppSpacing.sm;

/// Whether the bar can draw the title at its own width and still fit the
/// clear-cart label beside it, measured in the faces the bar actually paints.
///
/// At 320dp the label is what pushes the title out, so this decides both the
/// action's form and the bar's title spacing.
bool _clearCartLabelFits(BuildContext context, AppLocalizations l10n) {
  final double width = MediaQuery.sizeOf(context).width;
  // The bar's title style carries no family, so the phone supplies the face.
  // Measure in the app's own typeface: it ships with the app, so the decision
  // is the same on every phone and in every test, instead of moving with
  // whichever face the platform happens to pick.
  final TextStyle titleStyle =
      (Theme.of(context).appBarTheme.titleTextStyle?.merge(
                AppTextStyles.titleLarge,
              ) ??
              AppTextStyles.titleLarge)
          .copyWith(fontFamily: AppFontFamily.cairo);
  final double title = _textWidth(context, l10n.cart, titleStyle);
  // The label renders in the app's own face (the button inherits the theme's
  // labelLarge), so measure it there, not in the platform default the title
  // falls back to.
  final TextStyle labelStyle = Theme.of(
    context,
  ).textTheme.labelLarge!.merge(AppTextStyles.labelLarge);
  final double label =
      _textWidth(context, l10n.clearCart, labelStyle) + _labelChrome;
  // The AppBar's own title spacing sits on both sides of the title.
  return width - _barReserved - label >= title + AppSpacing.lg * 2;
}

/// The width [text] needs on one line in [style], measured in the same face
/// and at the same text scale the bar draws it.
double _textWidth(BuildContext context, String text, TextStyle style) {
  final TextPainter painter = TextPainter(
    text: TextSpan(text: text, style: style),
    maxLines: 1,
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final double measured = painter.width;
  painter.dispose();
  return measured;
}

/// The clear-all action, which gives way before the title does.
///
/// At 320dp with the 2x text scale the label "تفريغ السلة" / "Clear Cart" took
/// the whole trailing slot and left the title zero width: the cart screen drew
/// with no title at all, in both languages, so a customer could not tell where
/// they were. The title is what names the screen; clearing is an action a
/// customer finds by its shape. So while the bar can hold both, the label
/// stays; when it cannot, the action drops to the delete glyph the per-store
/// clear already uses, with the same tooltip so it keeps its name for a screen
/// reader.
class _StoreSubtotalRow extends StatelessWidget {
  const _StoreSubtotalRow({required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md, top: AppSpacing.d0),
      child: SummaryRow(
        label: l10n.subtotal,
        value: '${formatMoney(cart.subtotal)} ${l10n.egp}',
        labelStyle: AppTextStyles.bodySmall.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
        valueStyle: AppTextStyles.bodySmall.copyWith(
          color: colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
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
            Row(
              children: [
                _QuantityButton(
                  icon: Icons.remove,
                  tooltip: AppLocalizations.of(context).decrease,
                  onPressed: () async {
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
                // The stepper is a fixed width; the line total takes what
                // is left and scales down rather than running under the +
                // button (it did, by 18px at 320dp with 2x text).
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: ReadableFitText(
                      '${formatMoney(lineTotal)} ${l10n.egp}',
                      atomic: true,
                      style: AppTextStyles.price.copyWith(
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ],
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
      child: SummaryRow(
        label: label,
        value: value,
        labelStyle:
            (isBold ? AppTextStyles.titleMedium : AppTextStyles.bodyMedium)
                .copyWith(color: colorScheme.onSurface),
        valueStyle: (isBold ? AppTextStyles.price : AppTextStyles.bodyMedium)
            .copyWith(color: color ?? colorScheme.onSurface),
      ),
    );
  }
}
