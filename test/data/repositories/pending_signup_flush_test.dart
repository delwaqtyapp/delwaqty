import 'dart:io';
import 'dart:typed_data';

import 'package:delwaqty/data/datasources/remote/supabase_auth_data_source.dart';
import 'package:delwaqty/data/datasources/remote/supabase_profile_data_source.dart';
import 'package:delwaqty/data/local/pending_signup_store.dart';
import 'package:delwaqty/data/models/user_model.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/data/repositories/auth_repository_impl.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends Mock implements SupabaseAuthDataSource {}

class _Profile extends Mock implements SupabaseProfileDataSource {}

class _Log extends Mock implements AppLogger {}

class _FakeUser extends Fake implements UserModel {
  _FakeUser([DateTime? created]) : createdAt = created ?? DateTime(2026, 12, 1);
  @override
  final DateTime createdAt;
}

void main() {
  late Directory tmp;
  late PendingSignupStore store;
  late _Auth auth;
  late _Profile profile;
  late AuthRepositoryImpl repo;
  var clock = DateTime(2026, 12, 1);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('flush_test');
    clock = DateTime(2026, 12, 1);
    store = PendingSignupStore(dirProvider: () async => tmp, now: () => clock);
    auth = _Auth();
    profile = _Profile();
    repo = AuthRepositoryImpl(auth, profile, _Log(), pendingStore: store);
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(_FakeUser());
  });
  tearDown(() async => tmp.delete(recursive: true));

  PendingSignup pending() => PendingSignup(
    email: 'a@b.com',
    userId: 'u1',
    userType: 'driver',
    language: 'ar',
    fullName: 'X',
    files: {
      'id_card': (name: 'id.jpg', bytes: Uint8List.fromList([1])),
    },
  );

  void stubRow(DateTime created) =>
      when(() => profile.getProfile(any()))
          .thenAnswer((_) async => _FakeUser(created));

  void stubUpload({Object? error}) {
    Future<String> answer(_) async {
      if (error != null) throw error;
      return 'u1/id_cards/id.jpg';
    }

    // flushPendingSignup passes allowExisting explicitly; the signup
    // document persist omits it (default false). A mocktail stub naming
    // allowExisting does not match a call that omits it, so stub both
    // call shapes.
    when(
      () => profile.uploadFile(
        userId: any(named: 'userId'),
        folder: any(named: 'folder'),
        bytes: any(named: 'bytes'),
        fileName: any(named: 'fileName'),
        allowExisting: any(named: 'allowExisting'),
      ),
    ).thenAnswer(answer);
    when(
      () => profile.uploadFile(
        userId: any(named: 'userId'),
        folder: any(named: 'folder'),
        bytes: any(named: 'bytes'),
        fileName: any(named: 'fileName'),
      ),
    ).thenAnswer(answer);
  }

  test('flush uploads, writes only the url column, then clears', () async {
    await store.save(pending());
    stubRow(DateTime(2026, 12, 1));
    stubUpload();
    when(
      () => profile.updateProfile(
        userId: any(named: 'userId'),
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async => _FakeUser());
    // updateProfile returns a UserModel we do not need; capture the args.
    await repo.flushPendingSignup('u1', 'a@b.com');
    final cap =
        verify(
              () => profile.updateProfile(
                userId: 'u1',
                data: captureAny(named: 'data'),
              ),
            ).captured.single
            as Map<String, dynamic>;
    expect(cap.keys, ['id_card_url']);
    verifyNever(() => profile.upsertProfile(any()));
    expect(await store.load('a@b.com'), isNull);
  });

  test('existing account: other user id never uploads', () async {
    await store.save(pending());
    stubUpload();
    await repo.flushPendingSignup('someone-else', 'a@b.com');
    verifyNever(
      () => profile.uploadFile(
        userId: any(named: 'userId'),
        folder: any(named: 'folder'),
        bytes: any(named: 'bytes'),
        fileName: any(named: 'fileName'),
        allowExisting: any(named: 'allowExisting'),
      ),
    );
    expect(await store.load('a@b.com'), isNotNull);
  });

  test('failed uploads keep files, then wipe after max attempts', () async {
    await store.save(pending());
    stubRow(DateTime(2026, 12, 1));
    stubUpload(error: Exception('network'));
    for (var i = 0; i < PendingSignupStore.maxAttempts - 1; i++) {
      await repo.flushPendingSignup('u1', 'a@b.com');
      expect(await store.load('a@b.com'), isNotNull);
    }
    await repo.flushPendingSignup('u1', 'a@b.com');
    expect(await store.load('a@b.com'), isNull);
  });

  test('old account row (not this signup) discards, never uploads', () async {
    await store.save(pending());
    stubRow(DateTime(2026, 6, 1));
    stubUpload();
    await repo.flushPendingSignup('u1', 'a@b.com');
    verifyNever(
      () => profile.uploadFile(
        userId: any(named: 'userId'),
        folder: any(named: 'folder'),
        bytes: any(named: 'bytes'),
        fileName: any(named: 'fileName'),
        allowExisting: any(named: 'allowExisting'),
      ),
    );
    expect(await store.load('a@b.com'), isNull);
  });

  test('7 day TTL wipe at start and on load', () async {
    await store.save(pending());
    clock = clock.add(const Duration(days: 8));
    await store.purgeExpired();
    expect(await store.load('a@b.com'), isNull);
    expect(tmp.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('clearAll wipes everything kept', () async {
    await store.save(pending());
    await store.clearAll();
    expect(await store.load('a@b.com'), isNull);
  });

  Future<void> signUp({required List<sb.UserIdentity>? identities}) async {
    when(
      () => auth.signUpWithEmail(
        email: any(named: 'email'),
        password: any(named: 'password'),
        fullName: any(named: 'fullName'),
        phone: any(named: 'phone'),
        phoneVerificationChallenge: any(named: 'phoneVerificationChallenge'),
        contactPhone: any(named: 'contactPhone'),
        userType: any(named: 'userType'),
        language: any(named: 'language'),
      ),
    ).thenAnswer(
      (_) async => sb.AuthResponse(
        user: sb.User(
          id: 'u1',
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-12-01T00:00:00Z',
          email: 'a@b.com',
          identities: identities,
        ),
      ),
    );
    try {
      await repo.signUpWithEmail(
        email: 'a@b.com',
        password: 'pw12345678',
        userType: UserType.driver,
        idCardBytes: Uint8List.fromList([1]),
        idCardFileName: 'id.jpg',
      );
    } catch (_) {}
  }

  test('signup for an existing email (no identities) keeps nothing', () async {
    await signUp(identities: const []);
    expect(await store.load('a@b.com'), isNull);
  });

  test('signup for a new identity keeps the files', () async {
    await signUp(
      identities: [
        sb.UserIdentity(
          id: 'i1',
          userId: 'u1',
          identityData: const {},
          identityId: 'i1',
          provider: 'email',
          lastSignInAt: '2026-12-01T00:00:00Z',
          createdAt: '2026-12-01T00:00:00Z',
        ),
      ],
    );
    expect((await store.load('a@b.com'))?.userId, 'u1');
  });

  // 2026-12-11 staging walk: signup issued a session, then the profile
  // upsert hit migration 797 (client INSERT into public.users revoked)
  // and the whole signup reported failure; the session only surfaced
  // after a reload. handle_new_user already creates the profile row.
  Future<dynamic> signUpWithSession({bool withIdCard = false}) async {
    const user = sb.User(
      id: 'u1',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-12-01T00:00:00Z',
      email: 'a@b.com',
    );
    when(
      () => auth.signUpWithEmail(
        email: any(named: 'email'),
        password: any(named: 'password'),
        fullName: any(named: 'fullName'),
        phone: any(named: 'phone'),
        phoneVerificationChallenge: any(named: 'phoneVerificationChallenge'),
        contactPhone: any(named: 'contactPhone'),
        userType: any(named: 'userType'),
        language: any(named: 'language'),
      ),
    ).thenAnswer(
      (_) async => sb.AuthResponse(
        user: user,
        session: sb.Session(
          accessToken: 'at-1',
          refreshToken: 'rt-1',
          tokenType: 'bearer',
          user: user,
        ),
      ),
    );
    return repo.signUpWithEmail(
      email: 'a@b.com',
      password: 'pw12345678',
      fullName: 'X',
      contactPhone: '+201000000000',
      idCardBytes: withIdCard ? Uint8List.fromList([1]) : null,
      idCardFileName: withIdCard ? 'id.jpg' : null,
    );
  }

  test('signup with session and no files writes no profile row', () async {
    final result = await signUpWithSession();
    expect(result.accessToken, 'at-1');
    verifyNever(() => profile.upsertProfile(any()));
    verifyNever(
      () => profile.updateProfile(
        userId: any(named: 'userId'),
        data: any(named: 'data'),
      ),
    );
  });

  test('signup with session and a file updates only the url column', () async {
    stubUpload();
    when(
      () => profile.updateProfile(
        userId: any(named: 'userId'),
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async => _FakeUser());
    final result = await signUpWithSession(withIdCard: true);
    expect(result.accessToken, 'at-1');
    final cap =
        verify(
              () => profile.updateProfile(
                userId: 'u1',
                data: captureAny(named: 'data'),
              ),
            ).captured.single
            as Map<String, dynamic>;
    expect(cap.keys, ['id_card_url']);
    verifyNever(() => profile.upsertProfile(any()));
  });

  test(
    'document failure after session issued keeps signup, saves pending',
    () async {
      stubUpload(error: Exception('network'));
      final result = await signUpWithSession(withIdCard: true);
      expect(result.accessToken, 'at-1');
      expect((await store.load('a@b.com'))?.userId, 'u1');
    },
  );
}
