import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// What [confirmCartMerchantSwitch] decided for an add-to-cart.
enum CartSwitchDecision {
  /// No conflict (empty cart or same store): add normally.
  proceed,

  /// Keep the existing cart and add the other store alongside it. Only
  /// reachable with the multi_store_cart flag on and every store involved
  /// known to be a delivery store (672); the server re-checks all of it.
  addFromOtherStore,

  /// The added store already has an active cart while other stores' carts
  /// exist: nothing to confirm, but the add must keep the other carts
  /// (reviewer #1555: proceeding with the default replace would silently
  /// drop them).
  proceedKeepingOthers,

  /// Replace the existing cart with the new store.
  startNew,

  /// The customer cancelled; add nothing.
  cancel,
}

/// Guards add-to-cart against silently wiping the cart.
///
/// The cart repository drops every other merchant's cart on an unguarded
/// add (single-merchant default). It used to do that silently, so a
/// customer adding from another store lost their existing order with no
/// warning. Every add-to-cart call site must go through this guard first
/// and act on the decision:
///
///  - flag off, or any store involved ships to governorates (or its type
///    is unknown): the historical two-option dialog, start a new cart or
///    cancel. A shipping store never shares a cart.
///  - flag on and every store a known delivery store: the customer may
///    also keep both carts; every store after the first carries a
///    server-computed +5 EGP on its delivery fee, which the dialog states
///    up front.
Future<CartSwitchDecision> confirmCartMerchantSwitch({
  required BuildContext context,
  required WidgetRef ref,
  required String merchantId,
}) async {
  // Await the load so a not-yet-loaded cart can never skip the confirmation.
  final List<Cart> carts =
      ref.read(cartProvider).asData?.value ??
      await ref.read(cartProvider.future) ??
      const <Cart>[];
  final active = carts.where((c) => c.items.isNotEmpty).toList();
  if (active.isEmpty || active.every((c) => c.merchantId == merchantId)) {
    return CartSwitchDecision.proceed;
  }
  // The added store already has an active cart and other stores' carts
  // sit alongside it: no conflict to confirm, but the add must keep the
  // others (reviewer #1555).
  if (active.any((c) => c.merchantId == merchantId)) {
    return CartSwitchDecision.proceedKeepingOthers;
  }
  if (!context.mounted) return CartSwitchDecision.cancel;
  final l10n = AppLocalizations.of(context);
  final existingNames = active
      .map((c) => c.merchantName)
      .join(l10n.localeName == 'ar' ? '، ' : ', ');

  // The multi-store path needs the platform flag AND a known delivery type
  // for every store involved, the new one included. Anything unknown fails
  // closed to the replace-only dialog.
  var canMix = false;
  final flagOn = await ref.read(multiStoreCartEnabledProvider.future);
  if (flagOn) {
    final ids = {merchantId, ...active.map((c) => c.merchantId)};
    final types = await ref
        .read(merchantRepositoryProvider)
        .getFulfillmentTypes(ids);
    canMix =
        types.length == ids.length &&
        types.values.every((t) => t == FulfillmentType.delivery);
  }
  if (!context.mounted) return CartSwitchDecision.cancel;

  if (!canMix) {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: kGlassBarrierColor,
      builder: (dialogContext) => GlassDialog(
        genieAsset: GenieKind.emptyCart.path,
        title: Text(l10n.cartConflictTitle),
        content: Text(l10n.cartConflictMessage(existingNames)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.cartConflictStartNew),
          ),
        ],
      ),
    );
    return confirmed == true
        ? CartSwitchDecision.startNew
        : CartSwitchDecision.cancel;
  }

  final choice = await showDialog<CartSwitchDecision>(
    context: context,
    barrierColor: kGlassBarrierColor,
    builder: (dialogContext) => GlassDialog(
      genieAsset: GenieKind.emptyCart.path,
      title: Text(l10n.cartConflictMultiTitle),
      content: Text(l10n.cartConflictMultiMessage(existingNames)),
      actions: [
        // Long Arabic labels: one full-width button per line beats a
        // cramped row (same rule the owner set for the glass dialogs).
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext)
                      .pop(CartSwitchDecision.addFromOtherStore),
              child: Text(
                l10n.cartConflictMultiAdd,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(CartSwitchDecision.startNew),
              child: Text(l10n.cartConflictStartNew),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(CartSwitchDecision.cancel),
              child: Text(l10n.cancel),
            ),
          ],
        ),
      ],
    ),
  );
  return choice ?? CartSwitchDecision.cancel;
}

extension CartSwitchDecisionX on CartSwitchDecision {
  /// Whether the add must keep the other stores' carts: both for the
  /// explicit "add from the other store" choice and for a silent add to a
  /// store that already has a cart alongside others (reviewer #1555 - the
  /// default replace would drop them).
  bool get keepsOtherMerchants =>
      this == CartSwitchDecision.addFromOtherStore ||
      this == CartSwitchDecision.proceedKeepingOthers;
}
