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

      // One round trip: the inventory row is embedded through the
      // product_inventory -> products foreign key instead of a query per item.
      var res = await client
          .from('product_inventory')
          .select(
            'product_id, stock_quantity, reserved_quantity, low_stock_threshold, '
            'is_in_stock',
          )
          .eq('merchant_id', merchantId)
          .order('stock_quantity', ascending: true);

      if ((res as List).isEmpty) {
        // 449 app switch: seed from the owner's own catalog through the
        // definer RPC (base-table SELECT is 450 territory; same PostgREST
        // max_rows page cap as the old base-table read).
        final productsList = await client.rpc(
          'get_my_products',
          params: {'p_merchant_id': merchantId},
        ) as List;
        if (productsList.isNotEmpty) {
          final initialRows = productsList.map((raw) {
            final p = raw as Map<String, dynamic>;
            // No figure recorded is not fifty. Zero with is_in_stock false
            // says "not counted" rather than handing the merchant a number
            // he can sell against; the fifty came from a column default and
            // was never his.
            final stock = (p['stock_quantity'] as num?)?.toInt() ?? 0;
            final available = (p['is_available'] as bool?) ?? true;
            return <String, dynamic>{
              'merchant_id': merchantId,
              'product_id': p['id'] as String,
              'stock_quantity': stock,
              'reserved_quantity': 0,
              'is_in_stock': available && stock > 0,
            };
          }).toList();
          try {
            await client
                .from('product_inventory')
                .upsert(initialRows, onConflict: 'product_id');
            res = await client
                .from('product_inventory')
                .select(
                  'product_id, stock_quantity, reserved_quantity, low_stock_threshold, '
                  'is_in_stock',
                )
                .eq('merchant_id', merchantId)
                .order('stock_quantity', ascending: true);
          } catch (_) {
            return productsList.map((raw) {
              final p = raw as Map<String, dynamic>;
              // No figure recorded is not fifty; see the seed above.
              final stock = (p['stock_quantity'] as num?)?.toInt() ?? 0;
              final available = (p['is_available'] as bool?) ?? true;
              return MerchantStockItem(
                productId: p['id'] as String,
                productName: (p['name'] as String?) ?? '',
                price: (p['price'] as num?)?.toDouble() ?? 0,
                isAvailable: available,
                imageUrl: p['image_url'] as String?,
                stockQuantity: stock,
                reservedQuantity: 0,
                // The threshold is the merchant's, and it lives on the
                // inventory row this path failed to write; 0 says "not
                // known" instead of inventing a policy. isLowStock stays
                // false here and isOutOfStock still tells the truth.
                lowStockThreshold: 0,
                isInStock: available && stock > 0,
              );
            }).toList();
          }
        }
      }

      // 449/451 app switch: join the inventory page against the owner's
      // own product rows fetched BY ID through the definer RPC, so the join
      // never assumes one RPC page holds the whole catalog.
      final inventoryIds = <String>[
        for (final row in res as List)
          (row as Map<String, dynamic>)['product_id'] as String,
      ];
      final productsById = <String, Map<String, dynamic>>{};
      // Chunked at the RPC's 1000-id cap.
      for (var i = 0; i < inventoryIds.length; i += 1000) {
        final end = i + 1000 > inventoryIds.length
            ? inventoryIds.length
            : i + 1000;
        final rows = await client.rpc(
          'get_my_products_by_ids',
          params: {
            'p_merchant_id': merchantId,
            'p_product_ids': inventoryIds.sublist(i, end),
          },
        ) as List;
        for (final raw in rows) {
          final m = Map<String, dynamic>.from(raw as Map);
          productsById[m['id'] as String] = m;
        }
      }

      return (res as List).map((row) {
        final map = row as Map<String, dynamic>;
        final p = productsById[map['product_id']] ?? const <String, dynamic>{};
        final stock = (map['stock_quantity'] as num?)?.toInt() ?? 0;
        return MerchantStockItem(
          productId: map['product_id'] as String,
          productName: (p['name'] as String?) ?? '',
          price: (p['price'] as num?)?.toDouble() ?? 0,
          isAvailable: (p['is_available'] as bool?) ?? true,
          imageUrl: p['image_url'] as String?,
          stockQuantity: stock,
          reservedQuantity: (map['reserved_quantity'] as num?)?.toInt() ?? 0,
          lowStockThreshold:
              (map['low_stock_threshold'] as num?)?.toInt() ?? 10,
          isInStock: (map['is_in_stock'] as bool?) ?? (stock > 0),
        );
      }).toList();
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
