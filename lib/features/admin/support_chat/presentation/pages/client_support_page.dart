import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/chat_providers.dart';
import 'package:delwaqty/features/admin/support_chat/domain/entities/chat_room.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import 'dart:async';

import 'package:delwaqty/core/errors/app_error_text.dart';

class ClientSupportPage extends ConsumerStatefulWidget {
  const ClientSupportPage({super.key});

  @override
  ConsumerState<ClientSupportPage> createState() => _ClientSupportPageState();
}

class _ClientSupportPageState extends ConsumerState<ClientSupportPage> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final roomsAsync = ref.watch(customerMyRoomsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.support),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune_rounded),
            tooltip: l10n.chatPermissions,
            onPressed: () => context.push('/support/chat-permissions'),
          ),
        ],
      ),
      body: roomsAsync.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => PremiumEmptyState(
          art: GenieKind.error,
          icon: Icons.error_outline,
          title: l10n.error,
          message: appErrorText(context, e),
        ),
        data: (rooms) {
          if (rooms.isEmpty) {
            // The floating "start chat" button is the one entry point.
            return Center(
              child: PremiumEmptyState(
                art: GenieKind.support,
                icon: Icons.support_agent_outlined,
                title: l10n.noSupportRooms,
                message: l10n.startSupportChatDescription,
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: rooms.length,
            itemBuilder: (context, index) {
              final room = rooms[index];
              final refNum = room.referenceNumber;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AnimatedFadeIn(
                  child: GlassCard(
                    child: ListTile(
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.chat_bubble_rounded,
                          color: cs.primary,
                        ),
                      ),
                      // Full complaint reference, selectable/copyable and
                      // never truncated to a few letters.
                      title: SelectableText(
                        refNum == null
                            ? '${l10n.chatRoom} ${room.id}'
                            : '${l10n.complaintNo}: $refNum',
                        maxLines: 2,
                      ),
                      subtitle: Text(
                        room.isActive
                            ? (room.roomType == 'support'
                                  ? l10n.support
                                  : room.roomType)
                            : l10n.chatClosedLabel,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/support/room/${room.id}'),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _startNewChat,
        icon: const Icon(Icons.add_comment_rounded),
        label: Text(l10n.startChat),
      ),
    );
  }

  Future<void> _startNewChat() async {
    final authState = ref.read(authStateProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    if (user == null) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).loginRequired)),
      );
      return;
    }

    final originType = switch (ref.read(appFlavorProvider)) {
      AppFlavor.driver => 'driver',
      AppFlavor.provider => 'provider',
      AppFlavor.admin => 'admin',
      AppFlavor.customer => 'customer',
    };

    final room = ChatRoom(
      id: '',
      roomType: 'support',
      originType: originType,
      participantIds: [user.id],
      createdAt: DateTime.now(),
    );

    // One open support conversation at a time (owner report 2026-12-26): the
    // button used to create a brand-new room on every tap, so a customer
    // piled up open rooms and the admin saw the same person many times.
    final existing =
        ref.read(customerMyRoomsProvider).asData?.value ?? const <ChatRoom>[];
    for (final open in existing) {
      if (open.isActive && open.roomType == 'support') {
        unawaited(context.push('/support/room/${open.id}'));
        return;
      }
    }

    final repo = ref.read(chatRepositoryProvider);
    try {
      final created = await repo.createRoom(room);
      ref.invalidate(customerMyRoomsProvider);
      if (!mounted) return;
      // Open the new room immediately (shows its complaint reference number).
      unawaited(context.push('/support/room/${created.id}'));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(appErrorText(context, e))));
    }
  }
}
