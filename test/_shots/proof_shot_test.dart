import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/delivery_proof/no_code_delivery_page.dart';
import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_card.dart';

import '../delivery_proof_widgets_test.dart' show FakeProofApi, proofTestApp;

void main() {
  for (final scene in ['captain', 'customer', 'admin', 'photo']) {
    for (final lang in ['ar', 'en']) {
      for (final dark in [false, true]) {
        testWidgets('$scene $lang $dark', (t) async {
          for (final entry in {
            'Cairo': [
              'assets/fonts/Cairo-400.ttf',
              'assets/fonts/Cairo-700.ttf',
            ],
            'MaterialIcons': [
              '/tmp/w/fl/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ],
          }.entries) {
            final f = FontLoader(entry.key);
            for (final p in entry.value) {
              f.addFont(
                Future.value(ByteData.sublistView(File(p).readAsBytesSync())),
              );
            }
            await f.load();
          }
          t.view.physicalSize = const Size(640, 2600);
          t.view.devicePixelRatio = 2;
          final api = ShotProofApi();
          final key = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: key,
              child: proofTestApp(
                scene == 'captain'
                    ? const NoCodeDeliveryPage(
                        rideId: 'fixture',
                        driverId: 'fixture',
                      )
                    : Scaffold(
                        body: SingleChildScrollView(
                          child: DeliveryProofCard(
                            rideId: 'fixture',
                            admin: scene == 'admin',
                          ),
                        ),
                      ),
                api,
                locale: lang,
                dark: dark,
                scale: 2,
              ),
            ),
          );
          await t.pumpAndSettle();
          if (scene == 'photo') {
            HttpOverrides.global = ShotHttpOverrides();
            await t.tap(
              find.text(
                lang == 'ar' ? 'عرض صورة التسليم' : 'View delivery photo',
              ),
            );
            await t.pumpAndSettle();
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 500)),
            );
            await t.pumpAndSettle();
          }
          expect(t.takeException(), isNull);
          await t.runAsync(() async {
            final im =
                await (key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 2);
            final d = await im.toByteData(format: ui.ImageByteFormat.png);
            File('/tmp/proof_${scene}_${lang}_${dark ? 'dark' : 'light'}.png')
                .writeAsBytesSync(d!.buffer.asUint8List());
          });
          await t.pumpWidget(const SizedBox());
        });
      }
    }
  }
}

class ShotProofApi extends FakeProofApi {
  @override
  Future<String> photoUrl(String path) async =>
      'https://fixture.invalid/photo.png';
}

class ShotHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => ShotClient();
}

class ShotClient implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => ShotRequest();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class ShotRequest implements HttpClientRequest {
  @override
  final HttpHeaders headers = ShotHeaders();
  @override
  Future<HttpClientResponse> close() async => ShotResponse();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class ShotHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class ShotResponse extends Stream<List<int>> implements HttpClientResponse {
  final bytes = File('/tmp/proof_fixture.png').readAsBytesSync();
  @override
  int get statusCode => 200;
  @override
  int get contentLength => bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
