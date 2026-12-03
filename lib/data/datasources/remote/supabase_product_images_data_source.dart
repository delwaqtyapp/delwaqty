import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Most photos one product can carry (also enforced by migration 641).
const int maxProductImages = 8;

/// Ordered gallery of a product (migration 641). `products.image_url` stays
/// the main image, so a failed or empty gallery read falls back to it.
class SupabaseProductImagesDataSource {
  SupabaseProductImagesDataSource(this._client);

  final SupabaseClient _client;

  /// Customer read: public view, only products of active merchants.
  Future<List<String>> fetchPublic(String productId) async {
    final data = await _client
        .from('product_images_public')
        .select('url, sort_order')
        .eq('product_id', productId)
        .order('sort_order', ascending: true)
        .limit(maxProductImages);
    return urlsFromRows(data as List);
  }

  /// Merchant read of their own product (works for hidden products too).
  Future<List<String>> fetchMine(String productId) async {
    final data = await _client.rpc(
      'get_my_product_images',
      params: {'p_product_id': productId},
    );
    return urlsFromRows(data as List);
  }

  /// Atomically replaces the ordered gallery; the first url becomes
  /// `products.image_url`.
  Future<void> setImages(String productId, List<String> urls) async {
    await _client.rpc(
      'set_product_images',
      params: {'p_product_id': productId, 'p_urls': urls},
    );
  }
}

/// Pure row mapping, kept public so tests can cover ordering and cleanup.
List<String> urlsFromRows(List<dynamic> rows) {
  final list =
      rows
          .whereType<Map>()
          .map((r) => (r['sort_order'] as num? ?? 0, r['url'] as String? ?? ''))
          .where((e) => e.$2.trim().isNotEmpty)
          .toList()
        ..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final e in list) e.$2];
}

final supabaseProductImagesDataSourceProvider =
    Provider<SupabaseProductImagesDataSource>((ref) {
      return SupabaseProductImagesDataSource(ref.watch(supabaseClientProvider));
    });

/// Gallery for the customer product page. [fallbackUrl] is the product's own
/// `image_url`, used when the gallery is empty or cannot be read.
final productGalleryProvider = FutureProvider.autoDispose
    .family<List<String>, ({String productId, String? fallbackUrl})>((
      ref,
      args,
    ) async {
      final fallback = <String>[
        if (args.fallbackUrl != null && args.fallbackUrl!.trim().isNotEmpty)
          args.fallbackUrl!,
      ];
      try {
        final urls = await ref
            .watch(supabaseProductImagesDataSourceProvider)
            .fetchPublic(args.productId);
        return urls.isEmpty ? fallback : urls;
      } catch (_) {
        return fallback;
      }
    });
