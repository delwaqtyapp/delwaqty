import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/customer/search/domain/entities/geo_point.dart';
import 'package:delwaqty/features/customer/search/domain/entities/place_details.dart';
import 'package:delwaqty/features/customer/search/domain/entities/place_suggestion.dart';
import 'package:delwaqty/features/customer/search/domain/entities/search_session.dart';
import 'package:delwaqty/features/customer/search/domain/geocoding_provider.dart';
import 'package:delwaqty/services/maps/maps_proxy_client.dart';

/// Server-backed [GeocodingProvider] (step 3 of the Maps REST → backend move).
///
/// Places / Geocoding calls go through the `maps-proxy` edge function, which
/// holds the Google server key. The client never sees a Maps key and never
/// calls Google's Maps webservices directly. The session token is created
/// client-side and forwarded to the proxy unchanged, so billing sessions
/// still start on the first keystroke, not per keystroke.
class MapsProxyProvider implements GeocodingProvider {
  MapsProxyProvider({required SupabaseClient client, this.regionCode = 'eg'})
    : _proxy = MapsProxyClient(client: client);

  final MapsProxyClient _proxy;
  final String regionCode;

  @override
  String get id => 'maps_proxy';

  @override
  bool get usesSessionTokens => true;

  @override
  Future<List<PlaceSuggestion>> autocomplete({
    required String query,
    required String languageCode,
    GeoPoint? origin,
    SearchSession? session,
  }) async {
    if (query.trim().isEmpty) return [];
    final params = <String, String>{
      'input': query,
      'language': languageCode,
      'components': 'country:$regionCode',
    };
    if (origin != null) {
      params['location'] = '${origin.latitude},${origin.longitude}';
      params['radius'] = '50000';
      params['origin'] = '${origin.latitude},${origin.longitude}';
    }
    final data = await _call(
      kind: 'autocomplete',
      params: params,
      sessionToken: session?.token,
    );
    final predictions = (data['predictions'] as List?) ?? const [];
    return predictions
        .map((p) {
          final m = p as Map<String, dynamic>;
          final structured =
              m['structured_formatting'] as Map<String, dynamic>? ?? const {};
          return PlaceSuggestion(
            placeId: m['place_id'] as String? ?? '',
            primaryText:
                structured['main_text'] as String? ??
                m['description'] as String? ??
                '',
            secondaryText: structured['secondary_text'] as String? ?? '',
            distanceMeters: (m['distance_meters'] as num?)?.toInt(),
            types: ((m['types'] as List?) ?? const [])
                .map((e) => e.toString())
                .toList(),
          );
        })
        .where((s) => s.placeId.isNotEmpty)
        .toList();
  }

  @override
  Future<PlaceDetails> details({
    required String placeId,
    required String languageCode,
    SearchSession? session,
  }) async {
    final data = await _call(
      kind: 'details',
      params: {
        'place_id': placeId,
        'language': languageCode,
        'fields': 'place_id,name,formatted_address,geometry,type',
      },
      sessionToken: session?.token,
    );
    final result = data['result'] as Map<String, dynamic>?;
    if (result == null) {
      throw const GeocodingException(GeocodingErrorKind.notFound);
    }
    return _detailsFromResult(result);
  }

  @override
  Future<PlaceDetails?> reverseGeocode({
    required GeoPoint point,
    required String languageCode,
  }) async {
    final data = await _call(
      kind: 'reverse-geocode',
      params: {
        'latlng': '${point.latitude},${point.longitude}',
        'language': languageCode,
      },
    );
    final results = (data['results'] as List?) ?? const [];
    if (results.isEmpty) return null;
    final first = results.first as Map<String, dynamic>;
    final geometry = first['geometry'] as Map<String, dynamic>?;
    final loc = geometry?['location'] as Map<String, dynamic>?;
    return PlaceDetails(
      placeId: first['place_id'] as String? ?? '',
      name: first['formatted_address'] as String? ?? '',
      formattedAddress: first['formatted_address'] as String? ?? '',
      location: loc != null
          ? GeoPoint(
              (loc['lat'] as num).toDouble(),
              (loc['lng'] as num).toDouble(),
            )
          : point,
      types: ((first['types'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  @override
  Future<List<PlaceDetails>> nearbySearch({
    required GeoPoint point,
    required String languageCode,
    String? keyword,
    int radiusMeters = 1500,
  }) async {
    // The maps-proxy (v1) has no nearbySearch kind and no live caller
    // reaches this method. Fail loudly rather than silently returning
    // nothing; serving it needs a nearbySearch kind in the proxy.
    throw const GeocodingException(
      GeocodingErrorKind.unknown,
      'nearbySearch is not served by the maps proxy',
    );
  }

  PlaceDetails _detailsFromResult(Map<String, dynamic> result) {
    final geometry = result['geometry'] as Map<String, dynamic>?;
    final loc = geometry?['location'] as Map<String, dynamic>?;
    return PlaceDetails(
      placeId: result['place_id'] as String? ?? '',
      name:
          result['name'] as String? ??
          result['formatted_address'] as String? ??
          '',
      formattedAddress:
          result['formatted_address'] as String? ??
          result['vicinity'] as String? ??
          '',
      location: loc != null
          ? GeoPoint(
              (loc['lat'] as num).toDouble(),
              (loc['lng'] as num).toDouble(),
            )
          : const GeoPoint(0, 0),
      types: ((result['types'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  Future<Map<String, dynamic>> _call({
    required String kind,
    required Map<String, String> params,
    String? sessionToken,
  }) async {
    try {
      return await _proxy.call(
        kind: kind,
        params: params,
        sessionToken: sessionToken,
      );
    } on MapsProxyException catch (e) {
      throw GeocodingException(_kindOf(e.error), e.detail);
    }
  }

  static GeocodingErrorKind _kindOf(String error) {
    switch (error) {
      case 'rateLimited':
        return GeocodingErrorKind.rateLimited;
      case 'denied':
      case 'unconfigured_maps_server_key':
        // The server key is not set: the client-side equivalent of the
        // old "missing key" refusal.
        return GeocodingErrorKind.denied;
      case 'notFound':
        return GeocodingErrorKind.notFound;
      case 'network':
        return GeocodingErrorKind.network;
      default:
        return GeocodingErrorKind.unknown;
    }
  }
}
