import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/customer/search/data/providers/maps_proxy_provider.dart';
import 'package:delwaqty/features/customer/search/domain/entities/geo_point.dart';
import 'package:delwaqty/features/customer/search/domain/entities/search_session.dart';
import 'package:delwaqty/features/customer/search/domain/geocoding_provider.dart';

class MockSupabaseClient extends Mock implements SupabaseClient {}

class MockFunctionsClient extends Mock implements FunctionsClient {}

class MockGoTrueClient extends Mock implements GoTrueClient {}

class MockSession extends Mock implements Session {}

/// The file is named for the provider it used to cover (Google Places over
/// direct REST). It now covers the server-backed replacement,
/// [MapsProxyProvider]: same parsing, same session-token contract, no
/// client key and no direct call to Google's Maps webservices.
void main() {
  late MockSupabaseClient client;
  late MockFunctionsClient functions;
  late MockGoTrueClient auth;

  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue(<String, String>{});
  });

  setUp(() {
    client = MockSupabaseClient();
    functions = MockFunctionsClient();
    auth = MockGoTrueClient();
    when(() => client.functions).thenReturn(functions);
    when(() => client.auth).thenReturn(auth);
    // Default: no session (guest). Signed-in tests override this.
    when(() => auth.currentSession).thenReturn(null);
  });

  MapsProxyProvider provider() => MapsProxyProvider(client: client);

  void stubInvoke(dynamic answer) {
    when(
      () => functions.invoke(
        'maps-proxy',
        body: any(named: 'body'),
        headers: any(named: 'headers'),
      ),
    ).thenAnswer((_) async {
      if (answer is Exception) throw answer;
      return answer as FunctionResponse;
    });
  }

  Map<String, dynamic> capturedBody() {
    final captured = verify(
      () => functions.invoke(
        'maps-proxy',
        body: captureAny(named: 'body'),
        headers: any(named: 'headers'),
      ),
    ).captured;
    return captured.single as Map<String, dynamic>;
  }

  Map<String, String>? capturedHeaders() {
    final captured = verify(
      () => functions.invoke(
        'maps-proxy',
        body: any(named: 'body'),
        headers: captureAny(named: 'headers'),
      ),
    ).captured;
    return captured.single as Map<String, String>?;
  }

  group('MapsProxyProvider.autocomplete', () {
    test('parses predictions and forwards session token, no key', () async {
      stubInvoke(
        FunctionResponse(
          data: {
            'status': 'OK',
            'predictions': [
              {
                'place_id': 'abc',
                'structured_formatting': {
                  'main_text': 'Cairo Tower',
                  'secondary_text': 'Gezira, Cairo',
                },
                'types': ['tourist_attraction'],
                'distance_meters': 1200,
              },
            ],
          },
          status: 200,
        ),
      );
      final results = await provider().autocomplete(
        query: 'cairo',
        languageCode: 'ar',
        origin: const GeoPoint(30.0, 31.0),
        session: const SearchSession('tok-1'),
      );
      expect(results, hasLength(1));
      expect(results.first.placeId, 'abc');
      expect(results.first.primaryText, 'Cairo Tower');
      expect(results.first.secondaryText, 'Gezira, Cairo');
      expect(results.first.distanceMeters, 1200);
      final body = capturedBody();
      expect(body['kind'], 'autocomplete');
      // The session token travels top-level, unchanged; the key never does.
      expect(body['sessiontoken'], 'tok-1');
      final params = body['params'] as Map<String, dynamic>;
      expect(params.containsKey('key'), isFalse);
      expect(params.containsKey('sessiontoken'), isFalse);
      expect(params['language'], 'ar');
      expect(params['components'], 'country:eg');
      expect(params['location'], '30.0,31.0');
      expect(params['radius'], '50000');
      expect(params['origin'], '30.0,31.0');
    });

    test('empty query returns empty without a request', () async {
      var called = false;
      when(
        () => functions.invoke(
          'maps-proxy',
          body: any(named: 'body'),
          headers: any(named: 'headers'),
        ),
      ).thenAnswer((_) async {
        called = true;
        return FunctionResponse(
          data: {'status': 'OK', 'predictions': []},
          status: 200,
        );
      });
      final results = await provider().autocomplete(
        query: '   ',
        languageCode: 'en',
      );
      expect(results, isEmpty);
      expect(called, isFalse);
    });

    test('proxy rateLimited maps to rateLimited', () async {
      stubInvoke(
        FunctionException(status: 429, details: {'error': 'rateLimited'}),
      );
      await expectLater(
        provider().autocomplete(query: 'x', languageCode: 'en'),
        throwsA(
          isA<GeocodingException>().having(
            (e) => e.kind,
            'kind',
            GeocodingErrorKind.rateLimited,
          ),
        ),
      );
    });

    test('proxy denied maps to denied with the detail', () async {
      stubInvoke(
        FunctionException(
          status: 403,
          details: {'error': 'denied', 'detail': 'bad key'},
        ),
      );
      await expectLater(
        provider().autocomplete(query: 'x', languageCode: 'en'),
        throwsA(
          isA<GeocodingException>()
              .having((e) => e.kind, 'kind', GeocodingErrorKind.denied)
              .having((e) => e.message, 'message', 'bad key'),
        ),
      );
    });

    test(
      'unconfigured proxy maps to denied, like the old missing key',
      () async {
        stubInvoke(
          FunctionException(
            status: 401,
            details: {'error': 'unconfigured_maps_server_key'},
          ),
        );
        await expectLater(
          provider().autocomplete(query: 'x', languageCode: 'en'),
          throwsA(
            isA<GeocodingException>().having(
              (e) => e.kind,
              'kind',
              GeocodingErrorKind.denied,
            ),
          ),
        );
      },
    );

    test('transport failure maps to network', () async {
      stubInvoke(Exception('socket closed'));
      await expectLater(
        provider().autocomplete(query: 'x', languageCode: 'en'),
        throwsA(
          isA<GeocodingException>().having(
            (e) => e.kind,
            'kind',
            GeocodingErrorKind.network,
          ),
        ),
      );
    });
  });

  group('MapsProxyProvider.details', () {
    test('parses place details and forwards session token', () async {
      stubInvoke(
        FunctionResponse(
          data: {
            'status': 'OK',
            'result': {
              'place_id': 'p1',
              'name': 'Home',
              'formatted_address': 'Nasr City, Cairo',
              'geometry': {
                'location': {'lat': 30.05, 'lng': 31.34},
              },
              'types': ['premise'],
            },
          },
          status: 200,
        ),
      );
      final details = await provider().details(
        placeId: 'p1',
        languageCode: 'en',
        session: const SearchSession('tok-2'),
      );
      expect(details.name, 'Home');
      expect(details.formattedAddress, 'Nasr City, Cairo');
      expect(details.location, const GeoPoint(30.05, 31.34));
      final body = capturedBody();
      expect(body['kind'], 'details');
      expect(body['sessiontoken'], 'tok-2');
      final params = body['params'] as Map<String, dynamic>;
      expect(params['place_id'], 'p1');
      expect(params.containsKey('key'), isFalse);
    });

    test('zero results throws notFound', () async {
      stubInvoke(
        FunctionResponse(data: {'status': 'ZERO_RESULTS'}, status: 200),
      );
      await expectLater(
        provider().details(placeId: 'p1', languageCode: 'en'),
        throwsA(
          isA<GeocodingException>().having(
            (e) => e.kind,
            'kind',
            GeocodingErrorKind.notFound,
          ),
        ),
      );
    });
  });

  group('MapsProxyProvider.reverseGeocode', () {
    test('returns null on zero results', () async {
      stubInvoke(
        FunctionResponse(
          data: {'status': 'ZERO_RESULTS', 'results': []},
          status: 200,
        ),
      );
      final result = await provider().reverseGeocode(
        point: const GeoPoint(0, 0),
        languageCode: 'en',
      );
      expect(result, isNull);
    });

    test('parses the first result', () async {
      stubInvoke(
        FunctionResponse(
          data: {
            'status': 'OK',
            'results': [
              {
                'place_id': 'r1',
                'formatted_address': 'Nasr City, Cairo',
                'geometry': {
                  'location': {'lat': 30.05, 'lng': 31.34},
                },
                'types': ['locality'],
              },
            ],
          },
          status: 200,
        ),
      );
      final result = await provider().reverseGeocode(
        point: const GeoPoint(30.05, 31.34),
        languageCode: 'en',
      );
      expect(result?.placeId, 'r1');
      expect(result?.formattedAddress, 'Nasr City, Cairo');
      expect(result?.location, const GeoPoint(30.05, 31.34));
      final body = capturedBody();
      expect(body['kind'], 'reverse-geocode');
      final params = body['params'] as Map<String, dynamic>;
      expect(params['latlng'], '30.05,31.34');
      expect(params.containsKey('key'), isFalse);
    });
  });

  group('MapsProxyProvider.nearbySearch', () {
    test('throws unknown: the proxy has no nearbySearch kind', () async {
      await expectLater(
        provider().nearbySearch(
          point: const GeoPoint(30.0, 31.0),
          languageCode: 'en',
        ),
        throwsA(
          isA<GeocodingException>().having(
            (e) => e.kind,
            'kind',
            GeocodingErrorKind.unknown,
          ),
        ),
      );
      verifyNever(
        () => functions.invoke(
          'maps-proxy',
          body: any(named: 'body'),
          headers: any(named: 'headers'),
        ),
      );
    });
  });

  group('MapsProxyClient session token', () {
    // The Supabase session token goes out as the Authorization header on
    // every proxy call when there is a session (so the handler can
    // attribute the call to its owner), and no Authorization header is
    // sent when there is no session — the functions client then falls back
    // to the anon key, which is what keeps guest search open. Without
    // these tests, a refactor could drop the explicit header while every
    // other test stays green and signed-in calls would stop being
    // attributable (or guest search would break if the header were forced).
    test('sends the session token as Authorization when signed in', () async {
      final session = MockSession();
      when(() => session.accessToken).thenReturn('session-token-xyz');
      when(() => auth.currentSession).thenReturn(session);
      stubInvoke(
        FunctionResponse(
          data: {'status': 'OK', 'predictions': []},
          status: 200,
        ),
      );

      await provider().autocomplete(query: 'cai', languageCode: 'en');

      expect(capturedHeaders(), {'Authorization': 'Bearer session-token-xyz'});
    });

    test('sends no Authorization header when there is no session', () async {
      stubInvoke(
        FunctionResponse(
          data: {'status': 'OK', 'predictions': []},
          status: 200,
        ),
      );

      await provider().autocomplete(query: 'cai', languageCode: 'en');

      expect(capturedHeaders(), isNull);
    });
  });
}
