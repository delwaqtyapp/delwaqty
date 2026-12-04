import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/domain/services/merchant_open_now.dart';

void main() {
  group('merchantOpenNow', () {
    test('closed flag stays closed whatever the schedule says', () {
      expect(merchantOpenNow(isOpenFlag: false, scheduleOpen: true), isFalse);
      expect(
        merchantOpenNow(isOpenFlag: false, scheduleOpen: false),
        isFalse,
      );
      expect(merchantOpenNow(isOpenFlag: false, scheduleOpen: null), isFalse);
    });

    test('open flag + open schedule is open', () {
      expect(merchantOpenNow(isOpenFlag: true, scheduleOpen: true), isTrue);
    });

    test('open flag + closed schedule is closed (the V3-001 night case)', () {
      expect(merchantOpenNow(isOpenFlag: true, scheduleOpen: false), isFalse);
    });

    test('no schedule rows leaves the flag deciding (398 unconstrained)', () {
      expect(merchantOpenNow(isOpenFlag: true, scheduleOpen: null), isTrue);
    });
  });
}
