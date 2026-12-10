import 'package:supabase_flutter/supabase_flutter.dart';

/// Error returned by the `maps-proxy` edge function.
///
/// [error] is the proxy's error name — the `GeocodingErrorKind` names for
/// Google failures (`rateLimited`, `denied`, `notFound`, `unknown`,
/// `network`), plus `unconfigured_maps_server_key` when the server key is
/// not set. [detail] carries the proxy's detail string, if any.
class MapsProxyException implements Exception {
  const MapsProxyException(this.error, [this.detail, this.statusCode]);

  final String error;
  final String? detail;
  final int? statusCode;

  @override
  String toString() => 'MapsProxyException($error): ${detail ?? ''}';
}

/// Thin transport for the `maps-proxy` edge function (step 1, PR #1572).
///
/// The client never sees a Maps key: it POSTs `{kind, params, sessiontoken?}`
/// and the function calls Google with the server key
/// (`GOOGLE_MAPS_SERVER_KEY`, set by the deploy/secrets lane — never in the
/// app). Success is Google's JSON verbatim (200); failures arrive as the
/// proxy's `{error, detail}` envelope, thrown here as [MapsProxyException]
/// so callers can map the error name to their own error kind.
///
/// The Supabase session token goes out as the `Authorization` header on
/// every call, explicitly — the handler attributes the call to its owner
/// from it. With no session (guest search) no header is passed and the
/// functions client falls back to the anon key.
class MapsProxyClient {
  MapsProxyClient({required SupabaseClient client})
    : _client = client,
      _functions = client.functions;

  final SupabaseClient _client;
  final FunctionsClient _functions;

  Future<Map<String, dynamic>> call({
    required String kind,
    required Map<String, String> params,
    String? sessionToken,
  }) async {
    final body = <String, dynamic>{
      'kind': kind,
      'params': params,
      if (sessionToken != null) 'sessiontoken': sessionToken,
    };
    // The session token goes out as the Authorization header, explicitly:
    // the gateway already verified it, and the handler attributes the call
    // to its owner from it. When there is no session (guest search), no
    // header is passed and the functions client falls back to the anon key
    // — guest search stays open. Read at call time, not construction time,
    // so sign-in / sign-out between calls is picked up.
    final accessToken = _client.auth.currentSession?.accessToken;
    try {
      final res = await _functions
          .invoke(
            'maps-proxy',
            body: body,
            headers: accessToken != null
                ? {'Authorization': 'Bearer $accessToken'}
                : null,
          )
          .timeout(const Duration(seconds: 10));
      if (res.status == 200) {
        final data = res.data;
        if (data is Map<String, dynamic>) return data;
        throw const MapsProxyException('unknown', 'malformed proxy response');
      }
      throw _fromStatus(res.status, res.data);
    } on FunctionException catch (e) {
      throw _fromStatus(e.status, e.details);
    } on MapsProxyException {
      rethrow;
    } on Exception catch (e) {
      throw MapsProxyException('network', e.toString());
    }
  }

  MapsProxyException _fromStatus(int? status, dynamic details) {
    final map = details is Map<String, dynamic> ? details : const {};
    final error = map['error'] as String? ?? 'unknown';
    final detail = map['detail'] as String?;
    return MapsProxyException(error, detail, status);
  }
}
