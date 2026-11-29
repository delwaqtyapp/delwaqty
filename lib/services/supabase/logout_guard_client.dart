import 'package:http/http.dart' as http;

/// Lets the customer app log out on this phone WITHOUT revoking the server
/// session, so a saved account keeps working with its saved token.
///
/// Only the single `logout` call made while [keepServerSession] is true is
/// answered locally (204). Every other request passes through untouched, and
/// an ordinary log out still revokes the session on the server.
class LogoutGuardClient extends http.BaseClient {
  LogoutGuardClient([http.Client? inner]) : _inner = inner ?? http.Client();

  final http.Client _inner;

  static bool keepServerSession = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (keepServerSession &&
        request.method == 'POST' &&
        request.url.path.endsWith('/auth/v1/logout')) {
      keepServerSession = false;
      return Future.value(http.StreamedResponse(const Stream.empty(), 204));
    }
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}
