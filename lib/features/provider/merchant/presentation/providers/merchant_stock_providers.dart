import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/provider/merchant/domain/pos_product_lookup.dart';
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
    this.barcode,
    this.nameAr,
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

  /// Carried by the board's items; the search reads them.
  final String? barcode;
  final String? nameAr;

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
      barcode: barcode,
      nameAr: nameAr,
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

      final items = (res['items'] as List?) ?? const [];
      return items
          .map(
            (raw) =>
                stockItemFromBoardRow(Map<String, dynamic>.from(raw as Map)),
          )
          .toList();
    });

/// One item of cashier_inventory_board as a stock row. Pure, so the fields the
/// search needs (barcode, name_ar) are tested without a client.
MerchantStockItem stockItemFromBoardRow(Map<String, dynamic> item) {
  final total = (item['total'] as num?)?.toInt() ?? 0;
  final available = (item['is_available'] as bool?) ?? true;
  return MerchantStockItem(
    productId: item['id'] as String,
    productName: (item['name'] as String?) ?? '',
    price: (item['price'] as num?)?.toDouble() ?? 0,
    isAvailable: available,
    imageUrl: item['image_url'] as String?,
    barcode: item['barcode'] as String?,
    nameAr: item['name_ar'] as String?,
    stockQuantity: total,
    // Nothing ever wrote reserved_quantity; the board has no such concept, and the
    // page only subtracts it, so it stays zero until reservations are real.
    reservedQuantity: 0,
    // The reorder level the alerts actually fire on. 984 backfilled it from the
    // old copy's threshold, so a merchant who has not touched it sees the number
    // he already saw.
    lowStockThreshold: (item['reorder_level'] as num?)?.toInt() ?? 3,
    isInStock: available && total > 0,
  );
}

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

  /// A product was created or deleted: the board has one more or one fewer
  /// row, and the family is dropped so every merchant's list re-reads.
  void catalogChanged() => _ref.invalidate(merchantStockProvider);
}

final stockNotifierProvider = Provider<StockNotifier>(StockNotifier.new);

/// Client-side search over the board's rows, which are every product that
/// tracks stock (a product with a NULL stock_quantity is untracked and is not
/// on the board, so it is not missing from the database)
/// (cashier_inventory_board has no LIMIT): product name at any position,
/// Arabic name, or a barcode under the shared normalization. The board does
/// not carry category, so category is not searched here.
bool stockItemMatchesQuery(MerchantStockItem item, String query) =>
    productFieldsMatchQuery(
      name: item.productName,
      nameAr: item.nameAr,
      category: null,
      barcode: item.barcode,
      query: query,
    );
