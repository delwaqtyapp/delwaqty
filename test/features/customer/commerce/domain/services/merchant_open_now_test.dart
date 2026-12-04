import 'package:delwaqty/features/customer/commerce/domain/services/merchant_open_now.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('merchantOpenNow', () {
    test('closed flag stays closed whatever the schedule says', () {
      expect(
        merchantOpenNow(
          isOpenFlag: false,
          address: 'Cairo',
          scheduleOpen: true,
        ),
        isFalse,
      );
      expect(
        merchantOpenNow(
          isOpenFlag: false,
          address: 'Cairo',
          scheduleOpen: false,
        ),
        isFalse,
      );
      expect(
        merchantOpenNow(
          isOpenFlag: false,
          address: 'Cairo',
          scheduleOpen: null,
        ),
        isFalse,
      );
    });

    test('open flag + address + open schedule is open', () {
      expect(
        merchantOpenNow(isOpenFlag: true, address: 'Cairo', scheduleOpen: true),
        isTrue,
      );
    });

    test('open flag + closed schedule is closed (the V3-001 night case)', () {
      expect(
        merchantOpenNow(
          isOpenFlag: true,
          address: 'Cairo',
          scheduleOpen: false,
        ),
        isFalse,
      );
    });

    test('no schedule rows leaves the flag deciding (398 unconstrained)', () {
      // The V3-001 schedule overlay is not on master yet: null still means
      // unconstrained, NOT closed. The schedule half of V3-003 flips this
      // branch when the overlay lands.
      expect(
        merchantOpenNow(isOpenFlag: true, address: 'Cairo', scheduleOpen: null),
        isTrue,
      );
    });

    test('no address means not open (V3-003: incomplete shop)', () {
      expect(
        merchantOpenNow(isOpenFlag: true, address: null, scheduleOpen: true),
        isFalse,
      );
      expect(
        merchantOpenNow(isOpenFlag: true, address: '   ', scheduleOpen: true),
        isFalse,
      );
    });
  });
}
