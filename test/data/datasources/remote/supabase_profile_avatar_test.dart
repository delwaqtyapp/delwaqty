import 'dart:typed_data';

import 'package:delwaqty/data/datasources/remote/supabase_profile_data_source.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Client extends Mock implements SupabaseClient {}

class _Logger extends Mock implements AppLogger {}

void main() {
  late _Client client;
  late SupabaseProfileDataSource source;

  setUp(() {
    client = _Client();
    source = SupabaseProfileDataSource(client, _Logger());
  });

  test('uploadAvatar refuses a file type it cannot label', () async {
    await expectLater(
      source.uploadAvatar(
        userId: 'u-1',
        bytes: Uint8List(10),
        fileName: 'avatar.exe',
      ),
      throwsArgumentError,
    );
    verifyNever(() => client.storage);
  });

  test('uploadAvatar refuses an image over the 5 MB cap', () async {
    await expectLater(
      source.uploadAvatar(
        userId: 'u-1',
        bytes: Uint8List(5 * 1024 * 1024 + 1),
        fileName: 'avatar.jpg',
      ),
      throwsArgumentError,
    );
    verifyNever(() => client.storage);
  });
}
