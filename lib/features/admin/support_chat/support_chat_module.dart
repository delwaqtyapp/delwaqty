import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/pages/client_support_page.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/pages/chat_permissions_page.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/pages/support_chat_room_page.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class SupportChatModule extends FeatureModule {
  @override
  String get id => 'support_chat';

  @override
  String name(BuildContext context) => AppLocalizations.of(context).supportChat;

  @override
  IconData? get icon => Icons.chat_bubble_rounded;

  @override
  bool get isNavModule => false;

  @override
  int get navPriority => 84;

  /// Chat lives inside the side menu (design rule). Registering the entry
  /// here puts it in every drawer built from allDrawerEntries, not only the
  /// home header's hand-added copy; the home copy de-duplicates by id.
  @override
  List<DrawerEntry> get drawerEntries => [
    DrawerEntry(
      id: 'support_chat',
      label: (ctx) => AppLocalizations.of(ctx).supportChat,
      icon: Icons.chat_bubble_outline_rounded,
      badgeStream: (ref) => ref
          .watch(unreadSupportCountProvider)
          .whenOrNull(data: (count) => Stream.value(count)),
      onTap: (ctx, ref) {
        final guest = ref.read(authStateProvider) is AuthGuest;
        ctx.push(guest ? '/login' : '/support');
      },
    ),
  ];

  @override
  List<RouteBase> get standaloneRoutes => [
    GoRoute(
      path: '/support',
      builder: (context, state) => const ClientSupportPage(),
    ),
    GoRoute(
      path: '/support/room/:roomId',
      builder: (context, state) {
        final roomId = state.pathParameters['roomId']!;
        return SupportChatRoomPage(roomId: roomId);
      },
    ),
    GoRoute(
      path: '/support/chat-permissions',
      builder: (context, state) => const ChatPermissionsPage(),
    ),
  ];
}
