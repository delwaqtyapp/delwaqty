/// The answer to captain_report_customer_refused (849).
///
/// Three of these codes are states the captain has to see, not errors: the
/// report was recorded, it was already recorded earlier, or the delivery is
/// proven and a refusal cannot be filed at all. Everything else is a refusal
/// the screen shows as a failure.
///
/// No money is computed here: the fee, the refund and the compensation are the
/// server's own numbers, carried through as they came back.
///
/// 1344 splits the captain's fee into paid and held. Held is not a smaller
/// payment and not a failure: the report stands, the trip is his, and the fee
/// waits for someone to decide whether the delivery was really refused at the
/// door. The screen must not promise the money while it is held, so the two
/// flags come through as states rather than as an amount.
class CustomerRefusedResult {
  const CustomerRefusedResult({
    required this.code,
    this.recorded = false,
    this.alreadyReported = false,
    this.deliveryProven = false,
    this.feeCollected = false,
    this.refunded = 0,
    this.deliveryFeeKept = 0,
    this.captainCompensation = 0,
    this.captainFeePaid = false,
    this.captainFeeHeld = false,
  });

  /// OK, ALREADY_REPORTED, DELIVERY_PROVEN, or one of the refusals the server
  /// answers with: UNAUTHENTICATED, INVALID_REQUEST, NOTE_TOO_LONG, NOT_FOUND,
  /// FORBIDDEN, NO_RIDE, NOT_REFUSABLE, INVALID_STATE.
  final String code;
  final bool recorded;
  final bool alreadyReported;
  final bool deliveryProven;

  /// Whether the customer had paid, so the fee could be kept and the goods
  /// refunded. When they had not paid, nothing is collected and the fact is
  /// recorded, which the server reports as false here.
  final bool feeCollected;
  final double refunded;
  final double deliveryFeeKept;
  final double captainCompensation;

  /// The fee was posted to the captain's ledger for this trip.
  final bool captainFeePaid;

  /// The fee is held: nothing was posted, and an admin decides later. The
  /// server sends this instead of a paid amount, never alongside one.
  final bool captainFeeHeld;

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
      captainCompensation: _money(row['captain_compensation']),
      captainFeePaid: row['captain_fee_paid'] == true,
      captainFeeHeld: row['captain_fee_held'] == true,
    );
  }
}
