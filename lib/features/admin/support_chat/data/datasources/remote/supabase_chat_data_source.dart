import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/utils/upload_content_type.dart';
import 'package:delwaqty/features/admin/support_chat/domain/entities/chat_room.dart';
import 'package:delwaqty/features/admin/support_chat/domain/entities/chat_message.dart';

class SupabaseChatDataSource {
  SupabaseChatDataSource(this._client);
  final SupabaseClient _client;
  static const _bucket = 'chat_attachments';

  Future<Map<String, dynamic>> getRoomUser(String userId) async {
    try {
      final row = await _client
          .from('users')
          .select(
            'id,full_name,phone,avatar_url,role,user_type,active_provider_category',
          )
          .eq('id', userId)
          .maybeSingle();
      return row ?? <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<String> uploadAttachment({
    required String roomId,
    required String fileName,
    required Uint8List bytes,
    String contentType = 'application/octet-stream',
  }) async {
    // R4-04: the chat_attachments bucket rejects application/octet-stream
    // (415), so a caller that does not know the type gets it detected from
    // the file name here; an unsupported type is refused instead of uploaded.
    final resolved = contentType == 'application/octet-stream'
        ? chatAttachmentContentType(fileName)
        : contentType;
    if (resolved == null) {
      throw ArgumentError('Unsupported chat attachment type: $fileName');
    }
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final path = '$roomId/${DateTime.now().millisecondsSinceEpoch}_$safeName';
    await _client.storage
        .from(_bucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: resolved, upsert: true),
        );
    return path;
  }

  Future<String> signedUrl(String path) async {
    final res = await _client.storage.from(_bucket).createSignedUrl(path, 3600);
    return res;
  }

  Future<List<ChatRoom>> getRoomsForParticipant(String userId) async {
    final rows = await _client
        .from('chat_rooms')
        .select()
        .contains('participant_ids', [userId])
        .order('last_message_at', ascending: false);
    return rows.map((r) => ChatRoom.fromJson(r)).toList();
  }

  Future<List<ChatRoom>> getActiveRooms() async {
    final rows = await _client
        .from('chat_rooms')
        .select()
        .eq('is_active', true)
        .order('last_message_at', ascending: false);
    return rows.map((r) => ChatRoom.fromJson(r)).toList();
  }

  Future<ChatRoom> createRoom(ChatRoom room) async {
    final payload = Map<String, dynamic>.from(room.toJson());
    if (payload['id'] == null || (payload['id'] as String).isEmpty) {
      payload.remove('id');
    }
    if (payload['reference_number'] == null) {
      payload.remove('reference_number');
    }
    final row = await _client
        .from('chat_rooms')
        .insert(payload)
        .select()
        .single();
    return ChatRoom.fromJson(row);
  }

  Future<ChatRoom> getRoomById(String id) async {
    final row = await _client.from('chat_rooms').select().eq('id', id).single();
    return ChatRoom.fromJson(row);
  }

  Future<void> closeRoom(String id) async {
    final now = DateTime.now();
    final oneWeekLater = now.add(const Duration(days: 7));
    await _client
        .from('chat_rooms')
        .update({
          'is_active': false,
          'auto_delete_at': oneWeekLater.toIso8601String(),
          'updated_at': now.toIso8601String(),
        })
        .eq('id', id);
  }

  // Owner-only hard delete of a chat (room + messages + attachments).
  Future<void> deleteChatRoom(String roomId) async {
    await _client.rpc('admin_delete_chat', params: {'p_room_id': roomId});
  }

  // Auto-purge of chats past auto_delete_at. Returns number removed.
  Future<int> purgeExpiredChats() async {
    final res = await _client.rpc('admin_purge_expired_chats');
    return (res as num?)?.toInt() ?? 0;
  }

  // Typing indicator ----------------------------------------------
  Future<void> setTyping({
    required String roomId,
    required String userId,
    required bool isTyping,
  }) async {
    await _client.from('chat_typing').upsert({
      'room_id': roomId,
      'user_id': userId,
      'is_typing': isTyping,
      'updated_at': DateTime.now().toIso8601String(),
    }, onConflict: 'room_id,user_id');
  }

  Stream<bool> typingStream(String roomId) {
    return _client
        .from('chat_typing')
        .stream(primaryKey: ['room_id', 'user_id'])
        .eq('room_id', roomId)
        .map((rows) {
          final me = _client.auth.currentUser?.id;
          final rowsList = (rows as List).cast<Map<String, dynamic>>();
          if (rowsList.isEmpty) return false;
          final latest = rowsList
              .where((r) => r['user_id'] != me && r['is_typing'] == true)
              .isNotEmpty;
          return latest;
        });
  }

  Future<List<ChatMessage>> getMessages(
    String roomId, {
    int limit = 50,
    DateTime? before,
  }) async {
    // Newest-first page: the old oldest-first query returned the FIRST 50
    // rows, so in a 55-message chat the newest 5 never arrived (Round 4:
    // 55 sent, only 001-050 visible). With [before] set this is the next
    // older page (strictly older than the cursor).
    final base = _client.from('chat_messages').select().eq('room_id', roomId);
    final filtered = before == null
        ? base
        : base.lt('created_at', before.toIso8601String());
    final rows = await filtered
        .order('created_at', ascending: false)
        .limit(limit);
    final list = rows.map((r) => ChatMessage.fromJson(r)).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  Future<ChatMessage> sendMessage(ChatMessage message) async {
    final payload = Map<String, dynamic>.from(message.toJson());
    if (payload['id'] == null || (payload['id'] as String).isEmpty) {
      payload.remove('id');
    }
    final row = await _client
        .from('chat_messages')
        .insert(payload)
        .select()
        .single();
    await _client
        .from('chat_rooms')
        .update({
          'last_message_at': message.createdAt.toIso8601String(),
          'updated_at': message.createdAt.toIso8601String(),
        })
        .eq('id', message.roomId);
    return ChatMessage.fromJson(row);
  }

  Future<void> markAsRead(String messageOrRoomId) async {
    final now = DateTime.now().toIso8601String();
    final me = _client.auth.currentUser?.id;
    // Participants (customers) have no UPDATE policy on the other side's
    // messages; the RPC marks them with a participant check.
    try {
      await _client.rpc(
        'mark_support_room_read',
        params: {'p_room_id': messageOrRoomId},
      );
    } catch (_) {}
    try {
      var roomQuery = _client
          .from('chat_messages')
          .update({'is_read': true, 'read_at': now})
          .eq('room_id', messageOrRoomId)
          .eq('is_read', false);
      if (me != null && me.isNotEmpty) {
        roomQuery = roomQuery.neq('sender_id', me);
      }
      await roomQuery;
    } catch (_) {}
    try {
      await _client
          .from('chat_messages')
          .update({'is_read': true, 'read_at': now})
          .eq('id', messageOrRoomId);
    } catch (_) {}
    // The reader has this room open: its chat notifications are read too, so
    // the bell does not keep items for a conversation that is on screen.
    if (me != null && me.isNotEmpty) {
      try {
        await _client
            .from('notifications')
            .update({'is_read': true, 'read_at': now})
            .eq('user_id', me)
            .eq('type', 'message')
            .eq('is_read', false)
            .eq('data->>entity_id', messageOrRoomId);
      } catch (_) {}
    }
  }

  Future<void> setAssignedAdmin({
    required String roomId,
    required String adminId,
    required String welcomeMessage,
  }) async {
    await _client
        .from('chat_rooms')
        .update({
          'assigned_admin_id': adminId,
          'welcome_message': welcomeMessage,
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', roomId);
  }

  Stream<List<ChatMessage>> messageStream(String roomId) {
    // Newest-first window: the old oldest-first query capped the live
    // stream at the FIRST 50 rows, so the newest messages of a long chat
    // never arrived (Round 4). The map below re-sorts to chronological
    // order, so downstream still reads oldest-to-newest.
    return _client
        .from('chat_messages')
        .stream(primaryKey: ['id'])
        .eq('room_id', roomId)
        .order('created_at', ascending: false)
        .limit(50)
        .map((rows) {
          final list =
              (rows as List)
                  .cast<Map<String, dynamic>>()
                  .map((r) => ChatMessage.fromJson(r))
                  .toList()
                ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
          return list;
        });
  }

  // Global chat permissions (on the shared platform_settings row).
  Future<Map<String, dynamic>> getChatPermissions() async {
    try {
      final row = await _client
          .from('platform_settings')
          .select('chat_voice_enabled,chat_media_enabled')
          .eq('id', 'default')
          .maybeSingle();
      return row ??
          <String, dynamic>{
            'chat_voice_enabled': true,
            'chat_media_enabled': true,
          };
    } catch (_) {
      return <String, dynamic>{
        'chat_voice_enabled': true,
        'chat_media_enabled': true,
      };
    }
  }

  // Enable/disable chat features GLOBALLY for all users (admin panel only —
  // RLS on platform_settings update is admin-gated).
  Future<void> setChatPermissions({
    required bool voice,
    required bool media,
  }) async {
    await _client
        .from('platform_settings')
        .update({
          'chat_voice_enabled': voice,
          'chat_media_enabled': media,
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', 'default');
  }
}
