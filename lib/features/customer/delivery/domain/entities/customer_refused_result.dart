/// The answer to captain_report_customer_refused (1274; 849 before it).
///
/// Three of these codes are states the captain has to see, not errors: the
/// report was recorded, it was already recorded earlier, or the delivery is
/// proven and a refusal cannot be filed at all. Everything else is a refusal
/// the screen shows as a failure.
///
/// No money is computed here: the fee, the refund and the captain's amount are
/// the server's own numbers, carried through as they came back.
class CustomerRefusedResult {
  const CustomerRefusedResult({
    required this.code,
    this.recorded = false,
    this.alreadyReported = false,
    this.deliveryProven = false,
    this.feeCollected = false,
    this.refunded = 0,
    this.deliveryFeeKept = 0,
    this.captainAmount = 0,
    this.commissionDebt = 0,
  });

  /// OK, ALREADY_REPORTED, DELIVERY_PROVEN, or one of the refusals the server
  /// answers with: UNAUTHENTICATED, INVALID_REQUEST, NOTE_TOO_LONG, NOT_FOUND,
  /// FORBIDDEN, NO_RIDE, NOT_REFUSABLE, INVALID_STATE, FEE_COLLECTION_REQUIRED.
  final String code;
  final bool recorded;
  final bool alreadyReported;
  final bool deliveryProven;

  /// What the captain answered: whether he collected the delivery fee in cash
  /// at the door. Only he knows, which is why the server asks instead of
  /// guessing, and it pays him differently on each answer.
  final bool feeCollected;
  final double refunded;
  final double deliveryFeeKept;

  /// What this refusal is worth to the captain: the whole fee when the platform
  /// guarantees it because the customer did not pay, or the fee less the
  /// platform commission when he collected it in cash.
  final double captainAmount;

  /// The platform commission posted to his wallet as a debt, taken at his next
  /// top-up. Zero when the platform paid the fee itself.
  final double commissionDebt;

  static double _money(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('${value ?? ''}') ?? 0;
  }

  factory CustomerRefusedResult.fromRow(Map<String, dynamic> row) {
    final code = (row['code'] ?? '').toString();
    final ok = row['ok'] == true;
    return CustomerRefusedResult(
      code: code,
      recorded: ok && code == 'OK',
      alreadyReported: code == 'ALREADY_REPORTED',
      deliveryProven: code == 'DELIVERY_PROVEN',
      feeCollected: row['fee_collected'] == true,
      refunded: _money(row['refunded']),
      deliveryFeeKept: _money(row['delivery_fee_kept']),
      captainAmount: _money(row['captain_amount']),
      commissionDebt: _money(row['commission_debt']),
    );
  }
}
