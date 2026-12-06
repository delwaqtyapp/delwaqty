import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/storage/r2_asset_storage.dart';
import 'package:delwaqty/core/utils/upload_content_type.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';

final supabaseCategoryDataSourceProvider = Provider<SupabaseCategoryDataSource>(
  (ref) => SupabaseCategoryDataSource(
    ref.watch(supabaseClientProvider),
    ref.watch(loggerProvider),
    ref.watch(r2AssetStorageProvider),
  ),
);

class SupabaseCategoryDataSource {
  SupabaseCategoryDataSource(this._client, this._logger, this._assets);

  final SupabaseClient _client;
  final AppLogger _logger;
  final R2AssetStorage _assets;
  static const String _tableName = 'categories';
  static const String _bucketName = 'category-images';

  PlatformCategory _fromRow(Map<String, dynamic> row) {
    return PlatformCategory(
      id: row['id'] as String,
      name: row['name'] as String,
      nameAr: row['name_ar'] as String?,
      nameEn: row['name_en'] as String?,
      icon: row['icon'] as String?,
      imageUrl: row['image_url'] as String?,
      sortOrder: row['sort_order'] as int? ?? 0,
      isActive: row['is_active'] as bool? ?? true,
      createdAt: row['created_at'] != null
          ? DateTime.parse(row['created_at'] as String)
          : null,
    );
  }

  Future<List<PlatformCategory>> getActiveCategories() async {
    try {
      final data = await _client
          .from(_tableName)
          .select()
          .eq('is_active', true)
          .order('sort_order');
      return (data as List)
          .map((row) => _fromRow(row as Map<String, dynamic>))
          .where(_isSupportedCategory)
          .toList();
    } catch (e, stack) {
      _logger.e('Failed to get active categories', e, stack);
      rethrow;
    }
  }

  /// Customer-facing category boundary: retired categories (e.g. the
  /// pre-purge pharmacy row) must never render on discovery surfaces even
  /// while a legacy is_active row still exists in the database. The DB
  /// cleanup migration (431) deactivates the row; this is the client-side
  /// guard. Terms mirror tool/pharmacy_purge_guard.sh.
  static final RegExp _retiredCategoryTerms = RegExp(
    'pharmac|صيدل|دواء|أدوية|دوائي|drug|medicine|medication|dosage|prescription|active_ingredient',
    caseSensitive: false,
  );

  static bool _isSupportedCategory(PlatformCategory category) {
    for (final value in [
      category.id,
      category.name,
      category.nameEn,
      category.nameAr,
    ]) {
      final v = value?.toLowerCase();
      if (v == null) continue;
      if (_retiredCategoryTerms.hasMatch(v)) {
        return false;
      }
    }
    return true;
  }

  Future<List<PlatformCategory>> getAllCategories() async {
    try {
      final data = await _client.from(_tableName).select().order('sort_order');
      return (data as List)
          .map((row) => _fromRow(row as Map<String, dynamic>))
          .where(_isSupportedCategory)
          .toList();
    } catch (e, stack) {
      _logger.e('Failed to get all categories', e, stack);
      rethrow;
    }
  }

  Future<PlatformCategory?> getCategoryById(String id) async {
    try {
      final data = await _client
          .from(_tableName)
          .select()
          .eq('id', id)
          .maybeSingle();
      if (data == null) return null;
      final category = _fromRow(data);
      // Fail closed on retired categories, same boundary as the lists.
      if (!_isSupportedCategory(category)) return null;
      return category;
    } catch (e, stack) {
      _logger.e('Failed to get category: $id', e, stack);
      rethrow;
    }
  }

  Future<PlatformCategory> createCategory({
    required String name,
    String? nameAr,
    String? nameEn,
    String? icon,
    int sortOrder = 0,
    bool isActive = true,
  }) async {
    try {
      final data = await _client
          .from(_tableName)
          .insert({
            'name': name,
            'name_ar': nameAr,
            'name_en': nameEn,
            'icon': icon,
            'sort_order': sortOrder,
            'is_active': isActive,
          })
          .select()
          .single();
      return _fromRow(data);
    } catch (e, stack) {
      _logger.e('Failed to create category', e, stack);
      rethrow;
    }
  }

  Future<PlatformCategory> updateCategory({
    required String id,
    String? name,
    String? nameAr,
    String? nameEn,
    String? icon,
    int? sortOrder,
    bool? isActive,
    String? imageUrl,
  }) async {
    try {
      final updates = <String, dynamic>{};
      if (name != null) updates['name'] = name;
      if (nameAr != null) updates['name_ar'] = nameAr;
      if (nameEn != null) updates['name_en'] = nameEn;
      if (icon != null) updates['icon'] = icon;
      if (sortOrder != null) updates['sort_order'] = sortOrder;
      if (isActive != null) updates['is_active'] = isActive;
      if (imageUrl != null) updates['image_url'] = imageUrl;

      if (updates.isEmpty) {
        return (await getCategoryById(id))!;
      }

      final data = await _client
          .from(_tableName)
          .update(updates)
          .eq('id', id)
          .select()
          .single();
      return _fromRow(data);
    } catch (e, stack) {
      _logger.e('Failed to update category: $id', e, stack);
      rethrow;
    }
  }

  Future<void> deleteCategory(String id) async {
    try {
      await _client.from(_tableName).delete().eq('id', id);
    } catch (e, stack) {
      _logger.e('Failed to delete category: $id', e, stack);
      rethrow;
    }
  }

  Future<String?> uploadCategoryImage({
    required String categoryId,
    required Uint8List imageBytes,
    required String fileName,
  }) async {
    try {
      final contentType = uploadContentType(fileName);
      if (contentType == null) {
        throw ArgumentError.value(fileName, 'fileName', 'unsupported type');
      }
      // Category tiles are the first pictures a customer sees on the home
      // screen, so they belong on the CDN with the rest of the public images.
      return await _assets.uploadImage(
        folder: R2AssetStorage.folderCategories,
        bytes: imageBytes,
        contentType: contentType,
        categoryId: categoryId,
      );
    } catch (e, stack) {
      _logger.e('Failed to upload category image', e, stack);
      rethrow;
    }
  }

  Future<void> deleteCategoryImage(String imageUrl) async {
    try {
      final url = imageUrl.trim();
      if (url.isEmpty) return;
      // Images uploaded before the move to R2 live in the old Supabase bucket
      // and are deleted the old way, so replacing one still cleans up after
      // itself. Everything new is a CDN URL and goes through the edge
      // function.
      if (!url.contains('/storage/v1/object/public/')) {
        await _assets.deleteByUrl(url);
        return;
      }
      final uri = Uri.parse(url);
      final pathSegments = uri.pathSegments;
      final bucketIndex = pathSegments.indexOf(_bucketName);
      if (bucketIndex != -1 && bucketIndex < pathSegments.length - 1) {
        final filePath = pathSegments.sublist(bucketIndex + 1).join('/');
        await _client.storage.from(_bucketName).remove([filePath]);
      }
    } catch (e, stack) {
      _logger.e('Failed to delete category image', e, stack);
    }
  }
}
