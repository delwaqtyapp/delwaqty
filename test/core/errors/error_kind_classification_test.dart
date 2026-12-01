import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/errors/exceptions.dart';

class _Pg implements Exception {
  _Pg(this.code, this.message);
  final String code;
  final String message;
}

void main() {
  test('only 23505 is a conflict; other 23xxx are not', () {
    expect(classifyAppError(_Pg('23505', 'dup')), AppErrorKind.conflict);
    for (final c in ['23502', '23503', '23514']) {
      expect(classifyAppError(_Pg(c, 'x')), AppErrorKind.unknown, reason: c);
    }
  });

  test('PostgREST schema-cache errors are server issues', () {
    for (final c in ['PGRST202', 'PGRST200', 'PGRST204']) {
      expect(classifyAppError(_Pg(c, 'x')), AppErrorKind.server, reason: c);
    }
  });

  test('42501 stays forbidden, PGRST301 stays unauthenticated', () {
    expect(classifyAppError(_Pg('42501', 'x')), AppErrorKind.forbidden);
    expect(
      classifyAppError(_Pg('PGRST301', 'x')),
      AppErrorKind.unauthenticated,
    );
  });

  test('storage bucket-not-found and mime refusal are server issues', () {
    expect(
      classifyAppError(Exception('Bucket not found')),
      AppErrorKind.server,
    );
    expect(
      classifyAppError(
        Exception('mime type application/octet-stream is not supported'),
      ),
      AppErrorKind.server,
    );
  });

  test('storage RLS refusal is still forbidden', () {
    expect(
      classifyAppError(Exception('new row violates row-level security policy')),
      AppErrorKind.forbidden,
    );
  });

  test('auth status codes', () {
    expect(
      classifyAppError(const AuthException(message: 'a', statusCode: 403)),
      AppErrorKind.forbidden,
    );
    expect(
      classifyAppError(const AuthException(message: 'a', statusCode: 429)),
      AppErrorKind.server,
    );
    expect(
      classifyAppError(const AuthException(message: 'a', statusCode: 422)),
      AppErrorKind.unknown,
    );
    expect(
      classifyAppError(const AuthException(message: 'a', statusCode: 400)),
      AppErrorKind.unauthenticated,
    );
    expect(
      classifyAppError(const AuthException(message: 'a')),
      AppErrorKind.unauthenticated,
    );
  });
}
