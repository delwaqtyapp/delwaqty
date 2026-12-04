import 'package:delwaqty/features/admin/support_chat/domain/entities/chat_message.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/chat_providers.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage _msg(String id, int seconds) => ChatMessage(
  id: id,
  roomId: 'r1',
  senderId: 'u1',
  senderType: 'user',
  message: 'message $id',
  createdAt: DateTime.utc(2026, 12, 4, 10, 0, seconds),
);

void main() {
  group('mergeChatPages', () {
    test('older page goes in front of the live window, in order', () {
      final merged = mergeChatPages(
        older: [_msg('001', 1), _msg('002', 2)],
        live: [_msg('003', 3), _msg('004', 4)],
      );
      expect([for (final m in merged) m.id], ['001', '002', '003', '004']);
    });

    test('a message at the seam appearing in both lists is kept once', () {
      final merged = mergeChatPages(
        older: [_msg('001', 1), _msg('002', 2)],
        live: [_msg('002', 2), _msg('003', 3)],
      );
      expect([for (final m in merged) m.id], ['001', '002', '003']);
    });

    test('empty older page leaves the live window untouched', () {
      final merged = mergeChatPages(older: const [], live: [_msg('003', 3)]);
      expect([for (final m in merged) m.id], ['003']);
    });

    test('empty live window leaves the older page untouched', () {
      final merged = mergeChatPages(older: [_msg('001', 1)], live: const []);
      expect([for (final m in merged) m.id], ['001']);
    });
  });
}
