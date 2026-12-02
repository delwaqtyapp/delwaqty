import 'dart:async';

import 'dart:typed_data';

import 'package:delwaqty/core/errors/commission_rate_reporting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DeliveryProofException implements Exception {
  const DeliveryProofException(this.code);
  final String code;
  @override
  String toString() => 'DeliveryProofException($code)';
}

class DeliveryProof {
  const DeliveryProof({
    this.method,
    this.status,
    this.reason,
    this.photoPath,
    this.deliveredAt,
    this.codeVerifiedAt,
  });
  factory DeliveryProof.fromJson(Map<String, dynamic> row) => DeliveryProof(
    method: row['proof_method'] as String?,
    status: row['status'] as String?,
    reason: row['no_code_reason'] as String?,
    photoPath: (row['photo_path'] ?? row['delivery_proof_url']) as String?,
    deliveredAt: DateTime.tryParse(row['delivered_at'] as String? ?? ''),
    codeVerifiedAt: DateTime.tryParse(row['code_verified_at'] as String? ?? ''),
  );
  final String? method, reason, photoPath, status;
  final DateTime? deliveredAt, codeVerifiedAt;
}

/// Matches the private bucket limits. File names are generated, not copied from
/// camera paths; payee data and handoff codes are never part of this interface.
String proofImageExtension(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > 10485760)
    throw const DeliveryProofException('INVALID_PHOTO');
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff)
    return 'jpg';
  if (bytes.length >= 8 &&
      [
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
      ].asMap().entries.every((e) => bytes[e.key] == e.value))
    return 'png';
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP')
    return 'webp';
  throw const DeliveryProofException('INVALID_PHOTO');
}

final deliveryProofApiProvider = Provider<DeliveryProofApi>(
  (ref) => DeliveryProofApi(),
);

class DeliveryProofApi {
  DeliveryProofApi({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;
  final SupabaseClient _client;
  Future<DeliveryProof> read(String rideId, {bool admin = false}) async {
    if (admin) {
      final row = await _client.rpc(
        'admin_get_delivery_proof',
        params: {'p_ride_id': rideId},
      );
      return DeliveryProof.fromJson(Map<String, dynamic>.from(row as Map));
    }
    final row = await _client
        .from('rides')
        .select(
          'status,proof_method,no_code_reason,delivery_proof_url,delivered_at',
        )
        .eq('id', rideId)
        .single();
    return DeliveryProof.fromJson(row);
  }

  Future<String> photoUrl(String path) =>
      _client.storage.from('delivery-proofs').createSignedUrl(path, 300);
  Future<String> upload(String rideId, Uint8List bytes) async {
    final ext = proofImageExtension(bytes);
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw const DeliveryProofException('UNAUTHENTICATED');
    final path = '$rideId/$uid/${DateTime.now().microsecondsSinceEpoch}.$ext';
    await _client.storage
        .from('delivery-proofs')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: switch (ext) {
              'jpg' => 'image/jpeg',
              'png' => 'image/png',
              _ => 'image/webp',
            },
            upsert: false,
          ),
        );
    return path;
  }

  Future<void> completeNoCode({
    required String rideId,
    required String driverId,
    required String path,
    required String reason,
  }) async {
    final clean = reason.trim();
    if (clean.length < 3 || clean.length > 300)
      throw const DeliveryProofException('REASON_REQUIRED');
    final dynamic raw;
    try {
      raw = await _client.rpc(
        'complete_delivery_no_code',
        params: {
          'p_ride_id': rideId,
          'p_driver_id': driverId,
          'p_photo_path': path,
          'p_reason': clean,
        },
      );
    } catch (e) {
      // The raise rolls the delivery back; report it out-of-band
      // (migration 608) without delaying the error.
      if (isCommissionRateMissingError(e)) {
        unawaited(
          reportCommissionRateMissing(
            client: _client,
            kind: 'driver',
            referenceType: 'ride',
            referenceId: rideId,
          ),
        );
      }
      rethrow;
    }
    final result = Map<String, dynamic>.from(raw as Map);
    if (result['success'] != true) {
      // A {success:false, reason} refusal is the same server raise in
      // band: report it like the RPC-throw path (migration 608), without
      // delaying the error the caller is about to see.
      final reason = result['reason'] as String? ?? 'UNKNOWN';
      if (isCommissionRateMissingError(reason)) {
        unawaited(
          reportCommissionRateMissing(
            client: _client,
            kind: 'driver',
            referenceType: 'ride',
            referenceId: rideId,
          ),
        );
      }
      throw DeliveryProofException(reason);
    }
  }
}
