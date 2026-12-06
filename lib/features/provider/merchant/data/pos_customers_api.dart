import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Raised when a POS customer read answers `{ok:false}` or the server refuses.
class PosCustomerException implements Exception {
  const PosCustomerException(this.code);
  final String code;
  @override
  String toString() => 'pos customer refused: $code';
}

/// One row of `pos_customer_balances` (929), as the till sees it.
///
/// `balance` is the server's number: charges add, payments and reversals
/// subtract. The phone never recomputes it, so a repayment recorded on another
/// device cannot disagree with what this screen shows.
class PosCustomer {
  const PosCustomer({
    required this.id,
    required this.name,
    required this.isActive,
    required this.balance,
    this.phone,
    this.notes,
    this.lastActivityAt,
  });

  final String id;
  final String name;
  final String? phone;
  final String? notes;
  final bool isActive;
  final num balance;
  final DateTime? lastActivityAt;

  bool get owes => balance > 0;

  factory PosCustomer.fromRow(Map<String, dynamic> row) => PosCustomer(
    id: row['id'] as String,
    name: (row['name'] as String?) ?? '',
    phone: row['phone'] as String?,
    notes: row['notes'] as String?,
    isActive: (row['is_active'] as bool?) ?? true,
    balance: (row['balance'] as num?) ?? 0,
    lastActivityAt: row['last_activity_at'] == null
        ? null
        : DateTime.parse(row['last_activity_at'] as String).toLocal(),
  );
}

/// One line of the shop's debt ledger for a single customer.
class PosDebtEntry {
  const PosDebtEntry({
    required this.id,
    required this.kind,
    required this.amount,
    required this.createdAt,
    this.note,
    this.saleId,
  });

  final int id;

  /// charge | payment | reversal (346 widened the check; 442 writes reversal
  /// when a credit sale is voided).
  final String kind;
  final num amount;
  final DateTime createdAt;
  final String? note;
  final String? saleId;

  /// A charge adds to what the customer owes; everything else reduces it.
  /// Same rule as the server's balance expression, so the sign shown here can
  /// never disagree with the total above it.
  bool get isCharge => kind == 'charge';

  factory PosDebtEntry.fromRow(Map<String, dynamic> row) => PosDebtEntry(
    id: (row['id'] as num).toInt(),
    kind: (row['kind'] as String?) ?? 'charge',
    amount: (row['amount'] as num?) ?? 0,
    note: row['note'] as String?,
    saleId: row['sale_id'] as String?,
    createdAt: DateTime.parse(row['created_at'] as String).toLocal(),
  );
}

class PosCustomersApi {
  PosCustomersApi([SupabaseClient? client])
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  /// Two refusal conventions live side by side in this schema, so check which
  /// one an RPC uses before writing its caller: most POS RPCs answer
  /// `{ok:false, error:...}`, but `pos_customers_list` RAISES 'Not authorized'
  /// for a non-owner (929). The flag check below therefore only ever sees a
  /// success shape, and the refusal arrives as a PostgrestException, which is
  /// why the screens catch that exception instead of branching on `ok`.
  /// The shop's customers with their balances, biggest debt first.
  ///
  /// Server-side gate: `pos_customers_list` is owner-or-admin only (929), so a
  /// staff account calling this gets 'Not authorized' rather than an empty
  /// list that would look like a shop with no customers.
  Future<List<PosCustomer>> list(String merchantId) async {
    final res = await _client.rpc(
      'pos_customers_list',
      params: {'p_merchant_id': merchantId},
    );
    final map = Map<String, dynamic>.from(res as Map);
    if (map['ok'] != true) {
      throw PosCustomerException((map['error'] as String?) ?? 'UNKNOWN');
    }
    return (map['customers'] as List)
        .map((e) => PosCustomer.fromRow(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  /// Creates a customer through `pos_create_customer` (929), which is the
  /// owner-or-admin write. It is deliberately not a bare insert on
  /// `pos_customers`: the table's RLS policy would allow one, but then the gate
  /// the row passed would be a policy nobody named, and a rollback of 929 would
  /// leave the insert working while the list RPC was gone.
  Future<PosCustomer> create({
    required String merchantId,
    required String name,
    String? phone,
    String? notes,
  }) async {
    final res = await _client.rpc(
      'pos_create_customer',
      params: {
        'p_merchant_id': merchantId,
        'p_name': name,
        'p_phone': (phone != null && phone.isNotEmpty) ? phone : null,
        'p_notes': (notes != null && notes.isNotEmpty) ? notes : null,
      },
    );
    final map = Map<String, dynamic>.from(res as Map);
    if (map['ok'] != true) {
      throw PosCustomerException((map['error'] as String?) ?? 'UNKNOWN');
    }
    return PosCustomer.fromRow(
      Map<String, dynamic>.from(map['customer'] as Map),
    );
  }

  /// The customer's ledger, newest first. Read straight from the table: the
  /// owner RLS policy on `pos_debt_ledger` is the gate, and the balance above
  /// still comes from the server's own expression rather than from this list.
  Future<List<PosDebtEntry>> ledger({
    required String merchantId,
    required String customerId,
    int limit = 200,
  }) async {
    final rows = await _client
        .from('pos_debt_ledger')
        .select('id, kind, amount, note, sale_id, created_at')
        .eq('merchant_id', merchantId)
        .eq('customer_id', customerId)
        .order('id', ascending: false)
        .limit(limit);
    return (rows as List)
        .map((e) => PosDebtEntry.fromRow(Map<String, dynamic>.from(e as Map)))
        .toList();
  }
}

final posCustomersApiProvider = Provider<PosCustomersApi>(
  (ref) => PosCustomersApi(),
);
