import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;

import 'package:delwaqty/shared/widgets/genie_art.dart';

import 'dart:async';

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' as intl;
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/utils/avatar_initial.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/chat_providers.dart';
import 'package:delwaqty/features/admin/support_chat/data/order_chat_api.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/order_chat_text.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/widgets/order_chat_actions.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/chat_origin_helpers.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/widgets/chat_media_bubbles.dart';
import 'package:delwaqty/features/admin/support_chat/domain/entities/chat_message.dart';
import 'package:delwaqty/features/admin/support_chat/domain/entities/chat_room.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class SupportChatRoomPage extends ConsumerStatefulWidget {
  const SupportChatRoomPage({super.key, required this.roomId});
  final String roomId;

  @override
  ConsumerState<SupportChatRoomPage> createState() =>
      _SupportChatRoomPageState();
}

class _SupportChatRoomPageState extends ConsumerState<SupportChatRoomPage> {
  final _messageController = TextEditingController();
  final _focusNode = FocusNode();
  final _scrollController = ScrollController();
  final _picker = ImagePicker();
  final _recorder = AudioRecorder();
  Timer? _typingDebounce;
  DateTime? _lastTypingSentAt;
  bool _typingSent = false;
  bool _initialScrollDone = false;
  bool _isRecording = false;
  bool _isSendingMedia = false;
  bool _isSearching = false;
  bool _muted = false;
  bool _recordWillCancel = false;
  DateTime? _recordStartedAt;
  Timer? _recordTicker;
  Duration _recordElapsed = Duration.zero;
  final _searchController = TextEditingController();
  String _searchQuery = '';

  String get _muteKey => 'chat_muted_${widget.roomId}';

  @override
  void initState() {
    super.initState();
    // Swap the mic button for a send button once there is text.
    _messageController.addListener(() => setState(() {}));
    SharedPreferences.getInstance()
        .then((prefs) {
          if (mounted)
            setState(() => _muted = prefs.getBool(_muteKey) ?? false);
        })
        .catchError((Object _) {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToBottom();
      _maybeSendWelcome();
      final uid = _currentUser()?.id;
      if (uid != null) {
        unawaited(ref.read(chatRepositoryProvider).markAsRead(widget.roomId));
      }
    });
  }

  Future<void> _launchDirectPhoneCall() async {
    try {
      final res = await Supabase.instance.client.rpc(
        'get_support_room_contact',
        params: {'p_room_id': widget.roomId},
      );
      final map = res is Map ? Map<String, dynamic>.from(res) : null;
      // Order chats (521): the other side's number only, and only while the
      // chat is open. Never the support number as a stand-in.
      final phone = (orderRoomPhone(map) ?? '').toString().replaceAll(
        RegExp(r'[^\d+]'),
        '',
      );
      if (phone.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(content: Text(AppLocalizations.of(context).errorNotFound)),
          );
        }
        return;
      }
      await launchUrl(
        Uri(scheme: 'tel', path: phone),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  @override
  void dispose() {
    _typingDebounce?.cancel();
    if (_typingSent) {
      final uid = _currentUser()?.id;
      if (uid != null) {
        ref
            .read(chatRepositoryProvider)
            .setTyping(roomId: widget.roomId, userId: uid, isTyping: false)
            .catchError((Object _) {});
      }
    }
    _recordTicker?.cancel();
    _messageController.dispose();
    _searchController.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    _recorder.dispose();
    super.dispose();
  }

  bool _nearBottom() {
    if (!_scrollController.hasClients) return true;
    final p = _scrollController.position;
    return p.maxScrollExtent - p.pixels < 200;
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  bool _sessionIsAdminPanel() => ref.read(isAdminAppProvider);

  // Sender identity is the RUNNING APP flavor: the admin panel is always
  // 'admin'; the driver/provider apps report 'driver'/'provider' instead of the
  // old generic 'customer', so the admin panel knows exactly who is talking.
  String _selfSenderType() {
    if (_sessionIsAdminPanel()) return 'admin';
    final flavor = ref.read(appFlavorProvider);
    return switch (flavor) {
      AppFlavor.driver => 'driver',
      AppFlavor.provider => 'provider',
      AppFlavor.admin => 'admin',
      AppFlavor.customer => 'customer',
    };
  }

  // Per-bubble role label: prefers the message's own sender_type when present,
  // falling back to the legacy isFromAdmin/admin-vs-customer split.
  String _senderRoleLabel(String effectiveRole, AppLocalizations l10n) {
    switch (effectiveRole) {
      case 'admin':
        return l10n.adminLabel;
      case 'driver':
        return l10n.chatOriginDriver;
      case 'provider':
        return l10n.chatOriginProvider;
      case 'customer':
        return l10n.customerLabel;
      default:
        return l10n.customerLabel;
    }
  }

  String _resolveEffectiveRole(
    ChatMessage msg,
    Map<String, dynamic> senderProfile,
  ) {
    final metaRole = (msg.metaData?['sender_role'] as String?)?.trim() ?? '';
    final rawType = metaRole.isNotEmpty ? metaRole : msg.senderType.trim();

    // Security (crown spoofing): the sender's real role on their users row is
    // authoritative. Client-written meta (sender_role / sender_type) can only
    // downgrade it, never claim admin.
    final dbRole = (senderProfile['role'] as String?)?.trim() ?? '';
    final dbType = (senderProfile['user_type'] as String?)?.trim() ?? '';
    if (dbRole.isNotEmpty || dbType.isNotEmpty) {
      if (const {
        'admin',
        'owner',
        'super_admin',
        'country_admin',
        'governorate_admin',
        'center_admin',
        'village_admin',
      }.contains(dbRole)) {
        return 'admin';
      }
      if (dbRole == 'driver' ||
          dbRole == 'delivery' ||
          dbType == 'driver' ||
          dbType == 'delivery') {
        return 'driver';
      }
      if (dbRole == 'merchant' ||
          dbRole == 'provider' ||
          dbType == 'merchant' ||
          dbType == 'provider') {
        return 'provider';
      }
      return 'customer';
    }

    // The sender's users row is not readable for this viewer (RLS: users is
    // self+admin), so the stored claims are all we have. They are safe to
    // trust because migration 620 clamps them server-side on insert: a
    // non-admin can never store an admin claim.
    if (rawType == 'admin' || msg.isFromAdmin) return 'admin';
    if (rawType == 'driver' || rawType == 'delivery') return 'driver';
    if (rawType == 'provider' || rawType == 'merchant') return 'provider';
    return 'customer';
  }

  String _resolveCurrentUserName(User? user) {
    if (user == null) return '';
    final full = user.fullName?.trim() ?? '';
    if (full.isNotEmpty) return full;
    final uname = user.username?.trim() ?? '';
    if (uname.isNotEmpty) return uname;
    if (user.email.isNotEmpty) return user.email.split('@').first;
    return '';
  }

  bool _isRoomActive() {
    final live = ref.read(chatRoomStreamProvider(widget.roomId));
    if (live.hasValue) return live.value?.isActive ?? true;
    final fetched = ref.read(chatRoomProvider(widget.roomId));
    return fetched.asData?.value.isActive ?? true;
  }

  Future<void> _notifyTyping(AppLocalizations l10n) {
    _typingDebounce?.cancel();
    final user = _currentUser();
    if (user == null) return Future.value();
    final repo = ref.read(chatRepositoryProvider);
    // Send "typing" at most once every 3 seconds, not on every keystroke.
    final now = DateTime.now();
    final last = _lastTypingSentAt;
    Future<void> t = Future.value();
    if (!_typingSent || last == null || now.difference(last).inSeconds >= 3) {
      _typingSent = true;
      _lastTypingSentAt = now;
      t = repo
          .setTyping(roomId: widget.roomId, userId: user.id, isTyping: true)
          .catchError((Object _) {});
    }
    _typingDebounce = Timer(const Duration(milliseconds: 2000), () {
      final users2 = _currentUser();
      if (users2 == null || !_typingSent) return;
      _typingSent = false;
      _lastTypingSentAt = null;
      ref
          .read(chatRepositoryProvider)
          .setTyping(roomId: widget.roomId, userId: users2.id, isTyping: false)
          .catchError((Object _) {});
    });
    return t;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final authState = ref.watch(authStateProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    final isAdminPanel = _sessionIsAdminPanel();
    final messagesAsync = ref.watch(chatMessagesProvider(widget.roomId));
    final roomAsync = ref.watch(chatRoomProvider(widget.roomId));
    final roomLiveAsync = ref.watch(chatRoomStreamProvider(widget.roomId));
    final isRoomActive =
        roomLiveAsync.asData?.value.isActive ??
        roomAsync.asData?.value.isActive ??
        true;
    final permissionsAsync = ref.watch(chatPermissionsProvider);
    final permissions = permissionsAsync.asData?.value ?? <String, dynamic>{};
    final voiceEnabled = permissions['chat_voice_enabled'] as bool? ?? true;
    final mediaEnabled = permissions['chat_media_enabled'] as bool? ?? true;

    ref.listen(chatMessagesProvider(widget.roomId), (prev, next) {
      next.whenData((msgs) {
        if (msgs.isNotEmpty) {
          final msg = msgs.last;
          final prevMsgs = prev?.asData?.value;
          final isNew =
              prevMsgs == null ||
              prevMsgs.length != msgs.length ||
              (prevMsgs.isNotEmpty && prevMsgs.last.id != msg.id);
          if (isNew) {
            // Follow new messages only when the reader is already near the
            // bottom or wrote the message; never on a plain refresh.
            if (msg.senderId == user?.id || _nearBottom()) _scrollToBottom();
            if (user != null && msg.senderId != user.id && !msg.isRead) {
              unawaited(
                ref.read(chatRepositoryProvider).markAsRead(widget.roomId),
              );
            }
          }
        }
      });
    });

    final roomVal = roomLiveAsync.asData?.value ?? roomAsync.asData?.value;
    final referenceNumber = roomVal?.referenceNumber;
    final peerIds =
        roomVal?.participantIds
            .where((id) => id.isNotEmpty && id != user?.id)
            .toList() ??
        const <String>[];
    final peerProfile = peerIds.isNotEmpty
        ? (ref.watch(chatRoomUserProvider(peerIds.first)).asData?.value ??
              const <String, dynamic>{})
        : const <String, dynamic>{};
    final peerName = (peerProfile['full_name'] as String?)?.trim() ?? '';
    final isOrderRoom = roomVal?.roomType == 'order';
    final flavor = ref.read(appFlavorProvider);
    final isCustomerSide = !isAdminPanel && flavor == AppFlavor.customer;
    final canCloseOrderChat =
        isOrderRoom &&
        isRoomActive &&
        !isAdminPanel &&
        (flavor == AppFlavor.provider || flavor == AppFlavor.driver);

    final title = peerName.isNotEmpty
        ? peerName
        : (referenceNumber?.isEmpty ?? true
              ? '${l10n.chatRoom} #${widget.roomId.length >= 6 ? widget.roomId.substring(0, 6) : widget.roomId}'
              : referenceNumber ?? '');
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.chatBrandPurple,
              child: Text(
                safeInitial(peerName.isNotEmpty ? peerName : referenceNumber),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (peerName.isNotEmpty &&
                      (referenceNumber?.isNotEmpty ?? false))
                    Text(
                      referenceNumber!,
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else if (peerName.isNotEmpty ||
                      (referenceNumber?.isNotEmpty ?? false))
                    Text(
                      l10n.chatRoom,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          // Order chats hide phones once closed (521).
          if (isOrderRoom &&
              (isRoomActive &&
                  ref
                          .watch(
                            orderRoomPhoneProvider((
                              widget.roomId,
                              isRoomActive,
                            )),
                          )
                          .value !=
                      null))
            IconButton(
              icon: const Icon(Icons.phone_forwarded_rounded),
              tooltip: l10n.phone,
              onPressed: _launchDirectPhoneCall,
            ),
          if (_muted)
            Tooltip(
              message: l10n.chatMuted,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Icon(Icons.notifications_off_outlined, size: 20),
              ),
            ),
          IconButton(
            key: const ValueKey('chatOptions'),
            icon: const Icon(Icons.more_vert_rounded),
            tooltip: l10n.more,
            onPressed: () => _showOptionsSheet(
              l10n,
              isAdminPanel: isAdminPanel,
              canCloseOrderChat: canCloseOrderChat,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isSearching)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TextField(
                controller: _searchController,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: l10n.chatSearchInChat,
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(() {
                      _isSearching = false;
                      _searchQuery = '';
                      _searchController.clear();
                    }),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                ),
                onChanged: (v) => setState(() => _searchQuery = v.trim()),
              ),
            ),
          if (roomAsync.asData?.value != null)
            _originBanner(roomAsync.asData!.value, l10n, cs),
          if (isOrderRoom && isCustomerSide)
            OrderChatCustomerActions(roomId: widget.roomId),
          Expanded(
            child: roomAsync.when(
              data: (room) {
                if (!isRoomActive || !room.isActive) {
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: cs.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.lock_outline_rounded,
                                color: cs.onErrorContainer,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  room.roomType == 'order'
                                      ? orderChatClosedText(
                                          l10n,
                                          room.closedReason,
                                        )
                                      : l10n.chatClosed,
                                  style: TextStyle(color: cs.onErrorContainer),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: _messagesSection(
                          messagesAsync,
                          cs,
                          l10n,
                          user?.id ?? '',
                        ),
                      ),
                    ],
                  );
                }
                return _messagesSection(
                  messagesAsync,
                  cs,
                  l10n,
                  user?.id ?? '',
                );
              },
              loading: () => const Center(child: AppLoaderCircular()),
              error: (e, _) => ErrorState(
                art: GenieKind.error,
                message: appErrorText(context, e),
                retryLabel: AppLocalizations.of(context).errorRetryCta,
                onRetry: () => ref.invalidate(chatRoomProvider(widget.roomId)),
              ),
            ),
          ),

          // Typing indicator above input
          if (isRoomActive) _PeerTypingLabel(roomId: widget.roomId),

          if (isRoomActive)
            _buildInputArea(
              cs,
              l10n,
              user,
              voiceEnabled: voiceEnabled,
              mediaEnabled: mediaEnabled,
            ),
        ],
      ),
    );
  }

  // Prominent banner at the top of every room: WHO opened this chat, from
  // which platform (customer / driver / provider+service / admin). Kept for
  // ALL viewers so support staff and participants both see it clearly.
  Widget _originBanner(ChatRoom room, AppLocalizations l10n, ColorScheme cs) {
    final (IconData icon, Color color) = switch (room.originType) {
      'driver' => (Icons.local_shipping_outlined, Colors.blue),
      'provider' => (Icons.storefront_outlined, Colors.deepOrange),
      'admin' => (Icons.support_agent_rounded, Colors.teal),
      _ => (Icons.person_outline_rounded, cs.primary),
    };
    var label = chatOriginLabel(l10n, room);
    if (room.originType == 'provider' && !label.contains('·')) {
      final me = _currentUser()?.id;
      final peerId = room.participantIds.firstWhere(
        (id) => id != me,
        orElse: () => '',
      );
      final peerCategory = peerId.isEmpty
          ? ''
          : ((ref
                            .watch(chatRoomUserProvider(peerId))
                            .asData
                            ?.value['active_provider_category']
                        as String?)
                    ?.trim() ??
                '');
      if (peerCategory.isNotEmpty) {
        label =
            '$label · ${providerCategoryLabel(l10n, peerCategory) ?? peerCategory}';
      }
    }
    return Align(
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.chatOriginBannerBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: AppColors.chatOriginBannerBorder.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: AppColors.chatOriginBannerFg),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '${l10n.originTag}: $label',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.chatOriginBannerFg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showOptionsSheet(
    AppLocalizations l10n, {
    required bool isAdminPanel,
    required bool canCloseOrderChat,
  }) {
    final cs = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.search_rounded),
                title: Text(l10n.chatSearchInChat),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  setState(() => _isSearching = true);
                },
              ),
              ListTile(
                leading: Icon(
                  _muted
                      ? Icons.notifications_active_outlined
                      : Icons.notifications_off_outlined,
                ),
                title: Text(
                  _muted
                      ? l10n.chatUnmuteNotifications
                      : l10n.chatMuteNotifications,
                ),
                subtitle: Text(l10n.chatMuteScope),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final next = !_muted;
                  setState(() => _muted = next);
                  try {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool(_muteKey, next);
                  } catch (_) {}
                },
              ),
              if (isAdminPanel || canCloseOrderChat)
                ListTile(
                  key: canCloseOrderChat && !isAdminPanel
                      ? const ValueKey('orderChatClose')
                      : null,
                  leading: const Icon(Icons.lock_outline_rounded),
                  title: Text(
                    canCloseOrderChat && !isAdminPanel
                        ? l10n.orderChatClose
                        : l10n.closeChat,
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    if (canCloseOrderChat && !isAdminPanel) {
                      _confirmCloseOrderChat();
                    } else {
                      _confirmCloseChat();
                    }
                  },
                ),
              if (isAdminPanel)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Material(
                    color: cs.errorContainer,
                    borderRadius: BorderRadius.circular(14),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      leading: Icon(
                        Icons.delete_outline_rounded,
                        color: cs.onErrorContainer,
                      ),
                      title: Text(
                        l10n.deleteChat,
                        style: TextStyle(
                          color: cs.onErrorContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        _confirmDeleteChat();
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _messagesSection(
    AsyncValue<List<ChatMessage>> messagesAsync,
    ColorScheme cs,
    AppLocalizations l10n,
    String currentUserId,
  ) {
    return messagesAsync.when(
      data: (messages) {
        if (messages.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const GenieArt(kind: GenieKind.support, size: 48, artSize: 67),
                const SizedBox(height: 12),
                Text(
                  l10n.noMessages,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          );
        }
        if (!_initialScrollDone) {
          _initialScrollDone = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_scrollController.hasClients) {
              _scrollController.jumpTo(
                _scrollController.position.maxScrollExtent,
              );
            }
          });
          // Images and videos change the height after they load: re-jump once
          // only if the reader is still at the bottom.
          Future<void>.delayed(const Duration(milliseconds: 700), () {
            if (mounted && _scrollController.hasClients && _nearBottom()) {
              _scrollController.jumpTo(
                _scrollController.position.maxScrollExtent,
              );
            }
          });
        }
        final visible = _searchQuery.isEmpty
            ? messages
            : messages
                  .where(
                    (m) => m.message.toLowerCase().contains(
                      _searchQuery.toLowerCase(),
                    ),
                  )
                  .toList();
        if (visible.isEmpty) {
          return Center(
            child: Text(
              _searchQuery.isEmpty ? l10n.noMessages : l10n.chatNoSearchResults,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          );
        }
        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.all(12),
          itemCount: visible.length,
          itemBuilder: (context, index) {
            final msg = visible[index];
            final prev = index > 0 ? visible[index - 1] : null;
            final newDay =
                prev == null || !_sameDay(prev.createdAt, msg.createdAt);
            return Column(
              children: [
                if (newDay) _datePill(l10n, cs, msg.createdAt),
                _buildMessageCard(msg, currentUserId),
              ],
            );
          },
        );
      },
      loading: () => const Center(child: AppLoaderCircular()),
      error: (e, _) => ErrorState(
        art: GenieKind.error,
        message: appErrorText(context, e),
        retryLabel: AppLocalizations.of(context).errorRetryCta,
        onRetry: () => ref.invalidate(chatMessagesProvider(widget.roomId)),
      ),
    );
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _datePill(AppLocalizations l10n, ColorScheme cs, DateTime date) {
    final now = DateTime.now();
    final label = _sameDay(date, now)
        ? l10n.chatToday
        : _sameDay(date, now.subtract(const Duration(days: 1)))
        ? l10n.chatYesterday
        : intl.DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag())
              .format(date);
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 2, bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  // Bubble positioning & color rule:
  // - Writer / current user (isMe): RIGHT side with distinct Royal Indigo bubble.
  // - Replier / peer (!isMe): LEFT side with a white bubble, a role tag and a
  //   letter avatar beside it.
  // - Every bubble displays the sender's role tag (مسؤول النظام with a crown
  //   for the owner side / delivery / provider / customer).
  Widget _buildMessageCard(ChatMessage msg, String currentUserId) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMe = msg.senderId == currentUserId;
    final senderProfile =
        ref.watch(chatRoomUserProvider(msg.senderId)).asData?.value ??
        const <String, dynamic>{};

    final effectiveRole = _resolveEffectiveRole(msg, senderProfile);
    // The owner side carries the crown + "System owner" tag from the
    // approved design; other roles keep their existing tags.
    final roleLabel = effectiveRole == 'admin'
        ? l10n.chatSystemOwner
        : _senderRoleLabel(effectiveRole, l10n);

    final metaName = (msg.metaData?['sender_name'] as String?)?.trim() ?? '';
    final profileName = (senderProfile['full_name'] as String?)?.trim() ?? '';
    final profilePhone = (senderProfile['phone'] as String?)?.trim() ?? '';
    final myName = isMe ? _resolveCurrentUserName(_currentUser()) : '';
    final senderName = metaName.isNotEmpty
        ? metaName
        : (profileName.isNotEmpty
              ? profileName
              : (myName.isNotEmpty ? myName : profilePhone));

    final (
      IconData roleIcon,
      Color peerAccent,
      Color peerBg,
      Color peerFg,
    ) = switch (effectiveRole) {
      'admin' => (
        Icons.workspace_premium_rounded,
        AppColors.chatBrandPurple,
        isDark ? AppColors.chatDarkPurpleSurface : AppColors.chatLavender,
        isDark ? AppColors.chatLavender : AppColors.chatDeepPurple,
      ),
      'driver' => (
        Icons.delivery_dining_rounded,
        AppColors.chatDriverAccent,
        isDark ? AppColors.chatDriverDarkSurface : AppColors.chatDriverTint,
        isDark ? AppColors.chatDriverTint : AppColors.chatDriverDeep,
      ),
      'provider' => (
        Icons.storefront_rounded,
        AppColors.chatProviderAccent,
        isDark
            ? AppColors.chatProviderDarkSurface
            : AppColors.chatOriginBannerBg,
        isDark ? AppColors.chatOriginBannerBg : AppColors.chatProviderDeep,
      ),
      _ => (
        Icons.person_rounded,
        AppColors.chatBrandPurple,
        isDark ? AppColors.chatDarkPurpleSurface : AppColors.chatLavender,
        isDark ? AppColors.chatLavender : AppColors.chatDeepPurple,
      ),
    };

    // The approved design puts the peer on a white bubble with a letter
    // avatar; the reader's own side keeps the royal-indigo bubble.
    final bubbleBg = isMe
        ? AppColors.chatOwnBubble
        : (isDark ? cs.surfaceContainerHighest : Colors.white);
    final bubbleFg = isMe ? Colors.white : cs.onSurface;
    final badgeBg = isMe
        ? Colors.white.withValues(alpha: 0.2)
        : peerAccent.withValues(alpha: 0.16);
    final badgeFg = isMe ? Colors.white : peerAccent;
    final timeColor = isMe
        ? Colors.white.withValues(alpha: 0.78)
        : cs.onSurfaceVariant;

    final timeStr = intl.DateFormat.jm(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(msg.createdAt);

    final bubble = Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(
        color: bubbleBg,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: isMe
              ? const Radius.circular(18)
              : const Radius.circular(4),
          bottomRight: isMe
              ? const Radius.circular(4)
              : const Radius.circular(18),
        ),
        border: Border.all(
          color: isMe
              ? AppColors.chatOwnBubbleBorder.withValues(alpha: 0.45)
              : cs.outlineVariant.withValues(alpha: 0.6),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: (isMe ? AppColors.chatOwnBubble : peerAccent).withValues(
              alpha: 0.1,
            ),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      constraints: const BoxConstraints(minWidth: 130, maxWidth: 340),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!isMe && senderName.isNotEmpty)
                  Text(
                    senderName,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: peerAccent,
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(roleIcon, size: 12, color: badgeFg),
                      const SizedBox(width: 4),
                      Text(
                        roleLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: badgeFg,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _buildMessageContent(
            msg,
            isMe,
            effectiveRole == 'admin',
            l10n,
            fgColor: bubbleFg,
            bgColor: bubbleBg,
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                timeStr,
                style: TextStyle(
                  fontSize: 10,
                  color: timeColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (isMe) ...[
                const SizedBox(width: 4),
                Icon(
                  msg.isRead ? Icons.done_all_rounded : Icons.done_rounded,
                  size: 13,
                  color: msg.isRead
                      ? AppColors.chatReadTick
                      : Colors.white.withValues(alpha: 0.78),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    if (isMe) {
      return Align(alignment: AlignmentDirectional.centerEnd, child: bubble);
    }
    // Peer side: letter avatar beside the bubble, as in the approved design.
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: peerAccent,
            child: Text(
              safeInitial(senderName),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(child: bubble),
        ],
      ),
    );
  }

  Widget _buildMessageContent(
    ChatMessage msg,
    bool isMe,
    bool isAdminMsg,
    AppLocalizations l10n, {
    Color? fgColor,
    Color? bgColor,
  }) {
    final cs = Theme.of(context).colorScheme;
    final fg =
        fgColor ??
        (isAdminMsg
            ? (isMe ? cs.onPrimaryContainer : cs.primary)
            : (isMe ? cs.onTertiaryContainer : cs.tertiary));
    final bg =
        bgColor ?? (isAdminMsg ? cs.primaryContainer : cs.tertiaryContainer);

    // Image attachment
    if (msg.messageType == 'image' ||
        (msg.attachmentUrl != null &&
            msg.messageType == 'file' &&
            _looksLikeImage(msg.attachmentUrl!))) {
      return ChatAttachmentImage(
        path: msg.attachmentUrl ?? msg.fileUrl ?? '',
        fgColor: fg,
        bgColor: bg,
      );
    }

    // Video attachment
    if (msg.messageType == 'video' ||
        (msg.fileUrl != null && _looksLikeVideo(msg.fileUrl!))) {
      return ChatAttachmentVideo(
        path: msg.fileUrl ?? msg.attachmentUrl ?? '',
        isMe: isMe,
      );
    }

    // Voice message
    if (msg.messageType == 'audio' || msg.audioUrl != null) {
      return ChatAudioMessage(
        path: msg.audioUrl ?? msg.fileUrl ?? '',
        isMe: isMe,
        durationMs: (msg.metaData?['duration_ms'] as num?)?.toInt(),
        fgColor: fgColor,
      );
    }

    // Old call requests from earlier app versions: a plain, non-interactive line.
    if (msg.messageType == 'call' || (msg.metaData?['call_type'] != null)) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.call_rounded, size: 16, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              l10n.voiceCallRequest,
              style: TextStyle(color: fg, fontSize: 13),
            ),
          ),
        ],
      );
    }

    return Text(
      msg.message,
      style: TextStyle(color: fg, fontSize: 14, height: 1.38),
      softWrap: true,
    );
  }

  bool _looksLikeImage(String path) {
    final p = path.toLowerCase();
    return p.endsWith('.png') ||
        p.endsWith('.jpg') ||
        p.endsWith('.jpeg') ||
        p.endsWith('.webp') ||
        p.endsWith('.gif');
  }

  bool _looksLikeVideo(String path) {
    final p = path.toLowerCase();
    return p.endsWith('.mp4') || p.endsWith('.webm');
  }

  Widget _buildInputArea(
    ColorScheme cs,
    AppLocalizations l10n,
    User? user, {
    required bool voiceEnabled,
    required bool mediaEnabled,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_isSendingMedia)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(l10n.sendingMedia, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          if (_isRecording)
            _recordingBar(cs, l10n, user)
          else
            Row(
              children: [
                if (mediaEnabled) ...[
                  _attachMenu(l10n, mediaEnabled: mediaEnabled),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    focusNode: _focusNode,
                    decoration: InputDecoration(
                      hintText: l10n.typeMessage,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.emoji_emotions_outlined),
                        tooltip: l10n.emoji,
                        onPressed: _showEmojiSheet,
                      ),
                    ),
                    textInputAction: TextInputAction.send,
                    onChanged: (_) => _notifyTyping(l10n),
                    onSubmitted: (_) => _sendMessage(user),
                  ),
                ),
                const SizedBox(width: 8),
                // Text to send swaps the mic for the send button.
                if (_messageController.text.trim().isNotEmpty || !voiceEnabled)
                  IconButton.filled(
                    icon: const Icon(Icons.send_rounded),
                    onPressed: () => _sendMessage(user),
                  )
                else
                  _voiceButton(cs, l10n, user),
              ],
            ),
        ],
      ),
    );
  }

  Widget _attachMenu(AppLocalizations l10n, {required bool mediaEnabled}) {
    final cs = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      icon: Icon(Icons.add_circle_outline_rounded, color: cs.primary),
      tooltip: l10n.attachment,
      onSelected: (value) async {
        switch (value) {
          case 'image':
            await _pickAndSendImage();
            break;
          case 'video':
            await _pickAndSendVideo();
            break;
        }
      },
      itemBuilder: (context) => [
        if (mediaEnabled) ...[
          PopupMenuItem(
            value: 'image',
            child: Row(
              children: [
                Icon(Icons.image_outlined, color: cs.primary),
                const SizedBox(width: 8),
                Text(l10n.sendImage),
              ],
            ),
          ),
          PopupMenuItem(
            value: 'video',
            child: Row(
              children: [
                Icon(Icons.videocam_outlined, color: cs.primary),
                const SizedBox(width: 8),
                Text(l10n.sendVideo),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _voiceButton(ColorScheme cs, AppLocalizations l10n, User? user) {
    return GestureDetector(
      key: const ValueKey('chatVoice'),
      onLongPressStart: (_) async {
        await _startRecording(l10n, user);
      },
      onLongPressMoveUpdate: (details) {
        if (!_isRecording) return;
        // Drag far enough left and the recording is discarded on release.
        final cancel = details.localOffsetFromOrigin.dx < -70;
        if (cancel != _recordWillCancel) {
          setState(() => _recordWillCancel = cancel);
        }
      },
      onLongPressEnd: (_) async {
        if (_recordWillCancel) {
          await _cancelRecording();
        } else {
          await _stopRecordingSend(l10n, user);
        }
      },
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _isRecording
              ? (_recordWillCancel ? cs.error : AppColors.chatBrandPurple)
              : cs.surfaceContainerHighest,
        ),
        child: Icon(
          _isRecording
              ? (_recordWillCancel
                    ? Icons.delete_outline_rounded
                    : Icons.mic_rounded)
              : Icons.mic_none_rounded,
          color: _isRecording ? Colors.white : cs.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _recordingBar(ColorScheme cs, AppLocalizations l10n, User? user) {
    final secs = _recordElapsed.inSeconds;
    final label = '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
    return Row(
      children: [
        Icon(
          Icons.keyboard_arrow_left_rounded,
          size: 18,
          color: _recordWillCancel ? cs.error : cs.onSurfaceVariant,
        ),
        Expanded(
          child: Text(
            l10n.chatSwipeToCancel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: _recordWillCancel ? cs.error : cs.onSurfaceVariant,
            ),
          ),
        ),
        Container(
          width: 9,
          height: 9,
          decoration: const BoxDecoration(
            color: Colors.red,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 8),
        const _RecordingWave(),
        const SizedBox(width: 8),
        _voiceButton(cs, l10n, user),
      ],
    );
  }

  void _showEmojiSheet() {
    const emojis = [
      '😀',
      '😂',
      '😍',
      '🥰',
      '😎',
      '🤔',
      '👍',
      '👎',
      '🙏',
      '👏',
      '💜',
      '🔥',
      '✨',
      '🎉',
      '✅',
      '❌',
      '⭐',
      '💯',
      '🤝',
      '😉',
    ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: GridView.count(
          crossAxisCount: 5,
          shrinkWrap: true,
          padding: const EdgeInsets.all(12),
          children: [
            for (final e in emojis)
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  final sel = _messageController.selection;
                  final text = _messageController.text;
                  final at = sel.isValid ? sel.baseOffset : text.length;
                  _messageController.text =
                      text.substring(0, at) + e + text.substring(at);
                  _messageController.selection = TextSelection.collapsed(
                    offset: at + e.length,
                  );
                  Navigator.of(sheetContext).pop();
                  _focusNode.requestFocus();
                },
                child: Center(
                  child: Text(e, style: const TextStyle(fontSize: 26)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _startRecording(AppLocalizations l10n, User? user) async {
    if (user == null || _isRecording) return;
    if (!await Permission.microphone.request().isGranted) return;

    final ok = await _recorder.hasPermission();
    if (!ok) return;

    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

    setState(() {
      _isRecording = true;
      _recordWillCancel = false;
      _recordElapsed = Duration.zero;
      _recordStartedAt = DateTime.now();
    });
    _recordTicker?.cancel();
    _recordTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      final started = _recordStartedAt;
      if (started == null || !mounted) return;
      setState(() => _recordElapsed = DateTime.now().difference(started));
    });

    try {
      await _recorder.start(const RecordConfig(), path: path);
    } catch (_) {
      _recordTicker?.cancel();
      _recordStartedAt = null;
      setState(() => _isRecording = false);
    }
  }

  Future<void> _cancelRecording() async {
    if (!_isRecording) return;
    final path = await _recorder.stop();
    _recordTicker?.cancel();
    _recordStartedAt = null;
    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _recordWillCancel = false;
      _recordElapsed = Duration.zero;
    });
    if (path != null) {
      final f = File(path);
      if (f.existsSync()) {
        unawaited(f.delete().then((f) => f, onError: (Object _) => f));
      }
    }
  }

  Future<void> _stopRecordingSend(AppLocalizations l10n, User? user) async {
    if (!_isRecording) return;
    final started = _recordStartedAt;
    final path = await _recorder.stop();
    _recordTicker?.cancel();
    _recordStartedAt = null;
    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _recordElapsed = Duration.zero;
    });

    if (path == null) return;

    final file = File(path);
    if (!file.existsSync() || file.lengthSync() == 0) return;

    final durationMs = started == null
        ? null
        : DateTime.now().difference(started).inMilliseconds;

    await _sendMedia(
      l10n: l10n,
      user: user,
      file: file,
      messageType: 'audio',
      mediaCaption: l10n.voiceMessage,
      audio: true,
      extraMeta: durationMs == null ? null : {'duration_ms': durationMs},
    );
  }

  Future<void> _pickAndSendImage() async {
    final l10n = AppLocalizations.of(context);
    final file = await _picker.pickImage(source: ImageSource.gallery);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    await _sendBytes(
      l10n: l10n,
      user: _currentUser(),
      fileName: file.name,
      bytes: bytes,
      contentType: 'image/jpeg',
      messageType: 'image',
      mediaCaption: l10n.sendImage,
    );
  }

  Future<void> _pickAndSendVideo() async {
    final l10n = AppLocalizations.of(context);
    final file = await _picker.pickVideo(source: ImageSource.gallery);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    await _sendBytes(
      l10n: l10n,
      user: _currentUser(),
      fileName: file.name,
      bytes: bytes,
      contentType: 'video/mp4',
      messageType: 'video',
      mediaCaption: l10n.sendVideo,
    );
  }

  User? _currentUser() {
    final authState = ref.read(authStateProvider);
    return authState is AuthAuthenticated ? authState.user : null;
  }

  Future<void> _sendMedia({
    required AppLocalizations l10n,
    required User? user,
    required File file,
    required String messageType,
    required String mediaCaption,
    bool audio = false,
    Map<String, dynamic>? extraMeta,
  }) async {
    final bytes = await file.readAsBytes();
    await _sendBytes(
      l10n: l10n,
      user: user,
      fileName: file.path.split('/').last,
      bytes: bytes,
      contentType: audio ? 'audio/mp4' : 'application/octet-stream',
      messageType: messageType,
      mediaCaption: mediaCaption,
      extraMeta: extraMeta,
    );
  }

  Future<void> _sendBytes({
    required AppLocalizations l10n,
    required User? user,
    required String fileName,
    required Uint8List bytes,
    required String contentType,
    required String messageType,
    required String mediaCaption,
    Map<String, dynamic>? extraMeta,
  }) async {
    if (user == null) return;
    if (!_isRoomActive() && mounted) {
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.chatClosed)));
      return;
    }
    setState(() => _isSendingMedia = true);
    final repo = ref.read(chatRepositoryProvider);
    try {
      final path = await repo.uploadAttachment(
        roomId: widget.roomId,
        fileName: fileName,
        bytes: bytes,
        contentType: contentType,
      );
      final isAdminOrOwner = _sessionIsAdminPanel();
      final senderType = _selfSenderType();
      final message = ChatMessage(
        id: '',
        roomId: widget.roomId,
        senderId: user.id,
        senderType: senderType,
        message: mediaCaption == l10n.voiceMessage
            ? l10n.voiceMessage
            : mediaCaption,
        messageType: messageType,
        attachmentUrl: messageType == 'image' ? path : null,
        fileUrl: messageType == 'video' || messageType == 'file' ? path : null,
        audioUrl: messageType == 'audio' ? path : null,
        isFromAdmin: isAdminOrOwner,
        createdAt: DateTime.now(),
        metaData: {
          'sender_name': _resolveCurrentUserName(user),
          'sender_role': senderType,
          ...?extraMeta,
        },
      );
      await repo.sendMessage(message);
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(orderChatErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _isSendingMedia = false);
    }
  }

  void _sendMessage(User? user) async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;
    if (user == null) return;
    if (!_isRoomActive()) {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context)
            .showTrackedSnackBar(SnackBar(content: Text(l10n.chatClosed)));
      }
      return;
    }

    final isAdminOrOwner = _sessionIsAdminPanel();
    final senderType = _selfSenderType();
    final message = ChatMessage(
      id: '',
      roomId: widget.roomId,
      senderId: user.id,
      senderType: senderType,
      message: text,
      isFromAdmin: isAdminOrOwner,
      createdAt: DateTime.now(),
      metaData: {
        'sender_name': _resolveCurrentUserName(user),
        'sender_role': senderType,
      },
    );

    final repo = ref.read(chatRepositoryProvider);
    try {
      await repo.sendMessage(message);
      if (!mounted) return;
      _messageController.clear();
      unawaited(_notifyTyping(AppLocalizations.of(context)));
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(orderChatErrorText(context, e))),
      );
    }
  }

  Future<void> _confirmCloseChat() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          ref.read(chatRoomProvider(widget.roomId)).value?.orderChatKind != null
              ? l10n.orderChatClose
              : l10n.closeChatConfirmTitle,
        ),
        content: Text(
          ref.read(chatRoomProvider(widget.roomId)).value?.orderChatKind != null
              ? l10n.orderChatCloseConfirm
              : l10n.closeChatConfirm,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final repo = ref.read(chatRepositoryProvider);
    try {
      // Order chats close through close_support_chat (admin scope) so
      // closed_by and the close reason are recorded (521); order_chat_close
      // is only for the merchant/driver lock button.
      final room = ref.read(chatRoomProvider(widget.roomId)).value;
      if (room?.roomType == 'order') {
        await ref.read(orderChatApiProvider).closeAsAdmin(widget.roomId);
      } else {
        await repo.closeRoom(widget.roomId);
      }
      ref.invalidate(adminAllRoomsProvider);
      ref.invalidate(customerMyRoomsProvider);
      ref.invalidate(chatRoomProvider(widget.roomId));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(orderChatErrorText(context, e))),
        );
      }
    }
  }

  /// Merchant / driver closes an order chat (521). The customer never can.
  Future<void> _confirmCloseOrderChat() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.orderChatClose),
        content: Text(l10n.orderChatCloseConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(orderChatApiProvider).close(widget.roomId);
      ref.invalidate(chatRoomProvider(widget.roomId));
      ref.invalidate(customerMyRoomsProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(orderChatErrorText(context, e))),
        );
      }
    }
  }

  Future<void> _confirmDeleteChat() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteChatConfirmTitle),
        content: Text(l10n.deleteChatConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.deleteChat),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final repo = ref.read(chatRepositoryProvider);
    try {
      await repo.deleteChatRoom(widget.roomId);
      ref.invalidate(adminAllRoomsProvider);
      ref.invalidate(customerMyRoomsProvider);
      ref.invalidate(chatRoomProvider(widget.roomId));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  Future<void> _maybeSendWelcome() async {
    final authState = ref.read(authStateProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    if (user == null) return;
    if (!_sessionIsAdminPanel()) return;

    final l10n = AppLocalizations.of(context);
    final repo = ref.read(chatRepositoryProvider);
    try {
      final room = await repo.getRoomById(widget.roomId);
      if (!mounted) return;
      if (!room.isActive) return;
      if (room.assignedAdminId != null) return;
      final name = _resolveCurrentUserName(user);
      final welcomeText = room.regionId == null
          ? l10n.welcomeCustomerMessage(name)
          : '📍 ${l10n.welcomeCustomerMessage(name)}';

      await repo.sendMessage(
        ChatMessage(
          id: '',
          roomId: widget.roomId,
          senderId: user.id,
          senderType: 'admin',
          message: welcomeText,
          isFromAdmin: true,
          createdAt: DateTime.now(),
          metaData: {'sender_name': name, 'sender_role': 'admin'},
        ),
      );
      await repo.setAssignedAdmin(
        roomId: widget.roomId,
        adminId: user.id,
        welcomeMessage: welcomeText,
      );
      _scrollToBottom();
    } catch (_) {}
  }
}

/// Peer typing label. Watches the typing stream on its own so a typing event
/// rebuilds only this label and not the whole room page.
class _PeerTypingLabel extends ConsumerWidget {
  const _PeerTypingLabel({required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final typing = ref.watch(chatPeerTypingProvider(roomId)).asData?.value;
    if (typing != true) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? cs.surfaceContainerHighest : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.6)),
          ),
          child: Text(
            '•••',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

// Animated bars shown in the composer while a voice note is recording.
class _RecordingWave extends StatefulWidget {
  const _RecordingWave();

  @override
  State<_RecordingWave> createState() => _RecordingWaveState();
}

class _RecordingWaveState extends State<_RecordingWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const base = [4.0, 8, 12, 7, 14, 9, 5, 11, 6, 13, 8, 4];
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < base.length; i++)
            Container(
              width: 2.5,
              height: base[i] * (0.7 + 0.5 * _c.value),
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: AppColors.chatBrandPurple,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }
}
