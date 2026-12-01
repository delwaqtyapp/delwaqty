import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Signup details that could not be saved because email confirmation left the
/// new user without a session (storage and profile writes need one). They stay
/// on this device, in the app's private folder, until the first signed-in
/// session for the same email uploads them; then they are deleted.
class PendingSignup {
  const PendingSignup({
    required this.email,
    required this.userType,
    required this.language,
    this.fullName,
    this.phone,
    this.files = const {},
  });

  final String email;
  final String userType;
  final String language;
  final String? fullName;
  final String? phone;

  /// Picked files by slot: id_card, profile_photo, trade_license,
  /// driving_license. Value = (file name, bytes).
  final Map<String, ({String name, Uint8List bytes})> files;
}

class PendingSignupStore {
  PendingSignupStore({Future<Directory> Function()? dirProvider})
    : _dirProvider = dirProvider ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _dirProvider;

  static String _key(String email) =>
      'pending_signup_${email.trim().toLowerCase()}';

  static String _safe(String email) => base64Url
      .encode(utf8.encode(email.trim().toLowerCase()))
      .replaceAll('=', '');

  Future<Directory> _folder(String email) async {
    final base = await _dirProvider();
    return Directory('${base.path}/pending_signup/${_safe(email)}');
  }

  /// Best effort: never throws. Web has no private file area, so nothing is kept.
  Future<void> save(PendingSignup p) async {
    if (kIsWeb) return;
    try {
      final dir = await _folder(p.email);
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      final slots = <String, String>{};
      for (final e in p.files.entries) {
        final f = File('${dir.path}/${e.key}');
        await f.writeAsBytes(e.value.bytes, flush: true);
        slots[e.key] = e.value.name;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key(p.email),
        jsonEncode({
          'userType': p.userType,
          'language': p.language,
          'fullName': p.fullName,
          'phone': p.phone,
          'files': slots,
        }),
      );
    } catch (_) {}
  }

  Future<PendingSignup?> load(String email) async {
    if (kIsWeb) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(email));
      if (raw == null) return null;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final dir = await _folder(email);
      final files = <String, ({String name, Uint8List bytes})>{};
      for (final e in (m['files'] as Map<String, dynamic>).entries) {
        final f = File('${dir.path}/${e.key}');
        if (await f.exists()) {
          files[e.key] = (
            name: e.value as String,
            bytes: await f.readAsBytes(),
          );
        }
      }
      return PendingSignup(
        email: email.trim().toLowerCase(),
        userType: m['userType'] as String,
        language: (m['language'] as String?) ?? 'en',
        fullName: m['fullName'] as String?,
        phone: m['phone'] as String?,
        files: files,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clear(String email) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(email));
      final dir = await _folder(email);
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}
