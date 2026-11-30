import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/order_chat_buttons.dart';

void main() {
  test('chat entry hidden for pending and cancelled orders', () {
    expect(showMerchantChat(OrderStatus.pending), isFalse);
    expect(showMerchantChat(OrderStatus.cancelled), isFalse);
    expect(showMerchantChat(OrderStatus.confirmed), isTrue);
    expect(showMerchantChat(OrderStatus.delivered), isTrue);
  });
}
