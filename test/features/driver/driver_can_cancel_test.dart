import 'package:delwaqty/features/driver/presentation/pages/driver_delivery_detail_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('driverCanCancelDelivery', () {
    test('active deliveries stay cancellable', () {
      for (final s in [
        'pending',
        'assigned',
        'accepted',
        'arrived',
        'picked_up',
        'out_for_delivery',
      ]) {
        expect(driverCanCancelDelivery(s), isTrue, reason: s);
      }
    });

    test('delivered, completed and cancelled are not cancellable', () {
      for (final s in ['delivered', 'completed', 'cancelled']) {
        expect(driverCanCancelDelivery(s), isFalse, reason: s);
      }
    });
  });
}
