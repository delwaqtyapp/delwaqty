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
    expect(
      tester
          .widget<Scrollbar>(
            find.byKey(const Key('map-picker-search-scrollbar')),
          )
          .thumbVisibility,
      isFalse,
    );
    await search(tester, 'Nahia');

    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
      reason: 'a failed search must say so, never stay silent',
    );
    final retryLabel = find.text('Retry');
    expect(retryLabel, findsOneWidget);
    final retryButton = find.ancestor(
      of: retryLabel,
      matching: find.byType(TextButton),
    );
    final searchViewport = find
        .ancestor(of: retryLabel, matching: find.byType(SingleChildScrollView))
        .first;
    final searchScrollbar = tester.widget<Scrollbar>(
      find.byKey(const Key('map-picker-search-scrollbar')),
    );
    expect(searchScrollbar.thumbVisibility, isTrue);
    final hiddenRetryRect = tester.getRect(retryButton);
    final searchViewportRect = tester.getRect(searchViewport);
    expect(hiddenRetryRect.bottom, greaterThan(searchViewportRect.bottom));
    await tester.drag(searchViewport, const Offset(0, -80));
    await tester.pumpAndSettle();
    final visibleRetryRect = tester.getRect(retryButton);
    expect(
      visibleRetryRect.bottom,
      lessThanOrEqualTo(searchViewportRect.bottom),
    );
    final callsBeforeRetry = places.autocompleteCalls;
    await tester.tap(retryLabel);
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

  testWidgets('stale failure does not overwrite a newer settled search', (
    tester,
  ) async {
    final places = _BlockingPlaces();
    await pumpPicker(tester, places);
    await tester.enterText(find.byType(TextField).first, 'Nahia');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(places.pending, hasLength(1));

    // Customer edits the query; the newer search settles first.
    await tester.enterText(find.byType(TextField).first, 'Giza');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(places.pending, hasLength(2));
    places.pending[1].complete(const []);
    await tester.pumpAndSettle();
    expect(find.text('No results found'), findsOneWidget);

    // The older search now fails; its completion is stale.
    places.pending[0].completeError(Exception('places unavailable'));
    await tester.pumpAndSettle();

    expect(
      find.text('No results found'),
      findsOneWidget,
      reason: 'the newer settled result must survive the stale completion',
    );
    expect(find.text('Something went wrong. Please try again.'), findsNothing);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('stale failure after selecting a hit shows no banner', (
    tester,
  ) async {
    final places = _BlockingPlaces();
    await pumpPicker(tester, places);
    await tester.enterText(find.byType(TextField).first, 'Nahia');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    const hits = [
      PlaceSuggestion(
        placeId: 'p1',
        primaryText: 'Nahia',
        secondaryText: 'Giza',
      ),
    ];
    places.pending.single.complete(hits);
    await tester.pumpAndSettle();
    expect(find.text('Nahia'), findsWidgets);

    // A second search goes in flight, then the customer picks the hit.
    await tester.enterText(find.byType(TextField).first, 'Nahia Town');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(places.pending, hasLength(2));
    final selectedHit = find.text('Nahia').first;
    final selectedHitTile = find.ancestor(
      of: selectedHit,
      matching: find.byType(ListTile),
    );
    final resultsViewport = find
        .ancestor(of: selectedHit, matching: find.byType(SingleChildScrollView))
        .first;
    final resultsScrollbar = tester.widget<Scrollbar>(
      find.byKey(const Key('map-picker-search-scrollbar')),
    );
    expect(resultsScrollbar.thumbVisibility, isTrue);
    final hiddenHitRect = tester.getRect(selectedHitTile);
    final resultsViewportRect = tester.getRect(resultsViewport);
    expect(hiddenHitRect.bottom, greaterThan(resultsViewportRect.bottom));
    await tester.dragFrom(const Offset(400, 150), const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 100));
    final visibleHitRect = tester.getRect(selectedHitTile);
    expect(
      visibleHitRect.bottom,
      lessThanOrEqualTo(resultsViewportRect.bottom),
    );
    await tester.tap(selectedHit);
    await tester.pumpAndSettle();

    places.pending[1].completeError(Exception('places unavailable'));
    await tester.pumpAndSettle();

    expect(
      find.text('Something went wrong. Please try again.'),
      findsNothing,
      reason: 'selecting a hit invalidates the in-flight search',
    );
    expect(find.text('Retry'), findsNothing);
    expect(find.text('No results found'), findsNothing);
  });

  testWidgets('tight sheet outer scroll keeps retry reachable', (tester) async {
    tester.view.physicalSize = const Size(320, 180);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final places = _FailingPlaces();
    await pumpPicker(tester, places);
    await search(tester, 'Nahia');

    final retryLabel = find.text('Retry');
    expect(retryLabel, findsOneWidget);
    final retryButton = find.ancestor(
      of: retryLabel,
      matching: find.byType(TextButton),
    );
    final outerScroll = find
        .ancestor(of: retryLabel, matching: find.byType(SingleChildScrollView))
        .first;
    // The tight sheet draws a RawScrollbar, not a Scrollbar: the sheet needs the
    // raw one to keep the retry reachable while the outer scroll is pinned, and
    // a cast to the wrapper's type throws before any assertion runs. This file
    // was the second of the two that named the old type; the layout test next
    // to it was moved and this one was missed.
    final outerScrollbar = tester.widget<RawScrollbar>(
      find.byKey(const Key('map-picker-tight-scrollbar')),
    );
    expect(outerScrollbar.thumbVisibility, isTrue);
    final initialRetryRect = tester.getRect(retryButton);
    final outerViewport = tester.getRect(outerScroll);
    expect(initialRetryRect.bottom, greaterThan(outerViewport.bottom));

    final callsBeforeRetry = places.autocompleteCalls;
    await tester.ensureVisible(retryButton);
    await tester.pump();
    final visibleRetryRect = tester.getRect(retryButton);
    expect(visibleRetryRect.bottom, lessThanOrEqualTo(outerViewport.bottom));
    await tester.tap(retryLabel);
    await tester.pumpAndSettle();
    expect(places.autocompleteCalls, greaterThan(callsBeforeRetry));
    expect(tester.takeException(), isNull);
  });
}
