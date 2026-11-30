import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/admin/support_chat/data/order_chat_api.dart';
import 'package:delwaqty/features/admin/support_chat/domain/entities/chat_room.dart';

void main() {
  closeRpcTests();
  group('extractOrderChatCode', () {
    test('reads each 521 code from a Postgrest message', () {
      for (final c in orderChatCodes) {
        expect(extractOrderChatCode(PostgrestException(message: c)), c);
      }
    });
    test('own exception and unknown errors', () {
      expect(
        extractOrderChatCode(const OrderChatException('INVALID_RATING')),
        'INVALID_RATING',
      );
      expect(extractOrderChatCode(Exception('boom')), isNull);
    });
  });

  group('orderRoomPhone', () {
    test('hidden when closed', () {
      expect(
        orderRoomPhone({'phone_hidden': true, 'other_phone': '0100'}),
        isNull,
      );
    });
    test('null when the other person has no phone (no support fallback)', () {
      expect(
        orderRoomPhone({
          'phone_hidden': false,
          'other_phone': '0199',
          'support_phone': '0199',
        }),
        isNull,
      );
      expect(
        orderRoomPhone({'phone_hidden': false, 'other_phone': null}),
        isNull,
      );
      expect(orderRoomPhone(null), isNull);
    });
    test('returns the other side phone while open', () {
      expect(
        orderRoomPhone({
          'phone_hidden': false,
          'other_phone': '0100',
          'support_phone': '0199',
        }),
        '0100',
      );
    });
  });

  test('ChatRoom reads order chat fields', () {
    final r = ChatRoom.fromJson({
      'id': 'r',
      'room_type': 'order',
      'participant_ids': ['a', 'b'],
      'order_chat_kind': 'delivery',
      'closed_reason': 'auto_no_rating',
      'created_at': '2026-11-30T10:00:00Z',
    });
    expect(r.orderChatKind, 'delivery');
    expect(r.closedReason, 'auto_no_rating');
  });
}

void closeRpcTests() {
  group('orderChatCloseRpc', () {
    test('admin on an order room uses close_support_chat', () {
      expect(
        orderChatCloseRpc(isAdmin: true, isOrderRoom: true),
        'close_support_chat',
      );
    });
    test('merchant/driver lock button uses order_chat_close', () {
      expect(
        orderChatCloseRpc(isAdmin: false, isOrderRoom: true),
        'order_chat_close',
      );
    });
    test('non order rooms keep the legacy path', () {
      expect(orderChatCloseRpc(isAdmin: true, isOrderRoom: false), isNull);
    });
  });
  group('raw server messages', () {
    test('Not authorized -> FORBIDDEN', () {
      expect(
        extractOrderChatCode(PostgrestException(message: 'Not authorized')),
        'FORBIDDEN',
      );
    });
    test('Room not found -> NOT_FOUND', () {
      expect(
        extractOrderChatCode(PostgrestException(message: 'Room not found')),
        'NOT_FOUND',
      );
      expect(
        extractOrderChatCode(PostgrestException(message: 'ORDER_NOT_FOUND')),
        'NOT_FOUND',
      );
    });
    test('closed-room send error -> ORDER_CHAT_CLOSED', () {
      expect(
        extractOrderChatCode(
          PostgrestException(message: 'chat room is closed'),
        ),
        'ORDER_CHAT_CLOSED',
      );
    });
  });
}
