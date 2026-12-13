import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/data/datasources/remote/postgrest_escape.dart';

final supabaseProductDataSourceProvider = Provider<SupabaseProductDataSource>((
  ref,
) {
  return SupabaseProductDataSource(
    ref.watch(supabaseClientProvider),
    ref.watch(loggerProvider),
  );
});

class SupabaseProductDataSource {
  SupabaseProductDataSource(this._client, this._logger);

  final SupabaseClient _client;
  final AppLogger _logger;

  static const String _tableName = 'products_public';

  // 449 app switch: reads hit the public view (450 revokes base-table
  // SELECT); only these columns exist there.
  static const List<String> _publicColumns = [
    'id',
    'merchant_id',
    'category',
    'name',
    'name_ar',
    'description',
    'description_ar',
    'price',
    'compare_at_price',
    'image_url',
    'is_available',
    'is_featured',
    'sort_order',
    'tags',
    'created_at',
    'updated_at',
  ];

  Product _fromRow(Map<String, dynamic> row) {
    return Product(
      id: row['id'] as String,
      merchantId: row['merchant_id'] as String,
      categoryId: row['category'] as String? ?? '',
      name: row['name'] as String,
      description: row['description'] as String?,
      price: (row['price'] as num).toDouble(),
      originalPrice: row['compare_at_price'] != null
          ? (row['compare_at_price'] as num).toDouble()
          : null,
      imageUrl: row['image_url'] as String?,
      isAvailable: row['is_available'] as bool? ?? true,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: row['updated_at'] != null
          ? DateTime.parse(row['updated_at'] as String)
          : null,
    );
  }

  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      var query = _client
          .from(_tableName)
          .select(_publicColumns.join(', '))
          .eq('merchant_id', merchantId);

      if (categoryId != null) {
        query = query.eq('category', categoryId);
      }
      if (isAvailable != null) {
        query = query.eq('is_available', isAvailable);
      }

      final data = await query
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);

      return (data as List)
          .map((row) => _fromRow(row as Map<String, dynamic>))
          .toList();
    } catch (e, stack) {
      _logger.e('Failed to get products for $merchantId', e, stack);
      rethrow;
    }
  }

  /// Distinct non-empty categories across ALL of the merchant's products.
  ///
  /// Reads only the `category` column and pages through the whole set
  /// (1000 rows per page) instead of the first [getProducts] page, so the
  /// chips cover categories that appear past the first 20 products and
  /// never shift while the product list filters, searches or pages.
  Future<List<String>> getProductCategories(String merchantId) async {
    try {
      const pageSize = 1000;
      final seen = <String>{};
      var offset = 0;
      while (true) {
        final data = await _client
            .from(_tableName)
            .select('category')
            .eq('merchant_id', merchantId)
            .order('category')
            .range(offset, offset + pageSize - 1);
        final rows = data as List;
        for (final row in rows) {
          final category = (row as Map<String, dynamic>)['category'] as String?;
          if (category != null && category.trim().isNotEmpty) {
            seen.add(category.trim());
          }
        }
        if (rows.length < pageSize) break;
        offset += rows.length;
      }
      return seen.toList()..sort();
    } catch (e, stack) {
      _logger.e('Failed to get product categories for $merchantId', e, stack);
      rethrow;
    }
  }

  Future<Product?> getProductById(String id) async {
    try {
      final data = await _client
          .from(_tableName)
          .select(_publicColumns.join(', '))
          .eq('id', id)
          .maybeSingle();
      if (data == null) return null;
      return _fromRow(data);
    } catch (e, stack) {
      _logger.e('Failed to get product: $id', e, stack);
      rethrow;
    }
  }

  Future<List<Product>> getFeaturedProducts(String merchantId) async {
    try {
      final data = await _client
          .from(_tableName)
          .select(_publicColumns.join(', '))
          .eq('merchant_id', merchantId)
          .eq('is_available', true)
          // The merchant's own "featured" picks come first; the newest
          // available products fill the rest so the strip is never empty
          // for a store that has not picked any.
          .order('is_featured', ascending: false)
          .order('created_at', ascending: false)
          .limit(10);
      return (data as List)
          .map((row) => _fromRow(row as Map<String, dynamic>))
          .toList();
    } catch (e, stack) {
      _logger.e('Failed to get featured products for $merchantId', e, stack);
      rethrow;
    }
  }

  Future<List<Product>> searchProducts(
    String query, {
    String? merchantId,
  }) async {
    try {
      final safe = escapePostgrestLike(query);
      var q = _client
          .from(_tableName)
          .select(_publicColumns.join(', '))
          .or(
            'name.ilike.%$safe%,name_ar.ilike.%$safe%,'
            'description.ilike.%$safe%',
          );

      if (merchantId != null) {
        q = q.eq('merchant_id', merchantId);
      }

      final data = await q.order('name').limit(20);
      return (data as List)
          .map((row) => _fromRow(row as Map<String, dynamic>))
          .toList();
    } catch (e, stack) {
      _logger.e('Failed to search products: $query', e, stack);
      rethrow;
    }
  }
}
