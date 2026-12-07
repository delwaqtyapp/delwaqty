import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Inventory for one merchant.
///
/// The customer app already owned a complete `product_inventory` data
/// source (get / upsert / adjust / reserve / low-stock) but the merchant
/// panel never consumed it, so a merchant could not restock a product or
/// see what was running low — even though the table, its RLS and the
/// realtime publication all existed.
class MerchantStockItem {
  const MerchantStockItem({
    required this.productId,
    required this.productName,
    required this.price,
    required this.isAvailable,
    required this.stockQuantity,
    required this.reservedQuantity,
    required this.lowStockThreshold,
    required this.isInStock,
    this.imageUrl,
  });

  final String productId;
  final String productName;
  final double price;
  final bool isAvailable;
  final int stockQuantity;
  final int reservedQuantity;
  final int lowStockThreshold;
  final bool isInStock;
  final String? imageUrl;

  /// Available to sell right now.
  int get availableQuantity =>
      (stockQuantity - reservedQuantity).clamp(0, 1 << 31);

  /// True when the merchant should be warned: at or below the threshold.
  bool get isLowStock => isInStock && stockQuantity <= lowStockThreshold;

  bool get isOutOfStock => !isInStock || stockQuantity <= 0;

  MerchantStockItem copyWith({
    int? stockQuantity,
    bool? isInStock,
    int? lowStockThreshold,
    int? reservedQuantity,
    bool? isAvailable,
  }) {
    return MerchantStockItem(
      productId: productId,
      productName: productName,
      price: price,
      isAvailable: isAvailable ?? this.isAvailable,
      stockQuantity: stockQuantity ?? this.stockQuantity,
      reservedQuantity: reservedQuantity ?? this.reservedQuantity,
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      isInStock: isInStock ?? this.isInStock,
      imageUrl: imageUrl,
    );
  }
}

final merchantStockProvider =
    FutureProvider.family<List<MerchantStockItem>, String>((
      ref,
      merchantId,
    ) async {
      if (merchantId.isEmpty) return const <MerchantStockItem>[];
      final client = ref.watch(supabaseClientProvider);

      // The catalog is the list. The inventory row is attached to it by
      // product_id; it never decides who is in the list. A product nobody has
      // counted yet is a product the merchant has to be able to see and count,
      // and the old read made it invisible - or, when his whole list was
      // empty, wrote a figure for it.
      //
      // 449 app switch: the catalog comes from the definer RPC because
      // base-table SELECT on products is 450 territory. 1000 is PostgREST
      // max_rows (supabase/config.toml), the same bound the inventory read has
      // always had, so a catalog above it is truncated here exactly as it was
      // truncated there.
      final catalog = await client.rpc(
        'get_my_products',
        params: {'p_merchant_id': merchantId},
      ) as List;
      if (catalog.isEmpty) return const <MerchantStockItem>[];

      // Read only. There is no seed and no fallback that writes: a fallback
      // that writes is the wrong instrument, and one that also catches its own
      // failure is two wrong instruments. The upsert this replaces resolved to
      // ON CONFLICT (product_id) DO UPDATE, so a stale empty read did not only
      // create a row at zero - it wrote zero over a count the merchant had made
      // by hand, and reset reserved_quantity on the same row.
      final inventoryRows = await client
          .from('product_inventory')
          .select(
            'product_id, stock_quantity, reserved_quantity, low_stock_threshold, '
            'is_in_stock',
          )
          .eq('merchant_id', merchantId);

      final byProduct = <String, Map<String, dynamic>>{};
      for (final raw in inventoryRows as List) {
        final row = Map<String, dynamic>.from(raw as Map);
        byProduct[row['product_id'] as String] = row;
      }

      final items = <MerchantStockItem>[];
      for (final raw in catalog) {
        final p = Map<String, dynamic>.from(raw as Map);
        final row = byProduct[p['id'] as String];
        // The ledger row is the only count. The products column is a mirror,
        // so a product with no row is "not counted" - zero and out of stock -
        // rather than the figure the mirror happens to hold.
        final stock = (row?['stock_quantity'] as num?)?.toInt() ?? 0;
        final available = (p['is_available'] as bool?) ?? true;
        items.add(
          MerchantStockItem(
            productId: p['id'] as String,
            productName: (p['name'] as String?) ?? '',
            price: (p['price'] as num?)?.toDouble() ?? 0,
            isAvailable: available,
            imageUrl: p['image_url'] as String?,
            stockQuantity: stock,
            reservedQuantity: (row?['reserved_quantity'] as num?)?.toInt() ?? 0,
            // The column default, which is what the row carries the moment it
            // is created. isLowStock stays false while isInStock is false, so
            // an uncounted product is never reported as running low.
            lowStockThreshold:
                (row?['low_stock_threshold'] as num?)?.toInt() ?? 10,
            isInStock:
                (row?['is_in_stock'] as bool?) ?? (available && stock > 0),
          ),
        );
      }

      // The server used to order this list by stock_quantity ascending. That
      // order is part of what the merchant sees, so it moves to the client
      // deliberately and unchanged; equal counts keep the catalog's own
      // created_at DESC order instead of being reshuffled by Dart's unstable
      // sort.
      final ordered =
          <(int, MerchantStockItem)>[
            for (var i = 0; i < items.length; i++) (i, items[i]),
          ]..sort((a, b) {
            final byStock = a.$2.stockQuantity.compareTo(b.$2.stockQuantity);
            return byStock != 0 ? byStock : a.$1.compareTo(b.$1);
          });
      return [for (final entry in ordered) entry.$2];
    });

/// Writes the stock level for one product.
///
/// Both writes (the `product_inventory` ledger row and the denormalised
/// `products` fields) happen inside one server transaction via the
/// adjust_stock / set_stock_absolute RPCs (migration 617, Area A finding
/// 19). The old code did two non-atomic client writes and computed the new
/// level from a stale client read, so concurrent edits lost updates.
class StockNotifier {
  StockNotifier(this._ref);

  final Ref _ref;

  Future<void> setStock({
    required String merchantId,
    required String productId,
    required int quantity,
    required int lowStockThreshold,
  }) async {
    final client = _ref.read(supabaseClientProvider);
    final clamped = quantity.clamp(0, 1 << 31);

    await client.rpc(
      'set_stock_absolute',
      params: {
        'p_product_id': productId,
        'p_quantity': clamped,
        'p_low_stock_threshold': lowStockThreshold,
      },
    );

    _ref.invalidate(merchantStockProvider(merchantId));
  }

  Future<void> adjustBy({
    required String merchantId,
    required String productId,
    required int delta,
    required int currentQuantity,
    required int lowStockThreshold,
  }) async {
    // currentQuantity is kept in the signature for existing callers but is
    // deliberately NOT used: the server applies the delta to the live row
    // under lock, so a stale client read can no longer lose updates.
    final client = _ref.read(supabaseClientProvider);
    await client.rpc(
      'adjust_stock',
      params: {
        'p_product_id': productId,
        'p_delta': delta,
        'p_low_stock_threshold': lowStockThreshold,
      },
    );

    _ref.invalidate(merchantStockProvider(merchantId));
  }
}

final stockNotifierProvider = Provider<StockNotifier>(StockNotifier.new);
