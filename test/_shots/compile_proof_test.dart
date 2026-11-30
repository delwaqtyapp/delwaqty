import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/delivery_proof/no_code_delivery_page.dart';
import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_card.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_delivery_detail_page.dart';
import 'package:delwaqty/features/customer/delivery/presentation/pages/delivery_tracking_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_deliveries_page.dart';

void main() {
  test('proof surface imports compile', () {
    expect(NoCodeDeliveryPage, isNotNull);
    expect(DeliveryProofCard, isNotNull);
    expect(DriverDeliveryDetailPage, isNotNull);
    expect(DeliveryTrackingPage, isNotNull);
    expect(AdminDeliveriesPage, isNotNull);
  });
}
