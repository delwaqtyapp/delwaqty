import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/order_live_map_section.dart';
import 'package:delwaqty/features/customer/ride/domain/entities/ride.dart';

void main() {
  test('map shows only with a driver and a live trip', () {
    expect(shouldShowLiveMap(RideStatus.matched, hasDriver: true), isTrue);
    expect(shouldShowLiveMap(RideStatus.inTrip, hasDriver: true), isTrue);
    expect(shouldShowLiveMap(RideStatus.searching, hasDriver: false), isFalse);
    expect(shouldShowLiveMap(RideStatus.completed, hasDriver: true), isFalse);
    expect(shouldShowLiveMap(RideStatus.cancelled, hasDriver: true), isFalse);
  });
}
