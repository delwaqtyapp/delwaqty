import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/router/active_navigator.dart';
import 'package:delwaqty/core/router/admin_router.dart';
import 'package:delwaqty/driver/app_router.dart';
import 'package:delwaqty/provider/app_router.dart';
import 'package:delwaqty/core/router/app_router.dart';
import 'package:delwaqty/domain/entities/app_notification.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/services/push_notification/device_identity.dart';
import 'package:delwaqty/services/realtime/realtime_channel_constants.dart';
import 'package:delwaqty/services/realtime/realtime_service.dart';
import 'package:delwaqty/services/ota/ota_update_dialog.dart';
import 'package:delwaqty/shared/notifications/notification_route_resolver.dart';

final pushNotificationServiceProvider = Provider<PushNotificationService>((
  ref,
) {
  return PushNotificationService(
    ref,
    ref.watch(loggerProvider),
    ref.watch(realtimeServiceProvider),
  );
});

const _notificationChannelId = 'delwaqty_notifications';
// Device language decides (Arabic unless the device is English), the same
// default the app locale uses. Works in the background isolate too.
bool get _deviceIsEnglish =>
    PlatformDispatcher.instance.locale.languageCode.toLowerCase() == 'en';
String get _notificationChannelName => _deviceIsEnglish
    ? 'Delwaqty Notifications'
    : '\u0625\u0634\u0639\u0627\u0631\u0627\u062A \u062F\u0644\u0648\u0642\u062A\u064A';
String get _notificationChannelDescription => _deviceIsEnglish
    ? 'Order updates, delivery tracking and service alerts'
    : '\u062A\u062D\u062F\u064A\u062B\u0627\u062A \u0627\u0644\u0637\u0644\u0628\u0627\u062A \u0648\u062A\u062A\u0628\u0639 \u0627\u0644\u062A\u0648\u0635\u064A\u0644 \u0648\u062A\u0646\u0628\u064A\u0647\u0627\u062A \u0627\u0644\u062E\u062F\u0645\u0627\u062A';

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint('Background message: ${message.notification?.title}');
  await _initLocalNotifications();
  await _showNotification(message);
}

Future<void> _initLocalNotifications() async {
  const initSettings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    iOS: DarwinInitializationSettings(),
  );
  await _localNotifications.initialize(
    settings: initSettings,
    onDidReceiveNotificationResponse: (details) {
      if (details.payload == null) return;
      try {
        final data = jsonDecode(details.payload!) as Map<String, dynamic>;
        _handleNotificationTap(data);
      } catch (_) {}
    },
  );
  await _localNotifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(
        AndroidNotificationChannel(
          _notificationChannelId,
          _notificationChannelName,
          description: _notificationChannelDescription,
          importance: Importance.high,
        ),
      );
}

Future<void> _showNotification(RemoteMessage message) async {
  final notification = message.notification;
  if (notification == null) return;
  await _showLocalNotification(
    title: notification.title,
    body: notification.body,
    payload: jsonEncode(message.data),
  );
}

Future<void> _showLocalNotification({
  String? title,
  String? body,
  String? payload,
}) async {
  if (title == null && body == null) return;
  await _localNotifications.show(
    id: (title ?? body).hashCode,
    title: title,
    body: body,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _notificationChannelId,
        _notificationChannelName,
        channelDescription: _notificationChannelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
    ),
    payload: payload,
  );
}

/// Raised app-wide when a NEW incoming voice-call message arrives on any of the
/// current user's rooms (used by ChatCallAlertService). The notification tap
/// deep-links into that chat room.
Future<void> showChatCallNotification({
  required String roomId,
  required String callerLabel,
  required String message,
  String? title,
  String? body,
}) async {
  try {
    await _initLocalNotifications();
    await _localNotifications.show(
      id: DateTime.now().millisecondsSinceEpoch.remainder(1 << 31),
      title:
          title ??
          (_deviceIsEnglish
              ? 'Incoming voice call'
              : '\u0645\u0643\u0627\u0644\u0645\u0629 \u0635\u0648\u062A\u064A\u0629 \u0648\u0627\u0631\u062F\u0629'),
      body:
          body ??
          '$callerLabel — ${message.isEmpty ? (_deviceIsEnglish ? 'Tap to answer' : '\u0627\u0636\u063A\u0637 \u0644\u0644\u0631\u062F') : message}',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _notificationChannelId,
          _notificationChannelName,
          channelDescription: _notificationChannelDescription,
          importance: Importance.max,
          priority: Priority.high,
        ),
      ),
      payload: jsonEncode({'chat_room_id': roomId}),
    );
  } catch (e) {
    debugPrint('Failed to show chat call notification: $e');
  }
}

/// Static accessor for the running app flavor so top-level handlers can gate
/// audience-targeted pushes without a Ref. Set by PushNotificationService on
/// initialize; defaults to customer (least privileged).
AppFlavor _activeFlavor = AppFlavor.customer;

/// Deep link stashed when a push tap arrives before the router is ready
/// (cold start). The retry loop in [_routeWhenReady] consumes it once a
/// navigator context exists.
Map<String, dynamic>? _pendingPushTap;

/// True when an incoming message's audience matches the running flavor.
/// Untagged legacy messages (no audience) are shown, matching backend behavior
/// for untagged tokens.
bool _audienceMatches(Map<String, dynamic> data) {
  final raw = (data['audience'] ?? '').toString().trim().toLowerCase();
  if (raw.isEmpty || raw == 'all' || raw == 'broadcast') return true;
  return raw == _activeFlavor.name;
}

/// Drops [data] into [_pendingPushTap] and polls until a navigator context is
/// available (cold start), then routes. Always safe to call.
void _routeWhenReady(Map<String, dynamic> data, {int attempts = 0}) {
  final anyContext =
      rootNavigatorKey.currentContext ??
      adminNavigatorKey.currentContext ??
      driverRootNavigatorKey.currentContext ??
      providerRootNavigatorKey.currentContext;
  if (anyContext == null) {
    _pendingPushTap = data;
    if (attempts < 40) {
      Future.delayed(const Duration(milliseconds: 250), () {
        final stashed = _pendingPushTap;
        if (stashed == data) {
          _routeWhenReady(data, attempts: attempts + 1);
        }
      });
    }
    return;
  }
  _pendingPushTap = null;
  final flavor = ProviderScope.containerOf(anyContext).read(appFlavorProvider);
  // New-release notifications: open the OTA update dialog directly instead
  // of routing (the dialog runs its own per-flavor manifest check, so a tap
  // on a stale notification when already up to date is a no-op).
  if ((data['type'] ?? '').toString() == 'ota_update') {
    showOtaUpdateIfAvailable(flavor: flavor);
    return;
  }
  final context = activeNavigatorContext(flavor);
  if (context == null) return;
  final payload = NotificationPayload.fromMap(data);
  final deepLink = NotificationRouteResolver.safePayload(payload);
  GoRouter.of(context).push(deepLink);
}

void _handleNotificationTap(Map<String, dynamic> data) {
  // Read-state first: a tap is a read even if routing cannot run yet.
  final tapId = data['notification_id'] as String?;
  if (tapId != null && tapId.isNotEmpty) {
    _markNotificationRead(tapId);
  }
  if (!_audienceMatches(data)) return;
  final chatRoomId = data['chat_room_id'] as String?;
  if (chatRoomId != null && chatRoomId.isNotEmpty) {
    // Resolve the ACTIVE flavor navigator: rootNavigatorKey only exists
    // in the customer app, so notification taps were dead in admin,
    // driver and provider.
    final anyContext =
        rootNavigatorKey.currentContext ??
        adminNavigatorKey.currentContext ??
        driverRootNavigatorKey.currentContext ??
        providerRootNavigatorKey.currentContext;
    if (anyContext == null) return;
    final flavor = ProviderScope.containerOf(anyContext)
        .read(appFlavorProvider);
    final context = activeNavigatorContext(flavor);
    if (context == null) return;
    final isAdminPanel = ProviderScope.containerOf(context)
        .read(isAdminAppProvider);
    final path = isAdminPanel
        ? '/admin/support-chat/room/$chatRoomId'
        : '/support/room/$chatRoomId';
    GoRouter.of(context).push(path);
    return;
  }

  _routeWhenReady(data);
}

Future<void> _markNotificationRead(
  String notificationId, {
  BuildContext? context,
}) async {
  try {
    final client = Supabase.instance.client;
    await client
        .from('notifications')
        .update({'is_read': true, 'read_at': DateTime.now().toIso8601String()})
        .eq('id', notificationId);
    if (context != null && context.mounted) {
      final container = ProviderScope.containerOf(context);
      container.invalidate(unreadCountProvider);
      container.invalidate(unreadCountStreamProvider);
      container.invalidate(notificationsProvider);
    }
  } catch (e) {
    debugPrint('Failed to mark notification read: $e');
  }
}

class PushNotificationService {
  PushNotificationService(this._ref, this._logger, this._realtime);

  final Ref _ref;
  final AppLogger _logger;
  final RealtimeService _realtime;
  final FirebaseMessaging _messaging = FirebaseMessaging.instance;

  String? _lastToken;
  String? _deviceId;
  Timer? _heartbeat;
  bool _localAndFcmReady = false;
  String? _boundUserId;

  void Function(Map<String, dynamic> record)? onRealtimeNotification;

  Future<void> initialize() async {
    try {
      if (!_localAndFcmReady) {
        await _initLocalNotifications();
        _deviceId ??= await DeviceIdentity.getOrCreate();

        final settings = await _messaging.requestPermission();
        if (settings.authorizationStatus == AuthorizationStatus.authorized) {
          _lastToken = await _messaging.getToken();

          _messaging.onTokenRefresh.listen((token) {
            _lastToken = token;
            _saveToken(token);
          });

          FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
          FirebaseMessaging.onMessageOpenedApp.listen(_handleBackgroundMessage);

          final initialMessage = await _messaging.getInitialMessage();
          if (initialMessage != null) {
            _handleBackgroundMessage(initialMessage);
          }
        } else {
          _logger.i('Push notification permission denied');
        }

        _activeFlavor = _ref.read(appFlavorProvider);
        _localAndFcmReady = true;
      }

      final currentUser = Supabase.instance.client.auth.currentUser;
      if (currentUser != null && _boundUserId != currentUser.id) {
        _setupRealtimeNotifications();

        final token = _lastToken ?? await _messaging.getToken();
        if (token != null) {
          _lastToken = token;
          await _saveToken(token);
        }

        _startHeartbeat();
        _boundUserId = currentUser.id;
        _logger.i('Push notifications bound to user ${currentUser.id}');
      }
    } catch (e) {
      _logger.e('Failed to initialize push notifications', e);
    }
  }

  void _setupRealtimeNotifications() {
    try {
      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (userId == null) return;

      _realtime.unsubscribe(RealtimeChannels.inAppNotifications);

      _realtime.subscribe(
        channelName: RealtimeChannels.inAppNotifications,
        opts: [
          RealtimeChannelFilter(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'notifications',
            callback: (payload) {
              final record = payload.newRecord;
              final title = record['title'] as String?;
              final body = record['body'] as String?;
              if (title == null && body == null) return;

              final recordUserId = record['user_id'] as String?;
              final isOwn = recordUserId == userId;
              if (!isOwn) return;
              if (!_audienceMatches(record)) return;

              _logger.i('Realtime notification: $title');
              final notificationPayload = jsonEncode({
                if (record['id'] != null) 'notification_id': record['id'],
                if (record['type'] != null) 'type': record['type'],
                if (record['deep_link'] != null)
                  'deep_link': record['deep_link'],
              });
              _showLocalNotification(
                title: title,
                body: body,
                payload: notificationPayload,
              );
              _ref.invalidate(unreadCountProvider);
              _ref.invalidate(unreadCountStreamProvider);
              _ref.invalidate(notificationsProvider);
              onRealtimeNotification?.call(record);
            },
          ),
        ],
        onError: (msg) => _logger.e('Notification channel error: $msg'),
      );
    } catch (e) {
      _logger.e('Failed to setup realtime notifications', e);
    }
  }

  Future<void> _saveToken(String token) async {
    try {
      final client = Supabase.instance.client;
      if (client.auth.currentUser == null) return;
      final deviceId = _deviceId ?? await DeviceIdentity.getOrCreate();
      _deviceId = deviceId;

      await client.rpc(
        'register_device_token',
        params: {
          'p_token': token,
          'p_platform': _platformName(),
          'p_device_id': deviceId,
          'p_app': _ref.read(appFlavorProvider).name,
        },
      );

      _logger.i('Push notification token saved');
    } catch (e) {
      _logger.e('Failed to save push token', e);
    }
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(minutes: 5), (_) async {
      final token = _lastToken;
      if (token == null) return;
      try {
        final client = Supabase.instance.client;
        final deviceId = _deviceId ?? await DeviceIdentity.getOrCreate();
        _deviceId = deviceId;
        await client.rpc(
          'refresh_token_heartbeat',
          params: {'p_token': token, 'p_device_id': deviceId},
        );
      } catch (e) {
        _logger.e('Failed to refresh push heartbeat', e);
      }
    });
  }

  String _platformName() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'android';
    }
  }

  void _handleForegroundMessage(RemoteMessage message) {
    _logger.i('Foreground message: ${message.notification?.title}');
    if (!_audienceMatches(message.data)) return;
    _showNotification(message);
  }

  void _handleBackgroundMessage(RemoteMessage message) {
    _logger.i('Opened message: ${message.notification?.title}');
    // A tap is a read even when the router is not built yet (cold start).
    final openedId = message.data['notification_id'] as String?;
    if (openedId != null && openedId.isNotEmpty) {
      _markNotificationRead(openedId);
    }
    if (!_audienceMatches(message.data)) return;
    _routeWhenReady(Map<String, dynamic>.from(message.data));
  }

  Future<void> deactivateTokensOnLogout() async {
    try {
      final client = Supabase.instance.client;
      if (client.auth.currentUser != null) {
        final deviceId = _deviceId ?? await DeviceIdentity.getOrCreate();
        _deviceId = deviceId;
        await client.rpc(
          'deactivate_device_tokens',
          params: {
            'p_device_id': deviceId,
            'p_app': _ref.read(appFlavorProvider).name,
          },
        );
      }

      _heartbeat?.cancel();
      _heartbeat = null;
      await _realtime.unsubscribeAll();
      _lastToken = null;
      _boundUserId = null;

      _logger.i('Tokens deactivated on logout');
    } catch (e) {
      _logger.e('Failed to deactivate tokens on logout', e);
    }
  }

  Future<void> subscribeToTopic(String topic) async {
    try {
      await _messaging.subscribeToTopic(topic);
    } catch (e) {
      _logger.e('Failed to subscribe to topic: $topic', e);
    }
  }

  Future<void> unsubscribeFromTopic(String topic) async {
    try {
      await _messaging.unsubscribeFromTopic(topic);
    } catch (e) {
      _logger.e('Failed to unsubscribe from topic: $topic', e);
    }
  }

  void dispose() {
    _heartbeat?.cancel();
  }
}
