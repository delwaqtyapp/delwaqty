/// What the server says the captain can take: migration 851's
/// account_wallet_balances, read through my_wallet_summary.
///
/// The dashboard card used to print get_driver_performance.balance under the
/// "available" label. That sum carries his compensations and subtracts nothing
/// for the commission he owes, so it was bigger than the money he can take and
/// silent about the debt. [available] is the one number the withdraw button
/// agrees with.
class DriverWalletSummary {
  const DriverWalletSummary({
    required this.available,
    required this.dues,
    required this.owedToYou,
    required this.earnings,
    required this.compensations,
    required this.duesKnown,
    this.currency = 'EGP',
  });

  factory DriverWalletSummary.fromJson(Map<String, dynamic> json) {
    double? money(Object? v) => v is num ? v.toDouble() : null;
    return DriverWalletSummary(
      // NULL, not 0: the server returns no headline while his dues are not
      // final, and a zero would tell him he has nothing when we do not know.
      available: money(json['available']),
      dues: money(json['dues']) ?? 0,
      owedToYou: money(json['owed_to_you']) ?? 0,
      earnings: money(json['earnings']) ?? 0,
      compensations: money(json['compensations']) ?? 0,
      duesKnown: json['dues_known'] != false,
      currency: json['currency'] as String? ?? 'EGP',
    );
  }

  /// Null when the server cannot say yet (an order is delivered but its
  /// commission row has not landed). Never negative.
  final double? available;

  /// Commission he owes the platform. The card shows it only when it is above
  /// zero, so a clean account does not read as a warning.
  final double dues;
  final double owedToYou;
  final double earnings;
  final double compensations;
  final bool duesKnown;
  final String currency;

  bool get owesPlatform => dues > 0;
}
