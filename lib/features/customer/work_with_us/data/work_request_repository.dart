import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// The member's latest "اعمل معنا" request.
class WorkRequest {
  const WorkRequest({
    required this.id,
    required this.accountType,
    required this.service,
    required this.displayName,
    required this.status,
    this.rejectionReason,
  });

  factory WorkRequest.fromRow(Map<String, dynamic> row) => WorkRequest(
    id: row['id'] as String,
    accountType: row['account_type'] as String,
    service: row['service'] as String,
    displayName: (row['display_name'] as String?) ?? '',
    status: row['status'] as String,
    rejectionReason: row['rejection_reason'] as String?,
  );

  final String id;
  final String accountType;
  final String service;
  final String displayName;
  final String status;
  final String? rejectionReason;

  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected';
  bool get isApproved => status == 'approved';
}

enum WorkRequestFailure {
  alreadyPending,
  rateLimited,
  notEligible,
  upload,
  other,
}

class WorkRequestException implements Exception {
  const WorkRequestException(this.failure, {this.hint});

  final WorkRequestFailure failure;

  /// The sentence the database attached to the failure. A duplicate captain
  /// phone or national ID (790) arrives as a unique violation whose hint is the
  /// Arabic line the captain should read, so it is shown instead of the
  /// generic upload failure.
  final String? hint;
}

class WorkRequestRepository {
  WorkRequestRepository(this._client);

  final SupabaseClient _client;

  static const String _bucket = 'identity-documents';

  Future<WorkRequest?> latest() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return null;
    final rows = await _client
        .from('work_requests')
        .select(
          'id, account_type, service, display_name, status, rejection_reason',
        )
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(1);
    if (rows.isEmpty) return null;
    return WorkRequest.fromRow(Map<String, dynamic>.from(rows.first));
  }

  /// Uploads one document into the member's own folder of the private
  /// bucket and returns its storage path.
  Future<String> uploadDocument({
    required String kind,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw const WorkRequestException(WorkRequestFailure.other);
    final dot = fileName.lastIndexOf('.');
    final ext = dot >= 0 && fileName.length - dot <= 6
        ? fileName
              .substring(dot)
              .toLowerCase()
              .replaceAll(RegExp(r'[^a-z0-9.]'), '')
        : '.jpg';
    final path =
        '$uid/work_request/${DateTime.now().millisecondsSinceEpoch}_$kind$ext';
    try {
      await _client.storage.from(_bucket).uploadBinary(path, bytes);
    } catch (_) {
      throw const WorkRequestException(WorkRequestFailure.upload);
    }
    return path;
  }

  /// Best-effort cleanup of files uploaded for a request that was not saved
  /// (#408). Storage allows this only for files no pending or approved
  /// request points to (478). Failures are ignored on purpose: a leftover
  /// file in the member's own private folder is harmless.
  Future<void> removeDocuments(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _client.storage.from(_bucket).remove(paths);
    } catch (_) {}
  }

  Future<void> submit({
    required String accountType,
    required String service,
    required String displayName,
    String? idCardPath,
    String? drivingLicensePath,
    String? tradeLicensePath,
    String? commercialRegisterPath,
  }) async {
    try {
      await _client.rpc<dynamic>(
        'submit_work_request',
        params: {
          'p_account_type': accountType,
          'p_service': service,
          'p_display_name': displayName,
          'p_id_card_path': idCardPath,
          'p_driving_license_path': drivingLicensePath,
          'p_trade_license_path': tradeLicensePath,
          'p_commercial_register_path': commercialRegisterPath,
        },
      );
    } on PostgrestException catch (e) {
      final m = e.message;
      if (m.contains('REQUEST_ALREADY_PENDING')) {
        throw const WorkRequestException(WorkRequestFailure.alreadyPending);
      }
      if (m.contains('RATE_LIMITED')) {
        throw const WorkRequestException(WorkRequestFailure.rateLimited);
      }
      if (m.contains('NOT_ELIGIBLE')) {
        throw const WorkRequestException(WorkRequestFailure.notEligible);
      }
      final hint = e.hint?.trim();
      if (e.code == '23505' &&
          (m.contains('DUPLICATE_DRIVER_PHONE') ||
              m.contains('DUPLICATE_DRIVER_NATIONAL_ID'))) {
        throw WorkRequestException(WorkRequestFailure.other, hint: hint);
      }
      throw const WorkRequestException(WorkRequestFailure.other);
    }
  }

  Future<void> cancel(String id) async {
    await _client.rpc<dynamic>('cancel_work_request', params: {'p_id': id});
  }
}

final workRequestRepositoryProvider = Provider<WorkRequestRepository>(
  (ref) => WorkRequestRepository(ref.watch(supabaseClientProvider)),
);

final latestWorkRequestProvider = FutureProvider.autoDispose<WorkRequest?>(
  (ref) => ref.watch(workRequestRepositoryProvider).latest(),
);
