import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/data/datasources/remote/supabase_auth_data_source.dart';
import 'package:delwaqty/data/datasources/remote/supabase_profile_data_source.dart';
import 'package:delwaqty/data/models/user_model.dart';
import 'package:delwaqty/data/repositories/user_repository_impl.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

class _Auth extends Mock implements SupabaseAuthDataSource {}

class _Profiles extends Mock implements SupabaseProfileDataSource {}

class _Logger extends Mock implements AppLogger {}

sb.User _authUser() => sb.User(
  id: 'u1',
  appMetadata: const {},
  userMetadata: const {'full_name': 'Mona'},
  aud: 'authenticated',
  createdAt: '2026-01-01T00:00:00Z',
);

void main() {
  late _Auth auth;
  late _Profiles profiles;
  late UserRepositoryImpl repo;

  setUpAll(() {
    registerFallbackValue(
      UserModel(id: 'x', email: '', fullName: '', createdAt: DateTime(2026)),
    );
  });

  setUp(() {
    auth = _Auth();
    profiles = _Profiles();
    repo = UserRepositoryImpl(auth, profiles, _Logger());
    when(() => auth.currentSupabaseUser).thenReturn(_authUser());
  });

  test(
    'a network failure is reported, not papered over by an insert',
    () async {
      when(() => profiles.getProfile('u1'))
          .thenThrow(Exception('SocketException: Failed host lookup'));

      await expectLater(repo.getCurrentUser(), throwsA(isA<ServerException>()));
      verifyNever(() => profiles.createProfile(any()));
    },
  );

  test('a genuinely missing row is repaired with a default profile', () async {
    when(() => profiles.getProfile('u1')).thenThrow(
      const sb.PostgrestException(message: 'no rows', code: 'PGRST116'),
    );
    when(() => profiles.createProfile(any()))
        .thenAnswer((inv) async => inv.positionalArguments.first as UserModel);

    final user = await repo.getCurrentUser();

    expect(user.id, 'u1');
    verify(() => profiles.createProfile(any())).called(1);
  });
}
