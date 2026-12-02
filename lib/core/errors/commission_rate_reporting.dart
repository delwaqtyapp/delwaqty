import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Out-of-band commission-rate alerting (Area A finding 8, migration 617).
///
/// The server raises COMMISSION_RATE_MISSING and the completion/sale rolls
/// back with it, so the alert row cannot be written by the same call. The
/// client reports it separately through `report_commission_rate_missing`
/// (idempotent per kind + reference + day) whenever it observes the error.
///
/// Call sites — every Dart path that can observe the raise:
/// * merchant dashboard: `merchant_complete_order` (merchant / order)
/// * driver delivery completion: `complete_delivery`,
///   `complete_delivery_no_code` (driver / ride)
/// * service bookings: `update_service_booking_status`
///   (provider / service_booking)
/// * merchant POS: `pos_create_sale` (merchant / merchant + sale key)
/// `cashier_sync_push` raises the same code but has no Dart caller (the
/// offline-sync client is C#); it is not covered by this reporting.

/// True when [error] (or a server reason string) carries the server's
/// COMMISSION_RATE_MISSING raise (migrations 595/596).
bool isCommissionRateMissingError(Object? error) =>
    error.toString().contains('COMMISSION_RATE_MISSING');

/// Best-effort alert write. Never throws: reporting must not mask the
/// original failure, and a failed report is only a log line (the raise
/// itself is still shown to the user through the error mapping).
///
/// Call sites fire this with `unawaited(...)` (never `await`): a hung
/// report RPC must not delay the user-visible error. The 10s timeout here
/// bounds the background write itself, so a stalled connection is dropped
/// instead of lingering; a dropped report is re-attempted on the next
/// observation (the RPC is idempotent per kind + reference + day).
Future<void> reportCommissionRateMissing({
  required SupabaseClient client,
  required String kind,
  required String referenceType,
  required String referenceId,
  String? entityKey,
}) async {
  try {
    await client
        .rpc(
          'report_commission_rate_missing',
          params: {
            'p_kind': kind,
            'p_reference_type': referenceType,
            'p_reference_id': referenceId,
            if (entityKey != null) 'p_entity_key': entityKey,
          },
        )
        .timeout(const Duration(seconds: 10));
  } catch (e) {
    debugPrint('report_commission_rate_missing failed: $e');
  }
}
