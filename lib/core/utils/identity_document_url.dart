import 'package:supabase_flutter/supabase_flutter.dart';

/// How long a signed URL minted for viewing an identity document stays valid:
/// long enough for the admin to open the file, short enough that a leaked
/// link dies on its own.
const int identityDocumentSignedUrlSeconds = 300;

/// The `users.id_card_url` / `trade_license_url` / `driving_license_url`
/// columns hold either a legacy public URL (uploaded before the private
/// bucket routing, storage audit S8) or, for anything uploaded since, the
/// storage PATH inside the private `identity-documents` bucket.
///
/// Resolves either shape to something a viewer can show: legacy http(s)
/// values pass through unchanged; paths get a short-lived signed URL.
Future<String> resolveIdentityDocumentUrl(
  SupabaseClient client,
  String storedValue,
) {
  return resolveIdentityDocumentValue(
    storedValue,
    (path, expiresInSeconds) => client.storage
        .from('identity-documents')
        .createSignedUrl(path, expiresInSeconds),
  );
}

/// The testable core of [resolveIdentityDocumentUrl]: http(s) values pass
/// through untouched; anything else is treated as an identity-documents
/// storage path and handed to [sign] with
/// [identityDocumentSignedUrlSeconds].
Future<String> resolveIdentityDocumentValue(
  String storedValue,
  Future<String> Function(String path, int expiresInSeconds) sign,
) {
  if (storedValue.startsWith('http://') || storedValue.startsWith('https://')) {
    return Future.value(storedValue);
  }
  return sign(storedValue, identityDocumentSignedUrlSeconds);
}

class _UrlCacheEntry {
  const _UrlCacheEntry(this.future, this.createdAt);

  final Future<String> future;
  final DateTime createdAt;
}

final Map<String, _UrlCacheEntry> _urlCache = {};

/// [resolveIdentityDocumentUrl] with a session cache (#1075): one sign per
/// stored value, entries re-signed after 240 seconds (the signed URL itself
/// lives 300), and a failed sign is evicted at once so the next call retries
/// instead of caching a broken image forever.
Future<String> cachedIdentityDocumentUrl(
  SupabaseClient client,
  String storedValue,
) {
  final now = DateTime.now();
  final cached = _urlCache[storedValue];
  if (cached != null &&
      now.difference(cached.createdAt) < const Duration(seconds: 240)) {
    return cached.future;
  }
  final future = resolveIdentityDocumentUrl(client, storedValue).then(
    (value) => value,
    onError: (Object error) {
      _urlCache.remove(storedValue);
      throw error;
    },
  );
  _urlCache[storedValue] = _UrlCacheEntry(future, now);
  return future;
}
