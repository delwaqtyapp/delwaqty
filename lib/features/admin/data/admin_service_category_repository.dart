import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/data/datasources/remote/supabase_category_data_source.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

final adminServiceCategoryRepositoryProvider =
    Provider<AdminServiceCategoryRepository>((ref) {
      return SupabaseAdminServiceCategoryRepository(
        ref.watch(supabaseClientProvider),
        ref.watch(supabaseCategoryDataSourceProvider),
      );
    });

/// Admin management of home-service categories (`service_categories`).
///
/// Icon uploads reuse the platform-category storage path exactly: the same
/// `category-images` bucket and upload/delete helpers in
/// [SupabaseCategoryDataSource]; only the row written afterwards differs
/// (`service_categories.icon_url` instead of `categories.image_url`).
abstract interface class AdminServiceCategoryRepository {
  /// All service categories, including disabled ones (admin view).
  Future<List<ServiceCategory>> getAllServiceCategories();

  /// Enables or disables a service category (`is_active`).
  Future<void> setServiceCategoryActive({
    required String id,
    required bool isActive,
  });

  /// Uploads [imageBytes] and stores the public URL in `icon_url`.
  Future<void> uploadServiceCategoryIcon({
    required ServiceCategory category,
    required Uint8List imageBytes,
    required String fileName,
  });

  /// Clears `icon_url` and removes the stored icon object.
  Future<void> removeServiceCategoryIcon(ServiceCategory category);
}

class SupabaseAdminServiceCategoryRepository
    implements AdminServiceCategoryRepository {
  SupabaseAdminServiceCategoryRepository(this._client, this._categoryImages);

  final SupabaseClient _client;
  final SupabaseCategoryDataSource _categoryImages;

  static const String _tableName = 'service_categories';

  @override
  Future<List<ServiceCategory>> getAllServiceCategories() async {
    final data = await _client.from(_tableName).select().order('name_en');
    return (data as List)
        .map((row) => ServiceCategory.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> setServiceCategoryActive({
    required String id,
    required bool isActive,
  }) async {
    // .select().single() fails loudly when RLS blocks the update instead
    // of silently reporting success on zero rows.
    await _client
        .from(_tableName)
        .update({'is_active': isActive})
        .eq('id', id)
        .select()
        .single();
  }

  @override
  Future<void> uploadServiceCategoryIcon({
    required ServiceCategory category,
    required Uint8List imageBytes,
    required String fileName,
  }) async {
    final url = await _categoryImages.uploadCategoryImage(
      categoryId: category.id,
      imageBytes: imageBytes,
      fileName: fileName,
    );
    if (url == null || url.isEmpty) {
      throw StateError('Service category icon upload returned no URL');
    }
    await _client
        .from(_tableName)
        .update({'icon_url': url})
        .eq('id', category.id)
        .select()
        .single();
    // Remove the replaced object only after the row points at the new one.
    final previous = category.iconUrl;
    if (previous != null && previous.isNotEmpty && previous != url) {
      await _categoryImages.deleteCategoryImage(previous);
    }
  }

  @override
  Future<void> removeServiceCategoryIcon(ServiceCategory category) async {
    await _client
        .from(_tableName)
        .update({'icon_url': null})
        .eq('id', category.id)
        .select()
        .single();
    final previous = category.iconUrl;
    if (previous != null && previous.isNotEmpty) {
      await _categoryImages.deleteCategoryImage(previous);
    }
  }
}
