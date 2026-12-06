import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';

abstract interface class ProductRepository {
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  });

  /// Distinct non-empty categories across ALL of the merchant's products.
  ///
  /// Unlike [getProducts] this is not paginated: chips derived from it stay
  /// stable while the product list filters, searches or pages, and cover
  /// categories that appear past the first product page.
  Future<List<String>> getProductCategories(String merchantId);
  Future<Product?> getProductById(String id);
  Future<List<Product>> getFeaturedProducts(String merchantId);
  Future<List<Product>> searchProducts(String query, {String? merchantId});
}
