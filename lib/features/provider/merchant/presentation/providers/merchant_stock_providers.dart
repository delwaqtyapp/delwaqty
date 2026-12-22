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
    this.stockState,
    this.needsOrder,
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

  /// What the board says about this row: `empty`, `expired_only` or `ok`.
  ///
  /// Null when the board did not send the field. The screen then claims
  /// nothing about the row rather than falling back to a threshold of its own.
  final String? stockState;

  /// The board's own "this row needs an order" flag.
  ///
  /// It already knows the reorder level, the expiry horizon and the lead time,
  /// so no client has to decide what low means. Null when the board did not
  /// send it.
  final bool? needsOrder;

  /// Available to sell right now.
  int get availableQuantity =>
      (stockQuantity - reservedQuantity).clamp(0, 1 << 31);

  /// True when the board counts this row as out of stock.
  ///
  /// Reads the board's own verdict (`stock_state`) instead of comparing a
  /// quantity: a product with five expired units on the shelf is
  /// `expired_only`, and the board counts it out of stock even though its total
  /// is above zero. No client-side threshold survives here.
  bool get isOutOfStock =>
      stockState == 'empty' || stockState == 'expired_only';

  /// True when the board flags this row as needing an order and it is not
  /// already out of stock.
  ///
  /// Out wins, so nothing is counted in two buckets. That precedence is a
  /// display decision and it lives here, not a threshold: both fields are the
  /// board's.
  bool get isLowStock => (needsOrder ?? false) && !isOutOfStock;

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
      stockState: stockState,
      needsOrder: needsOrder,
    );
  }
}

/// The board's answer for one merchant: its rows, and the tallies the chips show.
///
/// Both tallies are counted from fields the board itself sends: `stock_state`
/// for out, `needs_order` for low. A field the board does not send is a bucket
/// this screen does not show, rather than one the client works out for itself.
class MerchantStockBoard {
  const MerchantStockBoard({required this.items});

  final List<MerchantStockItem> items;

  /// Whether the board sent `stock_state` for its rows at all.
  bool get namesStockState => items.any((i) => i.stockState != null);

  /// Whether the board sent `needs_order` for its rows at all.
  bool get namesNeedsOrder => items.any((i) => i.needsOrder != null);

  /// Rows the board calls `empty` or `expired_only`.
  int get outOfStockCount => items.where((i) => i.isOutOfStock).length;

  /// Rows the board flags as needing an order, out-of-stock rows excluded.
  int get lowCount => items.where((i) => i.isLowStock).length;

  factory MerchantStockBoard.fromBoard(Map<String, dynamic> board) {
    final items = (board['items'] as List?) ?? const [];
    return MerchantStockBoard(
      items: items.map((raw) {
        final item = Map<String, dynamic>.from(raw as Map);
        final total = (item['total'] as num?)?.toInt() ?? 0;
        final available = (item['is_available'] as bool?) ?? true;
        return MerchantStockItem(
          productId: item['id'] as String,
          productName: (item['name'] as String?) ?? '',
          price: (item['price'] as num?)?.toDouble() ?? 0,
          isAvailable: available,
          imageUrl: item['image_url'] as String?,
          stockQuantity: total,
          // Nothing ever wrote reserved_quantity; the board has no such concept, and the
          // page only subtracts it, so it stays zero until reservations are real.
          reservedQuantity: 0,
          // The reorder level the alerts actually fire on. 984 backfilled it from the
          // old copy's threshold, so a merchant who has not touched it sees the number
          // he already saw.
          lowStockThreshold: (item['reorder_level'] as num?)?.toInt() ?? 3,
          isInStock: available && total > 0,
          stockState: item['stock_state'] as String?,
          needsOrder: item['needs_order'] as bool?,
        );
      }).toList(),
    );
  }
}

final merchantStockProvider = FutureProvider.family<MerchantStockBoard, String>((
  ref,
  merchantId,
) async {
  if (merchantId.isEmpty) {
    return const MerchantStockBoard(items: <MerchantStockItem>[]);
  }
  final client = ref.watch(supabaseClientProvider);

  // One round trip, and one source of truth. The board reads the batch levels and
  // the totals derived from them, so this screen and the cashier cannot disagree.
  //
  // It replaces the product_inventory read and the seed that used to write that
  // table from here (983, 984): a copy that nothing kept in step, and that had to be
  // seeded with an invented 50 before it would show a product at all.
  final res = await client.rpc(
    'cashier_inventory_board',
    params: {'p_merchant_id': merchantId},
  ) as Map<String, dynamic>;

  return MerchantStockBoard.fromBoard(res);
});

/// Writes the stock level for one product.
///
/// Both calls go through adjust_stock / set_stock_absolute, which after 981 are
/// doors onto pos_stock_apply: one row lock, one ledger movement, one batch picked
/// by FEFO, and no second table to keep in step (984 dropped the last one). The
/// old code did two non-atomic client writes and computed the new level from a
/// stale client read, so concurrent edits lost updates.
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
