import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/open_order_chat.dart';

void main() {
  test('merchant chat entry follows order status', () {
    expect(showOrderChatForStatus('pending'), isFalse);
    expect(showOrderChatForStatus('cancelled'), isFalse);
    expect(showOrderChatForStatus('confirmed'), isTrue);
    expect(showOrderChatForStatus('delivered'), isTrue);
  });
  test('driver chat entry only once a driver is on the ride', () {
    expect(showDriverChatForStatus('searching'), isFalse);
    expect(showDriverChatForStatus('requested'), isFalse);
    expect(showDriverChatForStatus('cancelled'), isFalse);
    for (final s in ['matched', 'arrived', 'inTrip', 'completed']) {
      expect(showDriverChatForStatus(s), isTrue);
    }
  });
}
