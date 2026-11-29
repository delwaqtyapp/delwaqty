import 'package:flutter/services.dart';

/// Android FLAG_SECURE: blocks screenshots and the recent-apps preview while
/// the saved-accounts login screen is open. No-op where the channel is absent.
abstract final class SecureScreen {
  static const _channel = MethodChannel('com.delwaqty.app/secure_screen');

  static Future<void> set(bool secure) async {
    try {
      await _channel.invokeMethod<bool>('set', {'secure': secure});
    } catch (_) {}
  }
}
