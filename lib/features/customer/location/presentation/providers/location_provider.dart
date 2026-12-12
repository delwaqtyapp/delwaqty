import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/services/maps/android_cert_headers.dart';
import 'package:delwaqty/config/app_config.dart';
import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/services/logger/app_logger.dart';

class UserLocation {
  const UserLocation({
    required this.latitude,
    required this.longitude,
    required this.detailedAddress,
    this.accuracyMeters,
  });

  final double latitude;
  final double longitude;
  final String detailedAddress;
  final double? accuracyMeters;
}

final userLocationProvider =
    AsyncNotifierProvider<UserLocationNotifier, UserLocation?>(
      UserLocationNotifier.new,
    );

/// A GPS fix this tight is good enough to place a delivery pin. (A 1 m target
/// is not reachable on phones and made the lookup spin for the full cap.)
const double precisionTargetMeters = 20.0;

/// Above this the fix is only approximate and the user is nudged to adjust the pin.
const double approximateLocationMeters = 100.0;

/// Completes with [fallback] when [future] has not finished within [limit]
/// (or throws). Used so a platform call that never answers cannot leave a
/// caller (and its spinner) waiting forever.
Future<T> withDeadline<T>(Future<T> future, Duration limit, T fallback) =>
    future
        .timeout(limit, onTimeout: () => fallback)
        .catchError((_) => fallback);

/// Upper bound for one "use my location" request: GNSS attempts plus
/// geocoding. After this the caller gets whatever was found, or null.
const locationRequestCap = Duration(seconds: 20);
const _geocodeCap = Duration(seconds: 6);
const _nativeGeocodeCap = Duration(seconds: 5);

class UserLocationNotifier extends AsyncNotifier<UserLocation?> {
  DateTime? _lastRefreshAttempt;

  /// Minimum gap between automatic refreshes (start, app resume) so a quick
  /// background/foreground flip does not wake the GNSS again.
  static const resumeRefreshMinGap = Duration(minutes: 2);

  @override
  Future<UserLocation?> build() async {
    ref.watch(localeProvider);
    _lastRefreshAttempt = DateTime.now();
    return _determinePosition();
  }

  /// Refreshes the fix and publishes it to [state]. A failed refresh (null)
  /// keeps the previous fix: a transient timeout must not erase a good one.
  Future<UserLocation?> refreshDeep() async {
    final value = await _determinePosition(deepPrecision: true);
    if (value != null) {
      _lastRefreshAttempt = DateTime.now();
      state = AsyncData(value);
    }
    return value;
  }

  /// Refreshes the fix and publishes it to [state] (see [refreshDeep]).
  Future<UserLocation?> refreshQuick() async {
    final value = await _determinePosition();
    if (value != null) {
      _lastRefreshAttempt = DateTime.now();
      state = AsyncData(value);
    }
    return value;
  }

  /// Refresh on app resume, throttled: at most one attempt per
  /// [resumeRefreshMinGap], and never while another refresh is running.
  Future<UserLocation?> refreshOnResume() {
    if (state.isLoading) return Future.value(state.value);
    final last = _lastRefreshAttempt;
    if (last != null && DateTime.now().difference(last) < resumeRefreshMinGap) {
      return Future.value(state.value);
    }
    _lastRefreshAttempt = DateTime.now();
    return refreshQuick();
  }

  Future<UserLocation?> refreshDeepLocked() async {
    final clock = Stopwatch()..start();
    UserLocation? best;
    for (var attempt = 0; attempt < 3; attempt++) {
      final remaining = locationRequestCap - clock.elapsed;
      // A later attempt needs room to finish; otherwise keep what we have.
      if (attempt > 0 && remaining < const Duration(seconds: 10)) break;
      final value = await withDeadline<UserLocation?>(
        _determinePosition(deepPrecision: true),
        remaining,
        null,
      );
      if (value == null) return best;
      final accuracy = value.accuracyMeters;
      if (best == null ||
          (accuracy != null &&
              accuracy > 0 &&
              (best.accuracyMeters == null ||
                  best.accuracyMeters! <= 0 ||
                  accuracy < best.accuracyMeters!))) {
        best = value;
      }
      if (accuracy != null &&
          accuracy > 0 &&
          accuracy <= precisionTargetMeters) {
        return value;
      }
    }
    return best;
  }

  Future<UserLocation?> _determinePosition({bool deepPrecision = false}) async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return null;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return null;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return null;
      }

      final position = await _bestAvailablePosition(
        deepPrecision: deepPrecision,
      );
      if (position == null) {
        return null;
      }

      final detailedAddress = await withDeadline<String>(
        _reverseGeocode(position.latitude, position.longitude, _appLanguage()),
        _geocodeCap,
        '',
      );

      return UserLocation(
        latitude: position.latitude,
        longitude: position.longitude,
        detailedAddress: detailedAddress,
        accuracyMeters: position.accuracy > 0 ? position.accuracy : null,
      );
    } catch (e) {
      ref.read(loggerProvider).e('Failed to get location', e);
      return null;
    }
  }

  Future<String> reverseGeocodePoint(double latitude, double longitude) {
    return _getAddressFromLatLng(latitude, longitude, _appLanguage());
  }

  Future<String> _getAddressFromLatLng(
    double lat,
    double lng,
    String language,
  ) {
    return _reverseGeocode(lat, lng, language);
  }

  Future<UserLocation> setCustomCoordinates({
    required double latitude,
    required double longitude,
    String? addressOverride,
  }) async {
    final trimmed = addressOverride?.trim();
    var resolvedAddress = (trimmed != null && trimmed.isNotEmpty)
        ? trimmed
        : await _getAddressFromLatLng(latitude, longitude, _appLanguage());
    if (resolvedAddress.isEmpty) {
      resolvedAddress =
          '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
    }
    final location = UserLocation(
      latitude: latitude,
      longitude: longitude,
      detailedAddress: resolvedAddress,
      accuracyMeters: 1.0,
    );
    state = AsyncData(location);
    return location;
  }

  static const _maxFixAge = Duration(minutes: 2);
  static const _maxLastKnownAge = Duration(minutes: 10);

  Future<Position?> _bestAvailablePosition({bool deepPrecision = false}) async {
    final lastKnown = await _safeGetLastKnown();
    if (_isFreshAndPrecise(lastKnown)) return lastKnown;

    if (!deepPrecision && lastKnown != null) {
      final lastKnownAge = DateTime.now().difference(lastKnown.timestamp);
      if (lastKnownAge >= const Duration(seconds: -30) &&
          lastKnownAge <= const Duration(minutes: 2) &&
          lastKnown.accuracy > 0 &&
          lastKnown.accuracy <= 15.0) {
        return lastKnown;
      }
    }

    final waitSeconds = deepPrecision && !_isUsableLastKnown(lastKnown)
        ? 12
        : 8;
    final precise = await _acquirePreciseFix(
      deepPrecision: deepPrecision,
      waitSeconds: waitSeconds,
    );
    if (precise != null) return precise;

    if (_isUsableLastKnown(lastKnown)) return lastKnown;
    return null;
  }

  bool _isFreshTimestamp(DateTime timestamp) {
    final age = DateTime.now().difference(timestamp).inMilliseconds;
    return age >= -30000 && age <= _maxFixAge.inMilliseconds;
  }

  bool _isFresh(Position? position) =>
      position != null && _isFreshTimestamp(position.timestamp);

  bool _hasLiveGnss(Position position) =>
      position is! AndroidPosition || position.satellitesUsedInFix > 0;

  bool _isFreshAndVerified(Position? position) =>
      _isFresh(position) && _hasLiveGnss(position!);

  bool _isFreshAndPrecise(Position? position) {
    if (!_isFreshAndVerified(position)) return false;
    final accuracy = position!.accuracy;
    return accuracy > 0 && accuracy <= 8.0;
  }

  bool _isUsableLastKnown(Position? position) {
    if (position == null) return false;
    final age = DateTime.now().difference(position.timestamp).inMilliseconds;
    if (age < -30000 || age > _maxLastKnownAge.inMilliseconds) return false;
    if (_hasLiveGnss(position)) return true;
    return position.accuracy > 0 && position.accuracy <= 500;
  }

  Future<Position?> _acquirePreciseFix({
    bool deepPrecision = false,
    int? waitSeconds,
  }) async {
    final completer = Completer<Position?>();
    Position? best;
    StreamSubscription<Position>? subscription;
    final timeout = waitSeconds ?? (deepPrecision ? 12 : 8);
    final targetMeters = deepPrecision ? 8.0 : 15.0;
    final timer = Timer(Duration(seconds: timeout), () {
      subscription?.cancel();
      if (!completer.isCompleted) completer.complete(best);
    });
    try {
      subscription =
          Geolocator.getPositionStream(
            locationSettings: LocationSettings(
              accuracy: deepPrecision
                  ? LocationAccuracy.bestForNavigation
                  : LocationAccuracy.best,
              timeLimit: Duration(seconds: timeout),
            ),
          ).listen(
            (position) {
              if (!_isFreshTimestamp(position.timestamp)) return;
              final accuracy = position.accuracy;
              if (best == null ||
                  (accuracy > 0 &&
                      (best!.accuracy <= 0 || accuracy < best!.accuracy))) {
                best = position;
              }
              if (_hasLiveGnss(position) &&
                  accuracy > 0 &&
                  accuracy <= targetMeters) {
                timer.cancel();
                subscription?.cancel();
                if (!completer.isCompleted) completer.complete(position);
              }
            },
            onError: (_) {
              timer.cancel();
              if (!completer.isCompleted) completer.complete(best);
            },
            onDone: () {
              timer.cancel();
              if (!completer.isCompleted) completer.complete(best);
            },
            cancelOnError: true,
          );
    } catch (_) {
      timer.cancel();
      if (!completer.isCompleted) completer.complete(best);
    }
    return completer.future;
  }

  Future<Position?> _safeGetLastKnown() async {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }

  static const _geocodeCacheKey = 'location_geocode_cache_v3';
  static const _geocodeCacheTtl = Duration(hours: 24);
  static const _geocodeCacheMaxEntries = 200;

  String _appLanguage() {
    try {
      return ref.read(localeProvider).languageCode;
    } catch (_) {
      return 'ar';
    }
  }

  Future<Map<String, String>> _readGeocodeCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_geocodeCacheKey);
      if (raw == null) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return {};
      final now = DateTime.now().millisecondsSinceEpoch;
      final result = <String, String>{};
      decoded.forEach((key, value) {
        if (value is! Map<String, dynamic>) return;
        final address = value['a'];
        final timestamp = value['t'];
        if (address is String &&
            address.isNotEmpty &&
            timestamp is int &&
            now - timestamp < _geocodeCacheTtl.inMilliseconds) {
          result[key] = address;
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeGeocodeCache(Map<String, String> cache) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final entries = cache.entries.map(
        (e) => MapEntry(e.key, {'a': e.value, 't': now}),
      );
      final data = Map<String, dynamic>.fromEntries(
        entries.take(_geocodeCacheMaxEntries),
      );
      await prefs.setString(_geocodeCacheKey, jsonEncode(data));
    } catch (_) {}
  }

  static const MethodChannel _nativeGeocoder = MethodChannel(
    'com.delwaqty.app/geocoder',
  );

  Future<String> _reverseGeocode(
    double lat,
    double lng,
    String language,
  ) async {
    final logger = ref.read(loggerProvider);
    final separator = language == 'ar' ? '،' : ',';
    final cacheKey =
        '${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)}@$language';
    final cache = await _readGeocodeCache();
    final cached = cache[cacheKey];
    if (cached != null && cached.isNotEmpty) return cached;

    // Android system Geocoder (Google backend, no API key required) — highest
    // precision and immune to Maps API key restrictions.
    final native = await _nativeReverseGeocode(lat, lng, language);
    if (native != null && native.isNotEmpty) {
      cache[cacheKey] = native;
      await _writeGeocodeCache(cache);
      return native;
    }

    final results = await Future.wait([
      _googleStructuredAddress(lat, lng, language, logger),
      _photonStructuredAddress(lat, lng, language, logger),
      _nominatimStructuredAddress(lat, lng, language, logger),
      _nearestNamedPlace(lat, lng, language, logger),
    ]);

    final google = results[0] as ({String address, bool hasNamed})?;
    final photon = results[1] as ({String address, bool hasNamed})?;
    final osm = results[2] as ({String address, bool hasNamed})?;
    final nearestName = results[3] as String?;

    var address = '';
    var hasNamed = false;
    if (google != null && google.address.isNotEmpty) {
      address = google.address;
      hasNamed = google.hasNamed;
    } else if (photon != null && photon.address.isNotEmpty) {
      address = photon.address;
      hasNamed = photon.hasNamed;
    } else if (osm != null && osm.address.isNotEmpty) {
      address = osm.address;
      hasNamed = osm.hasNamed;
    }

    if (address.isEmpty) return '';

    if (!hasNamed && nearestName != null) {
      final firstPart = address.split(RegExp('[،,]')).first.trim();
      if (nearestName != firstPart) {
        address = '$nearestName$separator $address';
      }
    }

    final result = _cleanAddress(address, language);
    if (result.isNotEmpty) {
      cache[cacheKey] = result;
      await _writeGeocodeCache(cache);
    }
    return result;
  }

  Future<String?> _nativeReverseGeocode(
    double lat,
    double lng,
    String language,
  ) async {
    try {
      final result = await _nativeGeocoder
          .invokeMethod<Map<Object?, Object?>>('reverseGeocode', {
            'lat': lat,
            'lng': lng,
            'language': language,
            'maxResults': 1,
          })
          .timeout(_nativeGeocodeCap);
      final addressLine = result?['addressLine'] as String?;
      if (addressLine == null || addressLine.isEmpty) return null;
      final cleaned = _cleanAddress(addressLine, language);
      if (cleaned.isEmpty) return null;
      final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(cleaned);
      if (language == 'ar' && !hasArabic) return null;
      if (language == 'en' && hasArabic) return null;
      return cleaned;
    } catch (e) {
      ref.read(loggerProvider).d('Native geocoder failed: $e');
      return null;
    }
  }

  Future<({String address, bool hasNamed})?> _googleStructuredAddress(
    double lat,
    double lng,
    String language,
    dynamic logger,
  ) async {
    try {
      const apiKey = AppConfig.mapsApiKey;
      if (apiKey.isEmpty) return null;

      final uri = Uri.parse(
        'https://maps.googleapis.com/maps/api/geocode/json'
        '?latlng=$lat,$lng&key=$apiKey&language=$language',
      );
      final headers = await androidMapsCertHeaders();
      final response = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 8));

      // A non-OK answer used to be discarded silently: no log, no error, just a
      // null that the caller reads as "no address". That is why a day of
      // REQUEST_DENIED / ZERO_RESULTS left no trace anywhere except a counter in
      // the Google console, and why the failure had to be reconstructed from a
      // chart instead of read from a log. Accept only OK, and say what came back
      // otherwise. Behaviour is unchanged: null either way.
      final data = acceptGoogleGeocodeBody(
        response.statusCode,
        response.body,
        logger,
      );
      if (data == null) return null;

      final results = data['results'] as List<dynamic>?;
      if (results == null || results.isEmpty) return null;

      final first = results.first as Map<String, dynamic>;
      final components = first['address_components'] as List<dynamic>?;
      if (components == null || components.isEmpty) return null;

      return composeGoogleAddress(components, language);
    } catch (e) {
      logger.d('Google structured geocoding error: $e');
      return null;
    }
  }

  /// Interprets a Google Geocoding response body.
  ///
  /// Returns the decoded body only when Google said `OK`. Every other outcome -
  /// a transport status that is not 200, or a body whose `status` is anything
  /// else - is logged with the status and, when Google sent one, its
  /// `error_message`, and then returns null. `ZERO_RESULTS` is logged and
  /// treated as a failure here on purpose: this call exists to produce address
  /// components, and an empty result cannot supply them. The caller's fallback
  /// chain decides what to do next.
  @visibleForTesting
  static Map<String, dynamic>? acceptGoogleGeocodeBody(
    int statusCode,
    String body,
    dynamic logger,
  ) {
    if (statusCode != 200) {
      logger.w('Google geocoding HTTP $statusCode');
      return null;
    }
    final data = json.decode(body) as Map<String, dynamic>;
    final status = data['status'] as String?;
    if (status != 'OK') {
      final message = data['error_message'] as String?;
      final hasMessage = message != null && message.isNotEmpty;
      logger.w(
        'Google geocoding status=${status ?? 'missing'}'
        '${hasMessage ? ' error_message=$message' : ''}',
      );
      return null;
    }
    return data;
  }

  @visibleForTesting
  static ({String address, bool hasNamed})? composeGoogleAddress(
    List<dynamic> rawComponents,
    String language,
  ) {
    if (rawComponents.isEmpty) return null;

    const hierarchyRank = <String, int>{
      'administrative_area_level_2': 0,
      'administrative_area_level_3': 1,
      'sublocality_level_3': 2,
      'sublocality_level_2': 3,
      'sublocality_level_1': 4,
      'neighborhood': 5,
    };

    String? named;
    String? streetNumber;
    String? street;
    final hierarchy = <MapEntry<int, String>>[];
    String? city;
    String? region;
    String? country;

    for (final raw in rawComponents) {
      final component = raw as Map<String, dynamic>;
      final name = component['long_name'] as String?;
      final types =
          (component['types'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          <String>[];
      if (name == null || name.trim().isEmpty) continue;

      if (_typesContain(types, const [
        'establishment',
        'point_of_interest',
        'premise',
      ])) {
        named ??= name;
      } else if (types.contains('street_number')) {
        streetNumber ??= name;
      } else if (types.contains('route')) {
        street ??= name;
      } else if (_typesContain(types, const ['locality', 'postal_town'])) {
        city ??= name;
      } else if (_typesContain(types, const ['administrative_area_level_1'])) {
        region ??= name;
      } else if (types.contains('country')) {
        country ??= name;
      } else {
        for (final entry in hierarchyRank.entries) {
          if (types.contains(entry.key)) {
            hierarchy.add(MapEntry(entry.value, name));
            break;
          }
        }
      }
    }

    hierarchy.sort((a, b) => a.key.compareTo(b.key));
    final hierarchyNames = <String>[];
    for (final entry in hierarchy) {
      if (!hierarchyNames.contains(entry.value)) {
        hierarchyNames.add(entry.value);
      }
    }
    final hierarchyPart = hierarchyNames.isEmpty
        ? null
        : hierarchyNames.join(' - ');

    final streetPart = <String>[
      if (streetNumber != null && streetNumber.trim().isNotEmpty) streetNumber,
      if (street != null && street.trim().isNotEmpty) street,
    ].join(' ');

    final parts = <String>[
      if (named != null && named.trim().isNotEmpty) named,
      if (streetPart.isNotEmpty) streetPart,
      if (hierarchyPart != null && hierarchyPart.isNotEmpty) hierarchyPart,
      if (city != null && city.trim().isNotEmpty) city,
      if (region != null && region.trim().isNotEmpty) region,
      if (country != null && country.trim().isNotEmpty) country,
    ];
    final unique = <String>[];
    for (final part in parts) {
      if (!unique.contains(part)) unique.add(part);
    }
    if (unique.isEmpty) return null;

    final separator = language == 'ar' ? '،' : ',';
    return (address: unique.join('$separator '), hasNamed: named != null);
  }

  Future<({String address, bool hasNamed})?> _nominatimStructuredAddress(
    double lat,
    double lng,
    String language,
    dynamic logger,
  ) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?format=json&lat=$lat&lon=$lng&zoom=18&addressdetails=1'
        '&accept-language=$language',
      );
      final response = await http
          .get(uri, headers: {'User-Agent': 'Delwaqty/1.0'})
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;

      final data = json.decode(response.body) as Map<String, dynamic>;
      final address = data['address'] as Map<String, dynamic>?;
      if (address == null) return null;

      return composeNominatimAddress(address, language);
    } catch (e) {
      logger.d('Nominatim structured geocoding error: $e');
      return null;
    }
  }

  @visibleForTesting
  static ({String address, bool hasNamed})? composeNominatimAddress(
    Map<String, dynamic> address,
    String language,
  ) {
    if (address.isEmpty) return null;

    const namedKeys = [
      'amenity',
      'shop',
      'tourism',
      'leisure',
      'office',
      'craft',
      'building',
      'man_made',
      'house_name',
    ];
    String? named;
    for (final key in namedKeys) {
      final value = address[key] as String?;
      if (value != null &&
          value.trim().isNotEmpty &&
          !RegExp(r'\d').hasMatch(value)) {
        named = value;
        break;
      }
    }

    final road = address['road'] as String?;

    final hierarchy = <String>[];
    void add(String? value) {
      if (value == null || value.trim().isEmpty) return;
      if (!hierarchy.contains(value)) hierarchy.add(value);
    }

    add(address['county']);
    add(address['municipality']);
    add(address['city']);
    add(address['town']);
    add(address['village']);
    add(address['hamlet']);
    add(address['city_district']);
    add(address['suburb']);
    add(address['quarter']);
    add(address['neighbourhood']);
    add(address['residential']);
    final hierarchyPart = hierarchy.isEmpty ? null : hierarchy.join(' - ');

    final region = address['state'] as String? ?? address['region'] as String?;
    final country = address['country'] as String?;

    final parts = <String>[?named, ?road, ?hierarchyPart, ?region, ?country];
    if (parts.isEmpty) return null;

    return (
      address: parts.join(language == 'ar' ? '، ' : ', '),
      hasNamed: named != null,
    );
  }

  Future<({String address, bool hasNamed})?> _photonStructuredAddress(
    double lat,
    double lng,
    String language,
    dynamic logger,
  ) async {
    try {
      final uri = Uri.parse(
        'https://photon.komoot.io/reverse?lon=$lng&lat=$lat&lang=$language',
      );
      final response = await http
          .get(uri, headers: {'User-Agent': 'Delwaqty/1.0'})
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;

      final data =
          json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final features = data['features'] as List<dynamic>?;
      if (features == null || features.isEmpty) return null;

      final props =
          (features.first as Map<String, dynamic>)['properties']
              as Map<String, dynamic>?;
      if (props == null) return null;

      String part(String key) => (props[key]?.toString() ?? '').trim();

      final name = part('name');
      final street = part('street');
      final locality = part('locality');
      final district = part('district');
      final city = part('city');
      final state = part('state');
      final country = part('country');

      final hasNamed =
          name.isNotEmpty || locality.isNotEmpty || district.isNotEmpty;
      final parts = <String>[];
      final placePart = name.isNotEmpty
          ? name
          : (locality.isNotEmpty ? locality : district);
      if (placePart.isNotEmpty) parts.add(placePart);
      if (street.isNotEmpty && street != placePart) parts.add(street);
      if (city.isNotEmpty && city != placePart && city != street) {
        parts.add(city);
      }
      if (state.isNotEmpty && state != parts.lastOrNull) parts.add(state);
      if (country.isNotEmpty && country != parts.lastOrNull) {
        parts.add(country);
      }
      if (parts.isEmpty) return null;

      return (
        address: parts.join(language == 'ar' ? '، ' : ', '),
        hasNamed: hasNamed,
      );
    } catch (e) {
      logger.d('Photon reverse geocoding error: $e');
      return null;
    }
  }

  Future<String?> _nearestNamedPlace(
    double lat,
    double lng,
    String language,
    dynamic logger,
  ) async {
    final query =
        '[out:json][timeout:15];'
        '(nwr["name"](around:4000,$lat,$lng););'
        'out tags center 80;';
    const mirrors = [
      'https://overpass-api.de/api/interpreter',
      'https://overpass.kumi.systems/api/interpreter',
      'https://overpass.private.coffee/api/interpreter',
    ];

    for (final mirror in mirrors) {
      try {
        final response = await http
            .post(
              Uri.parse(mirror),
              headers: {
                'Content-Type': 'application/x-www-form-urlencoded',
                'User-Agent': 'Delwaqty/1.0',
              },
              body: 'data=${Uri.encodeComponent(query)}',
            )
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) continue;

        final data = json.decode(response.body) as Map<String, dynamic>;
        final elements = data['elements'] as List<dynamic>?;
        if (elements == null || elements.isEmpty) continue;

        final candidates =
            <({double d2, String name, bool matchesLanguage, bool poi})>[];
        for (final element in elements) {
          final raw = element as Map<String, dynamic>;
          final tags = raw['tags'] as Map<String, dynamic>?;
          final preferredTag = language == 'ar'
              ? (tags?['name:ar'] as String?)
              : (tags?['name:en'] as String?);
          final fallbackTag = tags?['name'] as String?;
          final rawName =
              (preferredTag != null && preferredTag.trim().isNotEmpty)
              ? preferredTag
              : fallbackTag;
          if (rawName == null || rawName.trim().isEmpty) continue;
          final name = rawName.trim();
          if (RegExp(r'\d').hasMatch(name)) continue;
          final center = _elementCenter(raw);
          if (center == null) continue;
          final d2 =
              (center.$1 - lat) * (center.$1 - lat) +
              (center.$2 - lng) * (center.$2 - lng);
          final poi =
              tags?.keys.any(
                (k) =>
                    k == 'amenity' ||
                    k == 'shop' ||
                    k == 'leisure' ||
                    k == 'tourism' ||
                    k == 'building' ||
                    k == 'office' ||
                    k == 'craft' ||
                    k == 'place' ||
                    k == 'landuse' ||
                    k == 'resort' ||
                    k == 'camp_site',
              ) ??
              false;
          final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(name);
          final hasLatin = RegExp(r'[A-Za-z]').hasMatch(name);
          final matchesLanguage = language == 'ar'
              ? hasArabic
              : (hasLatin && !hasArabic);
          candidates.add((
            d2: d2,
            name: name,
            matchesLanguage: matchesLanguage,
            poi: poi,
          ));
        }

        if (candidates.isEmpty) continue;
        candidates.sort((a, b) {
          if (a.poi != b.poi) return a.poi ? -1 : 1;
          if (a.matchesLanguage != b.matchesLanguage) {
            return a.matchesLanguage ? -1 : 1;
          }
          return a.d2.compareTo(b.d2);
        });
        return candidates.first.name;
      } catch (e) {
        logger.d('Overpass ($mirror) nearest-name error: $e');
      }
    }
    return null;
  }

  (double, double)? _elementCenter(Map<String, dynamic> element) {
    final lat = element['lat'];
    final lon = element['lon'];
    if (lat is num && lon is num) return (lat.toDouble(), lon.toDouble());
    final center = element['center'];
    if (center is Map<String, dynamic>) {
      final clat = center['lat'];
      final clon = center['lon'];
      if (clat is num && clon is num) return (clat.toDouble(), clon.toDouble());
    }
    return null;
  }

  static bool _typesContain(List<String> types, List<String> wanted) =>
      types.any(wanted.contains);

  String _cleanAddress(String input, String language) {
    final separator = language == 'ar' ? '،' : ',';
    var cleaned = input.replaceAll(
      RegExp(
        r'\b[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{2,4}\b',
        caseSensitive: false,
      ),
      ' ',
    );
    cleaned = cleaned.replaceAll(RegExp(r'[()\[\]•·|+=~_*#@]'), ' ');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ');
    cleaned = cleaned.replaceAll(RegExp(r'[،,]'), separator);
    final parts = cleaned
        .split(separator)
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !RegExp(r'^[\d\s\-+/.,:;]+$').hasMatch(e))
        .toList();
    return parts.join('$separator ');
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_determinePosition);
  }
}
