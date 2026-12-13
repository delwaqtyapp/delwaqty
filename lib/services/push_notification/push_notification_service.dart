import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
import 'package:delwaqty/services/push_notification/new_order_alert.dart';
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

// Dedicated channel for new merchant orders: high importance, and a
// longer ringtone than the default short ping, so a new order is hard
// to miss. Raw resource: android/app/src/main/res/raw/
// new_order_ringtone.wav. The in-app loop uses the same sound as a
// Flutter asset: assets/sounds/new_order_alert.wav.
const _newOrdersChannelId = 'new_orders';
String get _newOrdersChannelName => _deviceIsEnglish
    ? 'new orders'
    : '\u0637\u0644\u0628\u0627\u062A \u062C\u062F\u064A\u062F\u0629';
String get _newOrdersChannelDescription => _deviceIsEnglish
    ? 'New orders that need your attention'
    : '\u0637\u0644\u0628\u0627\u062A \u062C\u062F\u064A\u062F\u0629 \u062A\u062D\u062A\u0627\u062C \u0627\u0646\u062A\u0628\u0627\u0647\u0643';
const _newOrdersChannelSound = RawResourceAndroidNotificationSound(
  'new_order_ringtone',
);

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) =>
    _backgroundHandler(message, AppFlavor.customer);

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandlerAdmin(RemoteMessage message) =>
    _backgroundHandler(message, AppFlavor.admin);

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandlerDriver(RemoteMessage message) =>
    _backgroundHandler(message, AppFlavor.driver);

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandlerProvider(
  RemoteMessage message,
) => _backgroundHandler(message, AppFlavor.provider);

/// Each standalone app registers its own flavor's entry-point wrapper, so the
/// background isolate DOES know the flavor after all and can gate
/// audience-targeted pushes (Low #1245). Untagged messages still show,
/// matching backend behavior for untagged tokens.
Future<void> _backgroundHandler(RemoteMessage message, AppFlavor flavor) async {
  if (!_audienceMatches(message.data, flavor: flavor)) return;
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
  await _localNotifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(
        AndroidNotificationChannel(
          _newOrdersChannelId,
          _newOrdersChannelName,
          description: _newOrdersChannelDescription,
          importance: Importance.high,
          sound: _newOrdersChannelSound,
        ),
      );
}

/// True when an FCM data payload is a merchant order notice. send-push
/// only forwards type / notification_id / audience / deep_link, so there
/// is no action field to read here: a merchant 'order' push is a new
/// order, or a cancellation by someone else. Both go on the new-orders
/// channel.
bool _isNewOrderPush(Map<String, dynamic> data) =>
    data['type'] == 'order' &&
    data['deep_link'] == '/merchant-dashboard/orders';

Future<void> _showNotification(RemoteMessage message) async {
  // Data-only messages (no notification payload) used to be dropped
  // silently (Area A finding 21). Build from message.data instead.
  // The audience gate lives in the per-flavor background entry-point
  // wrappers (Low #1245); the server also targets by flavor (tokens are
  // registered per-flavor), and the foreground + realtime paths still gate
  // with the real flavor.
  final notification = message.notification;
  final title =
      notification?.title ??
      (message.data['title'] as String?) ??
      (_deviceIsEnglish ? 'Delwaqty' : 'دلوقتي');
  final body = notification?.body ?? message.data['body'] as String?;
  await _showLocalNotification(
    title: title,
    body: body,
    payload: jsonEncode(message.data),
    stableId: message.data['notification_id'] as String?,
    isNewOrder: _isNewOrderPush(message.data),
  );
}

Future<void> _showLocalNotification({
  String? title,
  String? body,
  String? payload,
  String? stableId,
  bool isNewOrder = false,
}) async {
  if (title == null && body == null) return;
  await _localNotifications.show(
    // Never bare (title ?? body).hashCode: same-title messages collided
    // and overwrote each other. Prefer the stable notification id (which
    // also dedupes re-delivery); otherwise mix in the wall clock.
    id: stableId != null
        ? stableId.hashCode & 0x7fffffff
        : (DateTime.now().millisecondsSinceEpoch.remainder(1 << 31) ^
                  (title ?? body ?? '').hashCode) &
              0x7fffffff,
    title: title,
    body: body,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        isNewOrder ? _newOrdersChannelId : _notificationChannelId,
        isNewOrder ? _newOrdersChannelName : _notificationChannelName,
        channelDescription: isNewOrder
            ? _newOrdersChannelDescription
            : _notificationChannelDescription,
        importance: Importance.high,
        priority: Priority.high,
        sound: isNewOrder ? _newOrdersChannelSound : null,
      ),
    ),
    payload: payload,
  );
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
/// for untagged tokens. [flavor] overrides the cached [_activeFlavor]: tap
/// handlers resolve it from the navigator context (cold start can reach a
/// tap before initialize() sets [_activeFlavor], so the customer default
/// would wrongly drop a driver/merchant/provider tap).
bool _audienceMatches(Map<String, dynamic> data, {AppFlavor? flavor}) {
  final raw = (data['audience'] ?? '').toString().trim().toLowerCase();
  if (raw.isEmpty || raw == 'all' || raw == 'broadcast') return true;
  return raw == (flavor ?? _activeFlavor).name;
}

/// The running flavor as seen from any live navigator context, falling
/// back to the cached [_activeFlavor]. Main-isolate only: the background
/// isolate has no navigator context, so it cannot call this — it gates via
/// its own per-flavor entry-point handler instead.
AppFlavor _resolveFlavor() {
  final anyContext =
      rootNavigatorKey.currentContext ??
      adminNavigatorKey.currentContext ??
      driverRootNavigatorKey.currentContext ??
      providerRootNavigatorKey.currentContext;
  if (anyContext == null) return _activeFlavor;
  try {
    return ProviderScope.containerOf(anyContext).read(appFlavorProvider);
  } catch (_) {
    return _activeFlavor;
  }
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
  // Audience check FIRST (Area A finding 22): the old code marked the
  // notification read before checking the audience, so tapping a
  // wrong-audience notification wrongly marked the user's own copy read.
  // (The update itself is still scoped to the user's own rows by the
  // notifications UPDATE policy — this fix is ordering, not scoping.)
  // Resolve the flavor from the navigator context: on a cold-start tap
  // _activeFlavor may still be its customer default.
  if (!_audienceMatches(data, flavor: _resolveFlavor())) return;
  final tapId = data['notification_id'] as String?;
  if (tapId != null && tapId.isNotEmpty) {
    _markNotificationRead(tapId);
  }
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
      // Set the flavor first, independent of the push permission: the
      // realtime in-app path gates on it too, and a denied permission used
      // to leave the customer default here, so a driver/merchant/provider
      // app silently dropped every notification addressed to it. On a
      // cold-start tap there may be no navigator context yet either, so
      // _resolveFlavor() falls back to this value.
      _activeFlavor = _ref.read(appFlavorProvider);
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
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'user_id',
              value: userId,
            ),
            callback: (payload) async {
              final record = payload.newRecord;
              final title = record['title'] as String?;
              final body = record['body'] as String?;
              if (title == null && body == null) return;

              final recordUserId = record['user_id'] as String?;
              final isOwn = recordUserId == userId;
              if (!isOwn) return;
              if (!_audienceMatches(record)) return;

              _logger.i('Realtime notification: $title');

              // A muted room suppresses its in-app alert; calls always alert.
              // The room id rides in data.entity_id (619).
              final type = record['type'] as String? ?? '';
              final data = record['data'];
              final entityId = data is Map
                  ? data['entity_id'] as String?
                  : null;
              final muted =
                  !type.contains('call') && await _isRoomMuted(entityId);
              if (muted) {
                _ref.invalidate(unreadCountProvider);
                _ref.invalidate(unreadCountStreamProvider);
                _ref.invalidate(notificationsProvider);
                onRealtimeNotification?.call(record);
                return;
              }
              // A new order (495: data action 'new') goes on the
              // dedicated new-orders channel and starts the repeating
              // in-app alert for the provider app. A cancellation
              // notice for the same order stops it.
              final isNewOrder =
                  type == 'order' &&
                  data is Map &&
                  data['entity_type'] == 'order' &&
                  data['action'] == 'new';
              final isOrderCancelled =
                  type == 'order' &&
                  data is Map &&
                  data['action'] == 'cancelled';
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
                isNewOrder: isNewOrder,
              );
              if (entityId != null && entityId.isNotEmpty) {
                if (isNewOrder) {
                  if (_resolveFlavor() == AppFlavor.provider) {
                    unawaited(NewOrderAlert.start(entityId));
                  }
                } else if (isOrderCancelled) {
                  unawaited(NewOrderAlert.stop(entityId));
                }
              }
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

  /// True when the chat room is muted from its options sheet.
  Future<bool> _isRoomMuted(String? roomId) async {
    if (roomId == null || roomId.isEmpty) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool('chat_muted_$roomId') ?? false;
    } catch (_) {
      return false;
    }
  }

  void _handleBackgroundMessage(RemoteMessage message) {
    _logger.i('Opened message: ${message.notification?.title}');
    // Audience check FIRST (Area A finding 22): never mark a
    // wrong-audience notification read. Resolve the flavor from the
    // navigator context (see _handleNotificationTap).
    if (!_audienceMatches(message.data, flavor: _resolveFlavor())) return;
    final openedId = message.data['notification_id'] as String?;
    if (openedId != null && openedId.isNotEmpty) {
      _markNotificationRead(openedId);
    }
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
      _logger.i('Tokens deactivated on logout');
    } catch (e) {
      _logger.e('Failed to deactivate tokens on logout', e);
    } finally {
      // Local teardown must not depend on the server call: a failed RPC used
      // to keep the heartbeat and the realtime channel of the signed-out
      // user running.
      _heartbeat?.cancel();
      _heartbeat = null;
      _lastToken = null;
      _boundUserId = null;
      try {
        await _realtime.unsubscribeAll();
      } catch (e) {
        _logger.e('Failed to close realtime channels on logout', e);
      }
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
