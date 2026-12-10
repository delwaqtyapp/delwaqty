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
class MapsProxyClient {
  MapsProxyClient({required SupabaseClient client})
    : _functions = client.functions;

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
    try {
      final res = await _functions
          .invoke('maps-proxy', body: body)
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
