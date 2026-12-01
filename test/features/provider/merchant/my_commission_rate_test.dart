import 'package:delwaqty/features/provider/merchant/presentation/providers/my_commission_rate_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('rate formatting has no trailing zeros', () {
    expect(formatRatePercent(3), '3');
    expect(formatRatePercent(7.5), '7.5');
    expect(formatRatePercent(12.25), '12.25');
  });

  test('net example: 100 at 3% is 97', () {
    expect(netAfterCommission(100, 3), 97);
    expect(netAfterCommission(100, 7.5), 92.5);
    expect(netAfterCommission(100, 0), 100);
  });
}
