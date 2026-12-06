import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart'
    show FileOptions, FunctionException;

import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Uploads the platform's public images - product photos, shop logo and cover,
/// category images - to Cloudflare R2 and returns the URL to store.
///
/// Why this exists: every one of those images used to land in Supabase Storage
/// and be served from it, so every customer scrolling a shop cost the project
/// egress and loaded the database server. R2 charges nothing for egress and
/// serves through Cloudflare's edge, so a picture view is free and fast.
///
/// When R2 is not configured the signer answers `not_configured`, and this
/// class uploads to Supabase Storage exactly as the app did before R2 existed:
/// same bucket, same path shape, same public URL. So an operator who has not set
/// `r2_public_base` yet gets working images, not a broken form, and turning R2
/// on later is a row update rather than a release.
///
/// The R2 secret is never in the app. The `r2-assets` edge function signs a
/// short-lived upload URL for exactly one object, this class PUTs the bytes
/// straight to R2, and a URL is returned only after R2 answered 2xx. A failed
/// or interrupted upload therefore hands the caller an exception, not a URL:
/// nothing half-written can be saved as a product image.
class R2AssetStorage {
  R2AssetStorage({
    required R2FunctionInvoker invoke,
    required R2LegacyUpload legacyUpload,
    required R2LegacyRemove legacyRemove,
    required AppLogger logger,
    http.Client? httpClient,
  }) : _invoke = invoke,
       _legacyUpload = legacyUpload,
       _legacyRemove = legacyRemove,
       _logger = logger,
       _http = httpClient ?? http.Client();

  /// Name of the edge function that holds the credential.
  static const String functionName = 'r2-assets';

  /// Folders a member may write into; `categories` is the owner's surface and
  /// carries a category id instead.
  static const String folderProducts = 'products';
  static const String folderStorefront = 'storefront';
  static const String folderCategories = 'categories';

  /// A photo is resized on pick to at most 1280 px, so this is a backstop for
  /// an unexpected huge file, matching the old 5 MB bucket limit.
  static const int maxBytes = 5 * 1024 * 1024;

  static const Duration _putTimeout = Duration(seconds: 90);

  final R2FunctionInvoker _invoke;
  final R2LegacyUpload _legacyUpload;
  final R2LegacyRemove _legacyRemove;
  final AppLogger _logger;
  final http.Client _http;

  /// Uploads [bytes] and returns the public CDN URL to store in the database.
  ///
  /// [contentType] must be one the bucket accepts (`image/jpeg`, `image/png`,
  /// `image/webp`) - it is what [uploadContentType] already returns, and the
  /// server derives the file extension from it.
  Future<String> uploadImage({
    required String folder,
    required Uint8List bytes,
    required String contentType,
    String? categoryId,
  }) async {
    if (bytes.isEmpty) {
      throw const ServerException(message: 'empty image');
    }
    if (bytes.length > maxBytes) {
      throw const ServerException(message: 'image over the size limit');
    }
    if (folder == folderCategories && (categoryId ?? '').isEmpty) {
      throw const ServerException(message: 'category id missing');
    }

    final Map<String, dynamic> signed;
    try {
      signed = await _invoke(functionName, {
        'action': 'put',
        'folder': folder,
        if (categoryId != null) 'category_id': categoryId,
        'content_type': contentType,
        'size': bytes.length,
      });
    } on R2NotConfiguredException {
      // No public origin is configured for the bucket: R2 is not in use on this
      // deployment yet. Upload where the app uploaded before R2 existed, so a
      // merchant saving a product never meets an error because of a setting.
      _logger.i('R2 not configured; uploading to Supabase Storage');
      return _legacyUpload(
        folder: folder,
        bytes: bytes,
        contentType: contentType,
        categoryId: categoryId,
      );
    }

    final uploadUrl = (signed['upload_url'] as String? ?? '').trim();
    final publicUrl = (signed['public_url'] as String? ?? '').trim();
    if (uploadUrl.isEmpty || publicUrl.isEmpty) {
      throw const ServerException(message: 'upload url missing');
    }

    await _put(uploadUrl, bytes, contentType, signed['cache_control'] as String?);

    // Reached only after R2 stored the object: the URL is safe to save.
    return publicUrl;
  }

  /// Deletes an image this class uploaded. Best effort by design: a delete
  /// that fails must never fail the action that asked for it (a product save,
  /// a category change) - the object is unreferenced either way.
  Future<void> deleteByUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    try {
      await _invoke(functionName, {'action': 'delete', 'url': trimmed});
    } on R2NotConfiguredException {
      // Nothing lives in R2 on this deployment; a URL from the fallback path is
      // a Supabase object, so that is where the delete has to go.
      await _legacyDelete(trimmed);
    } catch (e) {
      // Orphaned objects cost a fraction of a piastre and are not worth
      // turning a successful save into an error screen.
      _logger.w('R2 delete failed for $trimmed: $e');
    }
  }

  /// Removes an object from Supabase Storage. Same best-effort rule as the R2
  /// delete: an unreferenced object costs a fraction of a piastre.
  Future<void> _legacyDelete(String url) async {
    final match = RegExp(
      r'/storage/v1/object/public/([^/]+)/(.+)$',
    ).firstMatch(url);
    if (match == null) return;
    try {
      await _legacyRemove(match.group(1)!, match.group(2)!);
    } catch (e) {
      _logger.w('Supabase delete failed for $url: $e');
    }
  }

  Future<void> _put(
    String uploadUrl,
    Uint8List bytes,
    String contentType,
    String? cacheControl,
  ) async {
    final uri = Uri.parse(uploadUrl);
    final headers = <String, String>{
      'Content-Type': contentType,
      'Cache-Control': cacheControl ?? 'public, max-age=31536000, immutable',
    };
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final res = await _http
            .put(uri, headers: headers, body: bytes)
            .timeout(_putTimeout);
        if (res.statusCode >= 200 && res.statusCode < 300) return;
        // A 4xx is the signature or the object being wrong: retrying sends the
        // same bytes to the same rejected URL. Only a 5xx is worth one retry.
        if (res.statusCode < 500) {
          throw ServerException(
            message: 'r2 put ${res.statusCode}',
            statusCode: res.statusCode,
          );
        }
        lastError = ServerException(
          message: 'r2 put ${res.statusCode}',
          statusCode: res.statusCode,
        );
      } on TimeoutException catch (e) {
        lastError = e;
      } on http.ClientException catch (e) {
        lastError = e;
      }
    }
    if (lastError is ServerException) throw lastError;
    throw NetworkException(message: 'r2 put failed: $lastError');
  }
}

/// Thrown when the signer says R2 has no configured public origin. Not an
/// error the caller sees: [R2AssetStorage] answers it with the Supabase path.
class R2NotConfiguredException implements Exception {
  const R2NotConfiguredException();
}

/// Uploads to Supabase Storage, the path the app used before R2. Injected so
/// the fallback can be tested without a network.
typedef R2LegacyUpload =
    Future<String> Function({
      required String folder,
      required Uint8List bytes,
      required String contentType,
      String? categoryId,
    });

/// Removes one object from a Supabase Storage bucket.
typedef R2LegacyRemove =
    Future<void> Function(String bucket, String path);

/// Calls one edge function and returns its JSON object body. Injectable so a
/// test can stand in for Supabase without a network.
typedef R2FunctionInvoker =
    Future<Map<String, dynamic>> Function(
      String functionName,
      Map<String, dynamic> body,
    );

final r2AssetStorageProvider = Provider<R2AssetStorage>((ref) {
  final client = ref.watch(supabaseClientProvider);

  Future<void> removeLegacy(String bucket, String path) async {
    await client.storage.from(bucket).remove([path]);
  }

  return R2AssetStorage(
    logger: ref.watch(loggerProvider),
    invoke: (name, body) async {
      try {
        final res = await client.functions.invoke(name, body: body);
        final data = res.data;
        if (data is Map) return Map<String, dynamic>.from(data);
        throw const ServerException(message: 'unexpected r2 response');
      } on FunctionException catch (e) {
        final details = e.details;
        if (details is Map && details['error'] == 'not_configured') {
          throw const R2NotConfiguredException();
        }
        rethrow;
      }
    },
    legacyRemove: removeLegacy,
    legacyUpload:
        ({
          required String folder,
          required Uint8List bytes,
          required String contentType,
          String? categoryId,
        }) async {
          final uid = client.auth.currentUser?.id ?? 'anon';
          final ext = switch (contentType) {
            'image/png' => '.png',
            'image/webp' => '.webp',
            _ => '.jpg',
          };
          final unique =
              '${DateTime.now().millisecondsSinceEpoch}'
              '_${DateTime.now().microsecond % 1000}';
          // Same buckets and path shapes the app used before the move to R2,
          // so an image saved today is indistinguishable from an old one and
          // the 1011 gate accepts it either way.
          final bucket = folder == R2AssetStorage.folderCategories
              ? 'category-images'
              : 'profile-photos';
          final path = folder == R2AssetStorage.folderCategories
              ? 'categories/$categoryId/$unique$ext'
              : '$uid/$folder/$unique$ext';
          await client.storage
              .from(bucket)
              .uploadBinary(
                path,
                bytes,
                fileOptions: FileOptions(contentType: contentType),
              );
          return client.storage.from(bucket).getPublicUrl(path);
        },
  );
});
