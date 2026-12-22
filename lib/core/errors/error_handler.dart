import 'package:delwaqty/core/errors/failures.dart';
import 'package:delwaqty/core/errors/exceptions.dart';

/// Fixed failure texts. The UI maps these back to localized strings (see
/// `authFailureText`), so the Arabic here is only a last-resort fallback.
const String kNetworkFailureText =
    'لا يوجد اتصال بالإنترنت. يرجى التحقق من الشبكة.';
const String kTimeoutFailureText = 'انتهت مهلة الطلب. يرجى المحاولة مرة أخرى.';
const String kServerFailureText = 'خطأ في الخادم. يرجى المحاولة لاحقاً.';

/// Thrown by the auth data source for any transport or malformed-response failure
/// of the username sign-in path. English by design (data layer); the UI maps it.
const String kSignInUnavailableText = 'Sign in is temporarily unavailable.';
const String kInvalidCredentialsText = 'Invalid username or password.';
const String kTooManyAttemptsText =
    'Too many attempts. Please try again later.';
const String kSessionFailureText = 'انتهت الجلسة. يرجى تسجيل الدخول مرة أخرى.';
const String kForbiddenFailureText = 'ليس لديك صلاحية لتنفيذ هذا الإجراء.';
const String kNotFoundFailureText = 'المورد غير موجود.';
const String kRateLimitFailureText = 'طلبات كثيرة جداً. يرجى الانتظار قليلاً.';
const String kRateLimitWaitPrefix = 'طلبات كثيرة جداً. يرجى الانتظار ';
const String kUnexpectedFailureText = 'حدث خطأ غير متوقع.';

/// True when [text] is a transport/library exception string that must never be
/// shown to a person (host names, errno, request URIs, exception class names).
bool looksLikeRawTransportError(String text) {
  final t = text.toLowerCase();
  return t.contains('socketexception') ||
      t.contains('clientexception') ||
      t.contains('handshakeexception') ||
      t.contains('failed host lookup') ||
      t.contains('errno =') ||
      t.contains('connection refused') ||
      t.contains('connection reset') ||
      t.contains('network is unreachable') ||
      t.contains('connection closed') ||
      t.contains('xmlhttprequest') ||
      t.contains('retryablefetch');
}

bool _looksLikeRawTimeout(String text) {
  final t = text.toLowerCase();
  return t.contains('timeoutexception') ||
      t.contains('timed out') ||
      t.contains('future not completed');
}

bool _looksLikeBadRefreshToken(String text) {
  final t = text.toLowerCase();
  return t.contains('refresh_token_not_found') ||
      t.contains('refresh_token_already_used') ||
      t.contains('invalid refresh token') ||
      t.contains('refresh token not found');
}

Failure handleException(Object error) {
  final raw = error is AppException ? error.message : error.toString();
  if (looksLikeRawTransportError(raw)) {
    return const Failure.network(message: kNetworkFailureText);
  }
  if (_looksLikeRawTimeout(raw)) {
    return const Failure.network(message: kTimeoutFailureText);
  }
  if (_looksLikeBadRefreshToken(raw)) {
    return const Failure.auth(message: kSessionFailureText);
  }
  if (error is AppException) {
    return switch (error) {
      ServerException(:final message, :final statusCode) => Failure.server(
        message: _friendlyMessage(message, statusCode),
      ),
      CacheException(:final message) => Failure.cache(message: message),
      NetworkException(:final message) => Failure.network(message: message),
      AuthException(:final message) => Failure.auth(
        message: message.toLowerCase() == 'invalid login credentials'
            ? kInvalidCredentialsText
            : message,
      ),
      TimeoutException(:final message) => Failure.network(message: message),
      RateLimitException(:final message, :final retryAfter) => Failure.server(
        message: retryAfter != null
            ? '$kRateLimitWaitPrefix${retryAfter.inSeconds} ثانية.'
            : message,
      ),
      UnexpectedException(:final message) => Failure.unexpected(
        message: message,
      ),
    };
  }

  final message = error.toString();
  if (message.contains('SocketException') ||
      message.contains('Connection refused') ||
      message.contains('Network is unreachable')) {
    return const Failure.network(message: kNetworkFailureText);
  }
  if (message.contains('TimeoutException') || message.contains('Timed out')) {
    return const Failure.network(message: kTimeoutFailureText);
  }

  return const Failure.unexpected(message: kUnexpectedFailureText);
}

String _friendlyMessage(String message, int? statusCode) {
  if (statusCode == 401) return kSessionFailureText;
  if (statusCode == 403) return kForbiddenFailureText;
  if (statusCode == 404) return kNotFoundFailureText;
  if (statusCode == 429) return kRateLimitFailureText;
  if (statusCode != null && statusCode >= 500) {
    return kServerFailureText;
  }
  return message;
}
