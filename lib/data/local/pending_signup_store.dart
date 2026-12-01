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
    this.userId,
    this.createdAtMs,
    this.attempts = 0,
    this.fullName,
    this.phone,
    this.files = const {},
  });

  final String email;

  /// The auth user created at signup. A flush only runs for this same user.
  final String? userId;
  final int? createdAtMs;

  /// Failed upload attempts so far.
  final int attempts;
  final String userType;
  final String language;
  final String? fullName;
  final String? phone;

  /// Picked files by slot: id_card, profile_photo, trade_license,
  /// driving_license. Value = (file name, bytes).
  final Map<String, ({String name, Uint8List bytes})> files;
}

class PendingSignupStore {
  /// The cache folder is not part of iOS or Android device backups, so the
  /// kept documents never leave the phone through a backup.
  PendingSignupStore({
    Future<Directory> Function()? dirProvider,
    DateTime Function()? now,
  }) : _dirProvider = dirProvider ?? getApplicationCacheDirectory,
       _now = now ?? DateTime.now;

  static const Duration ttl = Duration(days: 7);
  static const int maxAttempts = 5;
  static const String _prefix = 'pending_signup_';

  final DateTime Function() _now;

  final Future<Directory> Function() _dirProvider;

  static String _key(String email) => '$_prefix${email.trim().toLowerCase()}';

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
          'userId': p.userId,
          'createdAtMs': _now().millisecondsSinceEpoch,
          'attempts': 0,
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
      final created = m['createdAtMs'] as int?;
      if (created == null ||
          _now().difference(DateTime.fromMillisecondsSinceEpoch(created)) >
              ttl) {
        await clear(email);
        return null;
      }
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
        userId: m['userId'] as String?,
        createdAtMs: created,
        attempts: (m['attempts'] as int?) ?? 0,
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

  /// Counts a failed upload. After [maxAttempts] the kept files are wiped.
  Future<void> recordFailure(String email) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(email));
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final n = ((m['attempts'] as int?) ?? 0) + 1;
      if (n >= maxAttempts) {
        await clear(email);
        return;
      }
      m['attempts'] = n;
      await prefs.setString(_key(email), jsonEncode(m));
    } catch (_) {}
  }

  /// Wipes every kept signup older than [ttl]. Run at app start.
  Future<void> purgeExpired() async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys().where((k) => k.startsWith(_prefix))) {
        final email = k.substring(_prefix.length);
        try {
          final m = jsonDecode(prefs.getString(k)!) as Map<String, dynamic>;
          final created = m['createdAtMs'] as int?;
          if (created == null ||
              _now().difference(DateTime.fromMillisecondsSinceEpoch(created)) >
                  ttl) {
            await clear(email);
          }
        } catch (_) {
          await clear(email);
        }
      }
    } catch (_) {}
  }

  /// Wipes everything kept (used on sign out).
  Future<void> clearAll() async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys().where((k) => k.startsWith(_prefix))) {
        await clear(k.substring(_prefix.length));
      }
    } catch (_) {}
  }
}
