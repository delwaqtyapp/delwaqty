import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/core/utils/upload_content_type.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/data/models/user_model.dart';

final supabaseProfileDataSourceProvider = Provider<SupabaseProfileDataSource>((
  ref,
) {
  return SupabaseProfileDataSource(
    ref.watch(supabaseClientProvider),
    ref.watch(loggerProvider),
  );
});

class SupabaseProfileDataSource {
  SupabaseProfileDataSource(this._client, this._logger);

  final SupabaseClient _client;
  final AppLogger _logger;

  static const String _tableName = 'users';

  Future<UserModel> getProfile(String userId) async {
    try {
      final data = await _client
          .from(_tableName)
          .select()
          .eq('id', userId)
          .single();
      return UserModel.fromSupabase(data);
    } catch (e, stack) {
      _logger.e('Failed to get profile for $userId', e, stack);
      rethrow;
    }
  }

  Future<UserModel> updateProfile({
    required String userId,
    required Map<String, dynamic> data,
  }) async {
    try {
      final updated = await _client
          .from(_tableName)
          .update({...data, 'updated_at': DateTime.now().toIso8601String()})
          .eq('id', userId)
          .select()
          .single();
      return UserModel.fromSupabase(updated);
    } catch (e, stack) {
      _logger.e('Failed to update profile for $userId', e, stack);
      rethrow;
    }
  }

  Future<UserModel> updateDateOfBirth({
    required String userId,
    required DateTime? dateOfBirth,
  }) async {
    try {
      final date = dateOfBirth == null
          ? null
          : DateTime(dateOfBirth.year, dateOfBirth.month, dateOfBirth.day);
      await _client.rpc(
        'update_member_dob',
        params: {
          'p_date_of_birth': date?.toIso8601String(),
          'p_member_id': userId,
        },
      );
      return await getProfile(userId);
    } catch (e, stack) {
      _logger.e('Failed to update date of birth for $userId', e, stack);
      rethrow;
    }
  }

  Future<UserModel> setContactPhone({
    required String userId,
    required String phone,
  }) async {
    try {
      final res = await _client.rpc(
        'set_contact_phone',
        params: {'p_phone': phone},
      );
      if (res is Map && res['ok'] != true) {
        throw Exception('set_contact_phone:${res['code']}');
      }
      return await getProfile(userId);
    } catch (e, stack) {
      _logger.e('Failed to set phone for $userId', e, stack);
      rethrow;
    }
  }

  Future<void> reapplyVerification({
    required String userId,
    required String idCardUrl,
    required String profilePhotoUrl,
  }) async {
    try {
      await _client.rpc(
        'reapply_verification',
        params: {
          'p_id_card_url': idCardUrl,
          'p_profile_photo_url': profilePhotoUrl,
        },
      );
    } catch (e, stack) {
      _logger.e('Failed to reapply verification for $userId', e, stack);
      rethrow;
    }
  }

  Future<UserModel> createProfile(UserModel model) async {
    try {
      final data = await _client
          .from(_tableName)
          .insert(model.toInsertJson())
          .select()
          .single();
      return UserModel.fromSupabase(data);
    } catch (e, stack) {
      _logger.e('Failed to create profile for ${model.id}', e, stack);
      rethrow;
    }
  }

  Future<UserModel> upsertProfile(UserModel model) async {
    try {
      final data = await _client
          .from(_tableName)
          .upsert(model.toInsertJson(), onConflict: 'id')
          .select()
          .single();
      return UserModel.fromSupabase(data);
    } catch (e, stack) {
      _logger.e('Failed to upsert profile for ${model.id}', e, stack);
      rethrow;
    }
  }

  /// Folders that hold legally sensitive identity documents. They MUST go to
  /// the private `identity-documents` bucket (migration 103) and are stored as
  /// paths; viewers mint short-lived signed URLs on demand, never
  /// `getPublicUrl`. Uploading them to a public bucket made every national ID
  /// card, trade licence and driving licence readable by anyone holding the URL.
  static const Set<String> _privateDocumentFolders = {
    'id_cards',
    'trade_licenses',
    'driving_licenses',
    'verification',
    // 'documents' is the folder uploadDocument uses (pending-verification ID
    // card). It used to fall through to the PUBLIC profile-photos bucket
    // (storage audit S8); identity documents never belong there.
    'documents',
  };

  static const String _publicBucket = 'profile-photos';
  static const String _privateBucket = 'identity-documents';

  /// Public (non-sensitive) assets keep returning a plain URL so `Image.network`
  /// and existing avatar widgets continue to work unchanged.
  Future<String> uploadFile({
    required String userId,
    required String folder,
    required Uint8List bytes,
    required String fileName,
    bool allowExisting = false,
  }) async {
    try {
      final isPrivate = _privateDocumentFolders.contains(folder);
      final bucket = isPrivate ? _privateBucket : _publicBucket;
      // uploadBinary defaults to application/octet-stream, which the bucket
      // mime lists refuse: send the contentType explicitly. The public bucket
      // is image-only with a 5 MB cap; identity-documents also accepts PDFs.
      final contentType = uploadContentType(fileName, allowPdf: isPrivate);
      if (contentType == null) {
        throw ArgumentError.value(fileName, 'fileName', 'unsupported type');
      }
      if (!isPrivate && bytes.length > maxUploadImageBytes) {
        throw ArgumentError.value(bytes.length, 'bytes', 'image over 5 MB');
      }
      // Both buckets are owner-scoped: the first path segment is the uid.
      final path = '$userId/${folder.split('/').last}/$fileName';

      try {
        await _client.storage
            .from(bucket)
            .uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(
                contentType: contentType,
                upsert: allowExisting,
              ),
            );
      } on StorageException catch (e) {
        // A retry after a half-finished earlier upload: the file is already
        // there, so treat it as done.
        final exists =
            e.statusCode == '409' ||
            e.message.toLowerCase().contains('already exists') ||
            e.message.toLowerCase().contains('duplicate');
        if (!(allowExisting && exists)) rethrow;
      }

      if (!isPrivate) {
        return _client.storage.from(bucket).getPublicUrl(path);
      }

      // Private uploads return the storage PATH, not a URL: anything else
      // (public or signed) stored in the database either stays readable
      // forever or expires. Viewers sign the path on demand
      // (resolveIdentityDocumentUrl).
      return path;
    } catch (e, stack) {
      _logger.e('Failed to upload file to $folder for $userId', e, stack);
      rethrow;
    }
  }

  Future<void> deleteProfile(String userId) async {
    try {
      await _client.from(_tableName).delete().eq('id', userId);
      _logger.i('Profile deleted for $userId');
    } catch (e, stack) {
      _logger.e('Failed to delete profile for $userId', e, stack);
      rethrow;
    }
  }

  Future<String> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      // Same rule as uploadFile: uploadBinary defaults to
      // application/octet-stream, which makes the public avatar URL serve as
      // a download and is refused by any bucket with a mime list.
      final contentType = uploadContentType(fileName);
      if (contentType == null) {
        throw ArgumentError.value(fileName, 'fileName', 'unsupported type');
      }
      if (bytes.length > maxUploadImageBytes) {
        throw ArgumentError.value(bytes.length, 'bytes', 'image over 5 MB');
      }
      final path = 'avatars/$userId/$fileName';
      await _client.storage
          .from('profiles')
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType),
          );
      final url = _client.storage.from('profiles').getPublicUrl(path);
      _logger.i('Avatar uploaded for $userId');
      return url;
    } catch (e, stack) {
      _logger.e('Failed to upload avatar for $userId', e, stack);
      rethrow;
    }
  }

  Stream<UserModel> watchProfile(String userId) {
    final controller = StreamController<UserModel>.broadcast();

    Future<void> fetch() async {
      try {
        final model = await getProfile(userId);
        if (!controller.isClosed) {
          controller.add(model);
        }
      } catch (e) {
        if (!controller.isClosed) {
          controller.addError(e);
        }
      }
    }

    fetch();

    // Migration 421 removed `users` from the supabase_realtime publication, so
    // the stream below only delivers its initial snapshot. Re-read the row on a
    // slow timer so verification, avatar and name changes still show up
    // without a restart.
    final refetch = Timer.periodic(const Duration(seconds: 30), (_) => fetch());

    final subscription = _client
        .from(_tableName)
        .stream(primaryKey: ['id'])
        .eq('id', userId)
        .listen((data) {
          if (data.isNotEmpty && !controller.isClosed) {
            controller.add(UserModel.fromSupabase(data.first));
          }
        });

    controller.onCancel = () {
      refetch.cancel();
      subscription.cancel();
      if (!controller.isClosed) {
        controller.close();
      }
    };

    return controller.stream;
  }
}
