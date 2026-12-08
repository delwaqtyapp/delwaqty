import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cart_conflict_guard.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart'
    as restaurant;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Result of turning a past order's lines into cart lines at today's prices.
class OrderAgainPlan {
  const OrderAgainPlan({required this.items, required this.skipped});

  final List<CartItem> items;
  final int skipped;
}

/// Builds cart lines for [lines] from the CURRENT products: today's price,
/// and a line is skipped when its product is gone or unavailable, or when
/// its variant is gone or unavailable. Pure so it can be unit tested.
OrderAgainPlan planOrderAgain({
  required List<OrderItem> lines,
  required Map<String, Product?> products,
  required String Function() newId,
  Set<String> needsChoice = const {},
}) {
  final items = <CartItem>[];
  var skipped = 0;
  for (final line in lines) {
    final product = products[line.productId];
    // A product with a required modifier group (or one we could not check)
    // needs the customer's choice on its own page, so it is left out.
    if (product == null ||
        !product.isAvailable ||
        line.quantity < 1 ||
        needsChoice.contains(line.productId)) {
      skipped++;
      continue;
    }
    // Variants: real product reads do not populate Product.variants today (the
    // product page shows none either), so a line that has a variant name cannot
    // be matched and is left out and counted. That is deliberate, not silent.
    var unit = product.price;
    final variantName = line.variantName;
    if (variantName != null && variantName.isNotEmpty) {
      ProductVariant? variant;
      for (final v in product.variants) {
        if (v.name == variantName) variant = v;
      }
      if (variant == null || !variant.isAvailable) {
        skipped++;
        continue;
      }
      unit = variant.price;
    }
    items.add(
      CartItem(
        id: newId(),
        productId: product.id,
        productName: product.name,
        variantName: variantName == null || variantName.isEmpty
            ? null
            : variantName,
        quantity: line.quantity,
        unitPrice: unit,
        totalPrice: unit * line.quantity,
      ),
    );
  }
  return OrderAgainPlan(items: items, skipped: skipped);
}

/// "Order again": rebuild the cart from a past order and open the cart.
/// Never places an order; the customer still reviews and checks out.
Future<void> orderAgain(
  BuildContext context,
  WidgetRef ref,
  Order order,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  void say(String text) =>
      messenger.showTrackedSnackBar(SnackBar(content: Text(text)));
  try {
    final open = await ref.read(
      merchantOpenStatusProvider(order.merchantId).future,
    );
    if (open.isUnknown) {
      // A failed lookup is not a closed shop: say so, and let them retry.
      say(l10n.merchantUnknownTitle);
      return;
    }
    if (open.valueOrNull != true) {
      say(l10n.orderAgainClosed);
      return;
    }
    var lines = order.items;
    if (lines.isEmpty) {
      final full = await ref
          .read(orderRepositoryProvider)
          .getOrderById(order.id);
      lines = full?.items ?? const [];
    }
    if (lines.isEmpty) {
      say(l10n.orderAgainNoneAvailable);
      return;
    }
    final productRepo = ref.read(productRepositoryProvider);
    final products = <String, Product?>{};
    for (final id in lines.map((l) => l.productId).toSet()) {
      try {
        products[id] = await productRepo.getProductById(id);
      } catch (_) {
        products[id] = null;
      }
    }
    final needsChoice = <String>{};
    final modifiers = ref.read(restaurant.modifierRepositoryProvider);
    for (final id in products.keys) {
      if (products[id] == null) continue;
      try {
        final required = await modifiers.getRequiredGroupOptions(id);
        if (required.isNotEmpty) needsChoice.add(id);
      } catch (_) {
        needsChoice.add(id);
      }
    }
    var n = 0;
    final plan = planOrderAgain(
      lines: lines,
      products: products,
      newId: () => 'ci_${DateTime.now().microsecondsSinceEpoch}_${n++}',
      needsChoice: needsChoice,
    );
    if (plan.items.isEmpty) {
      say(l10n.orderAgainNoneAvailable);
      return;
    }
    if (!context.mounted) return;
    final decision = await confirmCartMerchantSwitch(
      context: context,
      ref: ref,
      merchantId: order.merchantId,
    );
    if (decision == CartSwitchDecision.cancel) return;
    final cart = ref.read(cartProvider.notifier);
    for (final item in plan.items) {
      await cart.addToCart(
        merchantId: order.merchantId,
        merchantName: order.merchantName,
        keepOtherMerchants: decision.keepsOtherMerchants,
        item: item,
      );
    }
    if (plan.skipped > 0) say(l10n.orderAgainSomeUnavailable(plan.skipped));
    router.push('/market/cart');
  } catch (e) {
    if (context.mounted) say(appErrorText(context, e));
  }
}
