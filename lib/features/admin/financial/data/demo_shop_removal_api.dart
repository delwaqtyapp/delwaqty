import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final demoShopRemovalApiProvider = Provider<DemoShopRemovalApi>(
  (ref) => DemoShopRemovalApi(),
);

/// Demo-shop removal (P5, SPEC §3.5) — owner-dashboard surface.
///
/// Thin client over the data PR #571 (migration 726) already defines:
/// `merchants.is_demo`, `admin_set_merchant_demo()` and
/// `admin_purge_demo_merchant()` (owner-only, complete purge, type-name
/// confirm). This API calls those RPCs by name, so it compiles on a master
/// without 726; at runtime the purge needs 726 merged + applied, while the
/// list works on any master (rows without `is_demo` simply read as
/// non-demo, so the section shows "no demo shops" until 726 lands).
///
/// Hiding (owner decision 2026-12-04 18:30:15 EET, BOTH options) is the
/// reversible half: `admin_hide_demo_merchant()` /
/// `admin_restore_demo_merchant()` plus the `merchants.is_demo_hidden`
/// flag — those do NOT exist yet. They are proposed as a separate
/// NNN / ADR-TBD migration in this package's `migration-proposal/`
/// (same pattern as the discount-% proposal); until that migration is
/// merged + applied the hide/restore calls throw and the UI leaves the
/// row + counter unchanged (error snackbar). Hiding never purges, and a
/// purged shop can never be restored.
/// The server re-checks ownership and the demo flag on every call; a
/// non-demo shop can never be hidden, restored, or purged through here.
typedef DemoShopRpc = Future<Object?> Function(
  String name,
  Map<String, dynamic> params,
);

class DemoShopRemovalApi {
  DemoShopRemovalApi({DemoShopRpc? call})
    : _call =
          call ??
          ((name, params) =>
              Supabase.instance.client.rpc(name, params: params));
  final DemoShopRpc _call;

  /// Demo shops visible to the caller (owner). Reads the admin merchant
  /// list (`admin_list_merchants`, region-scoped server side) and keeps
  /// only rows flagged `is_demo`. Hidden demo shops are included — the
  /// UI splits them out on `is_demo_hidden` (once the hide migration
  /// lands; rows without the field simply read as visible).
  Future<List<Map<String, dynamic>>> listDemoShops() async {
    final value = await _call('admin_list_merchants', {
      'p_search': null,
      'p_status': null,
    });
    if (value is! List) throw StateError('INVALID_RESPONSE');
    final rows = value.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    return rows.where((row) => row['is_demo'] == true).toList();
  }

  /// Hides one demo shop from customers. Reversible — see
  /// [restoreDemoMerchant]. Anything other than `{ok: true}` throws
  /// with the server's refusal code (`NOT_DEMO`, `ALREADY_HIDDEN`,
  /// `FORBIDDEN`).
  Future<void> hideDemoMerchant({required String merchantId}) async {
    final value = await _call('admin_hide_demo_merchant', {
      'p_merchant_id': merchantId,
    });
    if (value is! Map) throw StateError('INVALID_RESPONSE');
    final row = Map<String, dynamic>.from(value);
    if (row['ok'] != true) {
      throw StateError(row['code'] as String? ?? 'UNKNOWN');
    }
  }

  /// Restores a hidden demo shop to customer view. A purged shop can
  /// never be restored. Anything other than `{ok: true}` throws with
  /// the server's refusal code (`NOT_DEMO`, `NOT_HIDDEN`, `FORBIDDEN`).
  Future<void> restoreDemoMerchant({required String merchantId}) async {
    final value = await _call('admin_restore_demo_merchant', {
      'p_merchant_id': merchantId,
    });
    if (value is! Map) throw StateError('INVALID_RESPONSE');
    final row = Map<String, dynamic>.from(value);
    if (row['ok'] != true) {
      throw StateError(row['code'] as String? ?? 'UNKNOWN');
    }
  }

  /// Permanently purges one demo shop. [confirmName] must equal the shop
  /// name exactly (server-enforced, 726); anything else throws with the
  /// server's refusal code (`CONFIRM_MISMATCH`, `NOT_DEMO`, `LIVE_ORDERS`,
  /// `APPROVED_PAYOUT`, `WALLET_MOVEMENT`, `FORBIDDEN`).
  Future<void> purgeDemoMerchant({
    required String merchantId,
    required String confirmName,
  }) async {
    final value = await _call('admin_purge_demo_merchant', {
      'p_merchant_id': merchantId,
      'p_confirm_name': confirmName,
    });
    if (value is! Map) throw StateError('INVALID_RESPONSE');
    final row = Map<String, dynamic>.from(value);
    if (row['ok'] != true) {
      throw StateError(row['code'] as String? ?? 'UNKNOWN');
    }
  }
}
