import 'package:delwaqty/features/customer/driver/domain/entities/driver_stats.dart';
import 'package:delwaqty/features/driver/presentation/widgets/daily_target_card.dart';
import 'package:flutter_test/flutter_test.dart';

DriverEarning _e(String type, double amount, DateTime at) => DriverEarning(
  id: '$type$amount${at.hour}',
  type: type,
  amount: amount,
  currency: 'EGP',
  createdAt: at,
);

void main() {
  test('todayEarnings sums only positive earned types from today', () {
    final now = DateTime(2026, 11, 30, 15);
    final rows = [
      _e('trip', 40, DateTime(2026, 11, 30, 9)),
      _e('tip', 10, DateTime(2026, 11, 30, 12)),
      _e('bonus', 5, DateTime(2026, 11, 30, 13)),
      _e('withdrawal', -100, DateTime(2026, 11, 30, 14)),
      _e('adjustment', 20, DateTime(2026, 11, 30, 14)),
      _e('trip', 99, DateTime(2026, 11, 29, 23)),
    ];
    expect(todayEarnings(rows, now), 55);
  });

  test('todayEarnings is zero with no rows', () {
    expect(todayEarnings(const [], DateTime(2026, 11, 30)), 0);
  });
}
