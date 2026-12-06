import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/core/storage/r2_asset_storage.dart';
import 'package:delwaqty/services/logger/app_logger.dart';

class _Logger extends Mock implements AppLogger {}

const String _publicUrl =
    'https://pub-test.r2.dev/uid/products/1_abcd1234.jpg';
const String _uploadUrl =
    'https://acct.r2.cloudflarestorage.com/delwaqty-assets/uid/products/1_abcd1234.jpg?X-Amz-Signature=abc';

Map<String, dynamic> _signed({
  String cacheControl = 'public, max-age=31536000, immutable',
}) => {
  'key': 'uid/products/1_abcd1234.jpg',
  'upload_url': _uploadUrl,
  'public_url': _publicUrl,
  'content_type': 'image/jpeg',
  'cache_control': cacheControl,
};

void main() {
  late _Logger logger;

  setUp(() {
    logger = _Logger();
    when(() => logger.w(any())).thenReturn(null);
  });

  R2AssetStorage build({
    required R2FunctionInvoker invoke,
    required http.Client client,
    R2LegacyUpload? legacyUpload,
    R2LegacyRemove? legacyRemove,
  }) => R2AssetStorage(
    invoke: invoke,
    legacyUpload:
        legacyUpload ??
        ({
          required String folder,
          required Uint8List bytes,
          required String contentType,
          String? categoryId,
        }) async => 'https://legacy.example/$folder',
    legacyRemove: legacyRemove ?? (bucket, path) async {},
    logger: logger,
    httpClient: client,
  );

  final bytes = Uint8List.fromList([1, 2, 3, 4]);

  test('returns the CDN url only after the PUT succeeded', () async {
    final requests = <http.Request>[];
    final storage = build(
      invoke: (name, body) async {
        expect(name, R2AssetStorage.functionName);
        expect(body['action'], 'put');
        expect(body['folder'], R2AssetStorage.folderProducts);
        expect(body['content_type'], 'image/jpeg');
        expect(body['size'], bytes.length);
        return _signed();
      },
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('', 200);
      }),
    );

    final url = await storage.uploadImage(
      folder: R2AssetStorage.folderProducts,
      bytes: bytes,
      contentType: 'image/jpeg',
    );

    expect(url, _publicUrl);
    expect(requests, hasLength(1));
    expect(requests.single.method, 'PUT');
    expect(requests.single.headers['Content-Type'], 'image/jpeg');
    expect(requests.single.headers['Cache-Control'], contains('immutable'));
  });

  test('a PUT that never succeeds throws instead of returning a url', () async {
    var puts = 0;
    final storage = build(
      invoke: (name, body) async => _signed(),
      client: MockClient((request) async {
        puts++;
        return http.Response('boom', 500);
      }),
    );

    await expectLater(
      storage.uploadImage(
        folder: R2AssetStorage.folderProducts,
        bytes: bytes,
        contentType: 'image/jpeg',
      ),
      throwsA(isA<ServerException>()),
    );
    // One retry for a 5xx, and then it gives up: no url, nothing to save.
    expect(puts, 2);
  });

  test('a rejected signature is not retried', () async {
    var puts = 0;
    final storage = build(
      invoke: (name, body) async => _signed(),
      client: MockClient((request) async {
        puts++;
        return http.Response('denied', 403);
      }),
    );

    await expectLater(
      storage.uploadImage(
        folder: R2AssetStorage.folderProducts,
        bytes: bytes,
        contentType: 'image/jpeg',
      ),
      throwsA(isA<ServerException>()),
    );
    expect(puts, 1);
  });

  test('an oversized image never reaches the function', () async {
    var invoked = false;
    final storage = build(
      invoke: (name, body) async {
        invoked = true;
        return _signed();
      },
      client: MockClient((request) async => http.Response('', 200)),
    );

    await expectLater(
      storage.uploadImage(
        folder: R2AssetStorage.folderProducts,
        bytes: Uint8List(R2AssetStorage.maxBytes + 1),
        contentType: 'image/jpeg',
      ),
      throwsA(isA<ServerException>()),
    );
    expect(invoked, isFalse);
  });

  test('category uploads carry the category id', () async {
    Map<String, dynamic>? sent;
    final storage = build(
      invoke: (name, body) async {
        sent = body;
        return _signed();
      },
      client: MockClient((request) async => http.Response('', 200)),
    );

    await storage.uploadImage(
      folder: R2AssetStorage.folderCategories,
      bytes: bytes,
      contentType: 'image/png',
      categoryId: '8b0d2d43-0f4f-4a1b-9d3e-0f5a1c2b3d4e',
    );

    expect(sent?['folder'], R2AssetStorage.folderCategories);
    expect(sent?['category_id'], '8b0d2d43-0f4f-4a1b-9d3e-0f5a1c2b3d4e');
  });

  test('a failed delete is swallowed and logged', () async {
    final storage = build(
      invoke: (name, body) async => throw const ServerException(message: 'x'),
      client: MockClient((request) async => http.Response('', 200)),
    );

    await storage.deleteByUrl(_publicUrl);

    verify(() => logger.w(any())).called(1);
  });

  test('falls back to the Supabase path when R2 is not configured', () async {
    var legacyCalls = 0;
    final storage = build(
      invoke: (name, body) async => throw const R2NotConfiguredException(),
      client: MockClient((request) async {
        fail('no PUT should reach R2 when it is not configured');
      }),
      legacyUpload:
          ({
            required String folder,
            required Uint8List bytes,
            required String contentType,
            String? categoryId,
          }) async {
            legacyCalls++;
            expect(folder, R2AssetStorage.folderProducts);
            expect(contentType, 'image/jpeg');
            return 'https://legacy.example/profile-photos/uid/products/1.jpg';
          },
    );

    final url = await storage.uploadImage(
      folder: R2AssetStorage.folderProducts,
      bytes: bytes,
      contentType: 'image/jpeg',
    );

    expect(legacyCalls, 1);
    expect(url, 'https://legacy.example/profile-photos/uid/products/1.jpg');
  });
}
