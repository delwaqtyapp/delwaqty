import 'dart:io';

import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/data/datasources/remote/supabase_auth_data_source.dart';
import 'package:delwaqty/data/datasources/remote/supabase_profile_data_source.dart';
import 'package:delwaqty/data/local/pending_signup_store.dart';
import 'package:delwaqty/data/repositories/auth_repository_impl.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends Mock implements SupabaseAuthDataSource {}

class _Profile extends Mock implements SupabaseProfileDataSource {}

class _Log extends Mock implements AppLogger {}

void main() {
  late Directory tmp;
  late _Auth auth;
  late AuthRepositoryImpl repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('auth_err_test');
    auth = _Auth();
    repo = AuthRepositoryImpl(
      auth,
      _Profile(),
      _Log(),
      pendingStore: PendingSignupStore(dirProvider: () async => tmp),
    );
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('a cancelled OAuth sign-in stays an AuthException', () async {
    when(() => auth.signInWithGoogle()).thenAnswer((_) async => false);
    await expectLater(
      repo.signInWithGoogle(),
      throwsA(
        isA<AuthException>().having(
          (e) => e.message,
          'message',
          contains('cancelled'),
        ),
      ),
    );
  });

  test('an unexpected failure is still wrapped as ServerException', () async {
    when(() => auth.signInWithGoogle()).thenThrow(StateError('boom'));
    await expectLater(repo.signInWithGoogle(), throwsA(isA<ServerException>()));
  });
}
