import 'dart:io';
import 'dart:typed_data';

import 'package:delwaqty/data/local/pending_signup_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tmp;
  late PendingSignupStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('pending_signup_test');
    store = PendingSignupStore(dirProvider: () async => tmp);
  });
  tearDown(() async => tmp.delete(recursive: true));

  PendingSignup sample(String email) => PendingSignup(
    email: email,
    userType: 'driver',
    language: 'ar',
    fullName: 'Test Driver',
    phone: '0100',
    files: {
      'id_card': (name: 'id.jpg', bytes: Uint8List.fromList([1, 2, 3])),
      'driving_license': (name: 'dl.png', bytes: Uint8List.fromList([9, 8])),
    },
  );

  test(
    'save then load returns the same files, email is case-insensitive',
    () async {
      await store.save(sample('A@B.com'));
      final p = await store.load('a@b.COM');
      expect(p, isNotNull);
      expect(p!.userType, 'driver');
      expect(p.language, 'ar');
      expect(p.files['id_card']!.bytes, [1, 2, 3]);
      expect(p.files['driving_license']!.name, 'dl.png');
    },
  );

  test('clear removes metadata and files', () async {
    await store.save(sample('a@b.com'));
    await store.clear('a@b.com');
    expect(await store.load('a@b.com'), isNull);
    expect(Directory('${tmp.path}/pending_signup').listSync().isEmpty, isTrue);
  });

  test('another email sees nothing', () async {
    await store.save(sample('a@b.com'));
    expect(await store.load('c@d.com'), isNull);
  });
}
