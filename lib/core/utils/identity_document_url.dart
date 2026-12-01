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
