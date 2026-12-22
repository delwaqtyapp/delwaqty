import 'package:delwaqty/core/utils/money_format.dart';

class DeliveryPricingModel {
  const DeliveryPricingModel({
    required this.serviceType,
    required this.baseFee,
    required this.perKm,
    this.perKg = 0,
    required this.minimumFee,
    this.priorityMultiplier = 1.0,
    this.expressMultiplier = 1.5,
    this.currency = 'EGP',
  });

  final String serviceType;
  final double baseFee;
  final double perKm;
  final double perKg;
  final double minimumFee;
  final double priorityMultiplier;
  final double expressMultiplier;
  final String currency;

  double calculateFee(
    double distanceKm, {
    double weightKg = 1.0,
    String priority = 'standard',
  }) {
    var fee = baseFee + (perKm * distanceKm) + (perKg * weightKg);
    var multiplier = 1.0;
    if (priority == 'priority') {
      multiplier = priorityMultiplier;
    } else if (priority == 'express') {
      multiplier = expressMultiplier;
    }
    fee *= multiplier;
    if (fee < minimumFee) fee = minimumFee;
    // The server rounds `numeric` with round(x, 2), halves away from zero.
    // `double.parse(fee.toStringAsFixed(2))` rounded the binary double and
    // charged a piastre less on an exact half.
    return roundMoney(fee, currency: currency);
  }
}
