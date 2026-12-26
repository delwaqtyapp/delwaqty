import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/support_chat/presentation/chat_bubble_side.dart';

void main() {
  group('isOwnChatBubble', () {
    test('another admin\'s reply is never the reader\'s own bubble', () {
      expect(
        isOwnChatBubble(
          messageSenderId: 'admin-b',
          currentUserId: 'admin-a',
          messageFromAdminSide: true,
          readerInAdminPanel: true,
        ),
        isFalse,
      );
    });

    test('the owner\'s admin reply is his own bubble in the admin panel', () {
      expect(
        isOwnChatBubble(
          messageSenderId: 'owner',
          currentUserId: 'owner',
          messageFromAdminSide: true,
          readerInAdminPanel: true,
        ),
        isTrue,
      );
    });

    test('the owner\'s customer-side message is the peer bubble in the admin '
        'panel', () {
      expect(
        isOwnChatBubble(
          messageSenderId: 'owner',
          currentUserId: 'owner',
          messageFromAdminSide: false,
          readerInAdminPanel: true,
        ),
        isFalse,
      );
    });

    test('the owner\'s customer-side message is his own bubble in the customer '
        'app', () {
      expect(
        isOwnChatBubble(
          messageSenderId: 'owner',
          currentUserId: 'owner',
          messageFromAdminSide: false,
          readerInAdminPanel: false,
        ),
        isTrue,
      );
    });

    test('the owner\'s admin reply is the peer bubble in the customer app', () {
      expect(
        isOwnChatBubble(
          messageSenderId: 'owner',
          currentUserId: 'owner',
          messageFromAdminSide: true,
          readerInAdminPanel: false,
        ),
        isFalse,
      );
    });

    test('a customer\'s own message and the admin reply land on opposite '
        'sides', () {
      final mine = isOwnChatBubble(
        messageSenderId: 'customer-1',
        currentUserId: 'customer-1',
        messageFromAdminSide: false,
        readerInAdminPanel: false,
      );
      final theirs = isOwnChatBubble(
        messageSenderId: 'admin-1',
        currentUserId: 'customer-1',
        messageFromAdminSide: true,
        readerInAdminPanel: false,
      );
      expect(mine, isTrue);
      expect(theirs, isFalse);
    });

    test('an empty id is never the reader\'s own bubble', () {
      expect(
        isOwnChatBubble(
          messageSenderId: '',
          currentUserId: '',
          messageFromAdminSide: false,
          readerInAdminPanel: false,
        ),
        isFalse,
      );
    });
  });

  group('messageClaimsAdminSide', () {
    test('an explicit customer claim wins over an admin users row', () {
      expect(
        messageClaimsAdminSide(
          isFromAdmin: false,
          senderType: 'customer',
          resolvedRole: 'admin',
        ),
        isFalse,
      );
    });

    test('an explicit admin claim is the admin side', () {
      expect(
        messageClaimsAdminSide(
          isFromAdmin: true,
          senderType: 'admin',
          resolvedRole: 'customer',
        ),
        isTrue,
      );
    });

    test('a claimless admin reply falls back to the resolved role', () {
      expect(
        messageClaimsAdminSide(
          isFromAdmin: false,
          senderType: '',
          resolvedRole: 'admin',
        ),
        isTrue,
      );
    });

    test('a claimless customer message falls back to the resolved role', () {
      expect(
        messageClaimsAdminSide(
          isFromAdmin: false,
          senderType: '',
          resolvedRole: 'customer',
        ),
        isFalse,
      );
    });
  });
}
