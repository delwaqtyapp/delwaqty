import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/location/presentation/widgets/smart_map_picker_sheet.dart';
import 'package:delwaqty/features/customer/search/domain/entities/geo_point.dart';
import 'package:delwaqty/features/customer/search/domain/entities/place_details.dart';
import 'package:delwaqty/features/customer/search/domain/entities/place_suggestion.dart';
import 'package:delwaqty/features/customer/search/domain/entities/recent_search.dart';
import 'package:delwaqty/features/customer/search/domain/entities/saved_place.dart';
import 'package:delwaqty/features/customer/search/domain/entities/search_session.dart';
import 'package:delwaqty/features/customer/search/domain/repositories/places_repository.dart';
import 'package:delwaqty/features/customer/search/presentation/providers/search_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

// Walk defect D6 (2026-12-12, build 854120a8): overpass-api.de answered 502
// during address picking. The reverse-geocode path already survives that
// (three Overpass mirrors, then Google/Photon/Nominatim, then cache), but
// the map picker's search swallowed every failure: Places autocomplete
// throwing and Nominatim answering non-200 both fell into empty catch
// blocks and the customer saw nothing at all - indistinguishable from "no
// such place". These tests pin the visible outcome: a search whose sources
// all failed shows an error with a Retry action that searches again, and a
// search whose sources answered with zero hits says "No results found"
// instead of staying silent.

class _FailingPlaces implements PlacesRepository {
  var autocompleteCalls = 0;

  @override
  Future<List<PlaceSuggestion>> autocomplete({
    required String query,
    required String languageCode,
    GeoPoint? origin,
    required SearchSession session,
  }) async {
    autocompleteCalls++;
    throw Exception('places unavailable');
  }

  @override
  Future<PlaceDetails> details({
    required String placeId,
    required String languageCode,
    required SearchSession session,
  }) => throw UnimplementedError();

  @override
  Future<PlaceDetails?> reverseGeocode({
    required GeoPoint point,
    required String languageCode,
  }) async => null;

  @override
  Future<List<PlaceDetails>> nearbySearch({
    required GeoPoint point,
    required String languageCode,
    String? keyword,
  }) async => const [];

  @override
  Future<List<SavedPlace>> getSavedPlaces() async => const [];

  @override
  Future<SavedPlace> upsertSavedPlace(SavedPlace place) =>
      throw UnimplementedError();

  @override
  Future<void> deleteSavedPlace(String id) async {}

  @override
  Future<List<RecentSearch>> getRecentSearches() async => const [];

  @override
  Future<void> addRecentSearch(RecentSearch search) async {}

  @override
  Future<void> clearRecentSearches() async {}
  // Stale-completion guard (code HOLD on PR #1922): a search already in
  // flight when the customer clears/edits the query or picks a hit must not
  // resurrect the failure banner (with its dead Retry) or overwrite the
  // newer state when it finally completes.
  testWidgets('search failing after the query was cleared shows nothing', (
    tester,
  ) async {
    final places = _BlockingPlaces();
    await pumpPicker(tester, places);
    await tester.enterText(find.byType(TextField).first, 'Nahia');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(places.pending, hasLength(1), reason: 'search must be in flight');

    // Customer deletes the text while the search is still running.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();

    places.pending.single.completeError(Exception('places unavailable'));
    await tester.pumpAndSettle();

    expect(
      find.text('Something went wrong. Please try again.'),
      findsNothing,
      reason: 'a stale failure must not resurrect the banner',
    );
    expect(find.text('Retry'), findsNothing);
    expect(find.text('No results found'), findsNothing);
  });

}

class _EmptyPlaces extends _FailingPlaces {
  @override
  Future<List<PlaceSuggestion>> autocomplete({
    required String query,
    required String languageCode,
    GeoPoint? origin,
    required SearchSession session,
  }) async {
    autocompleteCalls++;
    return const [];
  }
  // Stale-completion guard (code HOLD on PR #1922): a search already in
  // flight when the customer clears/edits the query or picks a hit must not
  // resurrect the failure banner (with its dead Retry) or overwrite the
  // newer state when it finally completes.
  testWidgets('search failing after the query was cleared shows nothing', (
    tester,
  ) async {
    final places = _BlockingPlaces();
    await pumpPicker(tester, places);
    await tester.enterText(find.byType(TextField).first, 'Nahia');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(places.pending, hasLength(1), reason: 'search must be in flight');

    // Customer deletes the text while the search is still running.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();

    places.pending.single.completeError(Exception('places unavailable'));
    await tester.pumpAndSettle();

    expect(
      find.text('Something went wrong. Please try again.'),
      findsNothing,
      reason: 'a stale failure must not resurrect the banner',
    );
    expect(find.text('Retry'), findsNothing);
    expect(find.text('No results found'), findsNothing);
  });

}

/// Places whose autocomplete calls stay in flight until the test completes
/// them, so a search can be caught mid-flight while the customer clears or
/// edits the query (the stale-completion hole behind the D6 HOLD).
class _BlockingPlaces extends _FailingPlaces {
  final pending = <Completer<List<PlaceSuggestion>>>[];

  @override
  Future<List<PlaceSuggestion>> autocomplete({
    required String query,
    required String languageCode,
    GeoPoint? origin,
    required SearchSession session,
  }) {
    autocompleteCalls++;
    final completer = Completer<List<PlaceSuggestion>>();
    pending.add(completer);
    return completer.future;
  }

  @override
  Future<PlaceDetails> details({
    required String placeId,
    required String languageCode,
    required SearchSession session,
  }) async {
    return PlaceDetails(
      placeId: placeId,
      name: 'Nahia',
      formattedAddress: 'Nahia, Giza',
      location: const GeoPoint(30.0, 31.0),
    );
  }
  // Stale-completion guard (code HOLD on PR #1922): a search already in
  // flight when the customer clears/edits the query or picks a hit must not
  // resurrect the failure banner (with its dead Retry) or overwrite the
  // newer state when it finally completes.
  testWidgets('search failing after the query was cleared shows nothing', (
    tester,
  ) async {
    final places = _BlockingPlaces();
    await pumpPicker(tester, places);
    await tester.enterText(find.byType(TextField).first, 'Nahia');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(places.pending, hasLength(1), reason: 'search must be in flight');

    // Customer deletes the text while the search is still running.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();

    places.pending.single.completeError(Exception('places unavailable'));
    await tester.pumpAndSettle();

    expect(
      find.text('Something went wrong. Please try again.'),
      findsNothing,
      reason: 'a stale failure must not resurrect the banner',
    );
    expect(find.text('Retry'), findsNothing);
    expect(find.text('No results found'), findsNothing);
  });

}

class _FixedLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => const UserLocation(
    latitude: 30.0,
    longitude: 31.0,
    detailedAddress: '1 Test St',
  );

  // The real reverse geocode fans out to network backends whose deadline
  // timers outlive the test tree; the search behaviour under test does
  // not depend on it.
  @override
  Future<String> reverseGeocodePoint(double lat, double lng) async =>
      '1 Test St';
  // Stale-completion guard (code HOLD on PR #1922): a search already in
  // flight when the customer clears/edits the query or picks a hit must not
  // resurrect the failure banner (with its dead Retry) or overwrite the
  // newer state when it finally completes.
  testWidgets('search failing after the query was cleared shows nothing', (
    tester,
  ) async {
    final places = _BlockingPlaces();
    await pumpPicker(tester, places);
    await tester.enterText(find.byType(TextField).first, 'Nahia');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(places.pending, hasLength(1), reason: 'search must be in flight');

    // Customer deletes the text while the search is still running.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();

    places.pending.single.completeError(Exception('places unavailable'));
    await tester.pumpAndSettle();

    expect(
      find.text('Something went wrong. Please try again.'),
      findsNothing,
      reason: 'a stale failure must not resurrect the banner',
    );
    expect(find.text('Retry'), findsNothing);
    expect(find.text('No results found'), findsNothing);
  });

}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SmartMapPickerSheet.debugMapOverride = (context) => const SizedBox.expand();
    SmartMapPickerSheet.debugSearchHits = null;
  });

  tearDown(() {
    SmartMapPickerSheet.debugMapOverride = null;
    SmartMapPickerSheet.debugSearchHits = null;
  });

  Future<void> pumpPicker(WidgetTester tester, PlacesRepository places) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userLocationProvider.overrideWith(_FixedLocation.new),
          placesRepositoryProvider.overrideWithValue(places),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // An initial center keeps initState off the GPS-locking path
          // (its 20s deadline timer outlives the test tree otherwise).
          home: Scaffold(
            body: SmartMapPickerSheet(initialLat: 30.0, initialLng: 31.0),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField).first, query);
    // Debounce 350ms, then the search itself (test HttpClient answers 400
    // for Nominatim, which is the non-200 failure path).
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  testWidgets('all search sources failing shows an error with retry', (
    tester,
  ) async {
    final places = _FailingPlaces();
    await pumpPicker(tester, places);
    await search(tester, 'Nahia');

    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
      reason: 'a failed search must say so, never stay silent',
    );
    expect(find.text('Retry'), findsOneWidget);
    final callsBeforeRetry = places.autocompleteCalls;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      places.autocompleteCalls,
      greaterThan(callsBeforeRetry),
      reason: 'Retry must run the search again',
    );
  });

  testWidgets('sources answering with zero hits say no results', (
    tester,
  ) async {
    final places = _EmptyPlaces();
    await pumpPicker(tester, places);
    await search(tester, 'Nahia');

    expect(
      find.text('No results found'),
      findsOneWidget,
      reason: 'an answered-but-empty search must not look like a failure',
    );
    expect(find.text('Something went wrong. Please try again.'), findsNothing);
  });
  // Stale-completion guard (code HOLD on PR #1922): a search already in
  // flight when the customer clears/edits the query or picks a hit must not
  // resurrect the failure banner (with its dead Retry) or overwrite the
  // newer state when it finally completes.
  testWidgets('search failing after the query was cleared shows nothing', (
    tester,
  ) async {
    final places = _BlockingPlaces();
    await pumpPicker(tester, places);
    await tester.enterText(find.byType(TextField).first, 'Nahia');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(places.pending, hasLength(1), reason: 'search must be in flight');

    // Customer deletes the text while the search is still running.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();

    places.pending.single.completeError(Exception('places unavailable'));
    await tester.pumpAndSettle();

    expect(
      find.text('Something went wrong. Please try again.'),
      findsNothing,
      reason: 'a stale failure must not resurrect the banner',
    );
    expect(find.text('Retry'), findsNothing);
    expect(find.text('No results found'), findsNothing);
  });

}
