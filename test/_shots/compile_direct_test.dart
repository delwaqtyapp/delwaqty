import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/merchant/merchant_module.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/order_tracking_page.dart';

void main() {
  test('route imports compile', () {
    expect(MerchantModule, isNotNull);
    expect(DriverModule, isNotNull);
    expect(OrderTrackingPage, isNotNull);
  });
}
