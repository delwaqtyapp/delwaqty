import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Customer account verification by national ID photo (migration 578).
///
/// Optional. One active request per customer: no row = not submitted,
/// pending = under review, verified, rejected (reason shown, resubmission
/// allowed). The photo lives in the private identity-documents bucket under
/// the member's own folder (`<uid>/verification/...`); only the owner sees
/// it, in the work-with-us review area.
enum IdVerificationStatus { none, pending, verified, rejected, cancelled }

class IdVerificationRecord {
  const IdVerificationRecord({
    required this.status,
    this.rejectionReason,
    this.createdAt,
    this.decidedAt,
  });

  final IdVerificationStatus status;
  final String? rejectionReason;
  final DateTime? createdAt;
  final DateTime? decidedAt;

  static const none = IdVerificationRecord(status: IdVerificationStatus.none);
}

enum IdVerificationFailure {
  alreadyPending,
  alreadyVerified,
  unsupportedType,
  tooLarge,
  upload,
  other,
}

class IdVerificationException implements Exception {
  const IdVerificationException(this.failure);
  final IdVerificationFailure failure;
}

class IdVerificationRepository {
  IdVerificationRepository(this._client);

  final SupabaseClient _client;

  static const String _bucket = 'identity-documents';

  /// The caller's latest verification row, or [IdVerificationRecord.none].
  Future<IdVerificationRecord> myStatus() async {
    final res = await _client.rpc<dynamic>('my_id_verification');
    if (res is! List || res.isEmpty) return IdVerificationRecord.none;
    final row = Map<String, dynamic>.from(res.first as Map);
    return IdVerificationRecord(
      status: switch (row['status']?.toString()) {
        'pending' => IdVerificationStatus.pending,
        'verified' => IdVerificationStatus.verified,
        'rejected' => IdVerificationStatus.rejected,
        'cancelled' => IdVerificationStatus.cancelled,
        _ => IdVerificationStatus.none,
      },
      rejectionReason: row['rejection_reason']?.toString(),
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? ''),
      decidedAt: DateTime.tryParse(row['decided_at']?.toString() ?? ''),
    );
  }

  /// Client-side size cap, matching the identity-documents bucket limit.
  static const int maxIdCardBytes = 10 * 1024 * 1024;

  /// The content type the bucket accepts for [fileName], or null when the
  /// extension is not an allowed type (jpeg/png/webp/pdf). uploadBinary
  /// defaults to application/octet-stream, which the bucket refuses, so the
  /// content type must always be sent explicitly.
  static String? idCardContentType(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || fileName.length - dot > 6) return null;
    return switch (fileName.substring(dot).toLowerCase()) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.pdf' => 'application/pdf',
      _ => null,
    };
  }

  /// Uploads the ID photo into the member's own folder of the private
  /// bucket and returns its storage path. The server refuses any path that
  /// is not `<uid>/verification/...` (578), so keep the two in sync.
  /// Non-image/PDF types and files over [maxIdCardBytes] are rejected here,
  /// before any network call.
  Future<String> uploadIdCard({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) {
      throw const IdVerificationException(IdVerificationFailure.other);
    }
    final contentType = idCardContentType(fileName);
    if (contentType == null) {
      throw const IdVerificationException(
        IdVerificationFailure.unsupportedType,
      );
    }
    if (bytes.length > maxIdCardBytes) {
      throw const IdVerificationException(IdVerificationFailure.tooLarge);
    }
    final dot = fileName.lastIndexOf('.');
    final ext = fileName
        .substring(dot)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9.]'), '');
    final path =
        '$uid/verification/${DateTime.now().millisecondsSinceEpoch}_idcard$ext';
    try {
      await _client.storage
          .from(_bucket)
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType),
          );
    } catch (_) {
      throw const IdVerificationException(IdVerificationFailure.upload);
    }
    return path;
  }

  /// Best-effort cleanup of an uploaded photo whose request was never
  /// submitted (same rule as work requests: 478 allows removing only files
  /// no pending or approved request points to).
  Future<void> removeDocument(String path) async {
    try {
      await _client.storage.from(_bucket).remove([path]);
    } catch (_) {}
  }

  /// Submits the request. The server validates the path, refuses a second
  /// pending request or a resubmit after verified, and notifies the owner.
  Future<void> submit(String idCardPath) async {
    try {
      await _client.rpc<dynamic>(
        'submit_customer_id_verification',
        params: {'p_id_card_path': idCardPath},
      );
    } on PostgrestException catch (e) {
      final m = e.message;
      if (m.contains('ALREADY_PENDING')) {
        throw const IdVerificationException(
          IdVerificationFailure.alreadyPending,
        );
      }
      if (m.contains('ALREADY_VERIFIED')) {
        throw const IdVerificationException(
          IdVerificationFailure.alreadyVerified,
        );
      }
      throw const IdVerificationException(IdVerificationFailure.other);
    }
  }
}

final idVerificationRepositoryProvider = Provider<IdVerificationRepository>(
  (ref) => IdVerificationRepository(ref.watch(supabaseClientProvider)),
);
