// Phone button in chat rooms: only order rooms, only while the room is open,
// and only when the server offers a real peer number (521).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/admin/support_chat/data/order_chat_api.dart';
import 'package:delwaqty/features/admin/support_chat/domain/entities/chat_message.dart';
import 'package:delwaqty/features/admin/support_chat/domain/entities/chat_room.dart';
import 'package:delwaqty/features/admin/support_chat/domain/repositories/chat_repository.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/chat_providers.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/pages/support_chat_room_page.dart';

class _Repo extends Mock implements ChatRepository {}

class _Auth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(id: 'me', email: 'a@b.c', createdAt: DateTime(2026, 1, 1)),
  );
}

ChatRoom _room({required String type, bool active = true}) => ChatRoom(
  id: 'r1',
  roomType: type,
  participantIds: const ['me', 'p1'],
  referenceNumber: 'DWQ-1148',
  createdAt: DateTime(2026, 12, 3),
  isActive: active,
  status: active ? 'open' : 'closed',
);

ChatMessage _m(String id) => ChatMessage(
  id: id,
  roomId: 'r1',
  senderId: 'p1',
  senderType: 'provider',
  message: 'اهلا',
  createdAt: DateTime(2026, 12, 3, 15, 20),
);

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.llfbandit.record/messages'),
          (_) async => null,
        );
  });

  Future<void> pumpRoom(
    WidgetTester tester, {
    required ChatRoom room,
    String? phone,
  }) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repo = _Repo();
    when(() => repo.markAsRead(any())).thenAnswer((_) async {});
    when(() => repo.getChatPermissions()).thenAnswer((_) async => {});
    when(() => repo.getRoomUser(any()))
        .thenAnswer((_) async => {'full_name': 'Mahmoud', 'role': 'provider'});
    when(() => repo.typingStream(any())).thenAnswer((_) => Stream.value(false));
    final msgs = [_m('m1')];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_Auth.new),
          appFlavorProvider.overrideWith((_) => AppFlavor.admin),
          chatRepositoryProvider.overrideWithValue(repo),
          chatMessagesProvider('r1').overrideWith((_) => Stream.value(msgs)),
          chatRoomProvider('r1').overrideWith((_) async => room),
          chatRoomStreamProvider('r1').overrideWith((_) => Stream.value(room)),
          orderRoomPhoneProvider(('r1', true)).overrideWith((_) async => phone),
          orderRoomPhoneProvider(('r1', false)).overrideWith((_) async => null),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('ar'),
          home: SupportChatRoomPage(roomId: 'r1'),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  testWidgets('open order room with a peer number shows the phone button', (
    tester,
  ) async {
    await pumpRoom(
      tester,
      room: _room(type: 'order'),
      phone: '+20100',
    );
    expect(find.byIcon(Icons.phone_forwarded_rounded), findsOneWidget);
  });

  testWidgets('open order room without a peer number hides the phone button', (
    tester,
  ) async {
    await pumpRoom(tester, room: _room(type: 'order'), phone: null);
    expect(find.byIcon(Icons.phone_forwarded_rounded), findsNothing);
  });

  testWidgets('closed order room hides the phone button', (tester) async {
    await pumpRoom(tester, room: _room(type: 'order', active: false));
    expect(find.byIcon(Icons.phone_forwarded_rounded), findsNothing);
  });

  testWidgets('support room never shows the phone button', (tester) async {
    await pumpRoom(
      tester,
      room: _room(type: 'support'),
      phone: '+20100',
    );
    expect(find.byIcon(Icons.phone_forwarded_rounded), findsNothing);
  });
}
