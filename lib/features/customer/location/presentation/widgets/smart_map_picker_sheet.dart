import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;

import 'dart:async';

import 'package:delwaqty/shared/widgets/genie_art.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/search/domain/entities/geo_point.dart';
import 'package:delwaqty/features/customer/search/domain/entities/search_session.dart';
import 'package:delwaqty/features/customer/search/presentation/providers/search_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _MapSearchHit {
  const _MapSearchHit({
    required this.title,
    this.subtitle = '',
    this.placeId,
    this.lat,
    this.lng,
  });

  final String title;
  final String subtitle;
  final String? placeId;
  final double? lat;
  final double? lng;
}

class SmartMapPickerSheet extends ConsumerStatefulWidget {
  /// Test seam: widget tests cannot host a GoogleMap platform view, so they
  /// inject a placeholder through here. Never set in production code.
  @visibleForTesting
  static WidgetBuilder? debugMapOverride;

  /// Test seam: canned search results for rendering the hits dropdown
  /// without network. Never set in production code.
  @visibleForTesting
  static List<({String title, String subtitle})>? debugSearchHits;

  /// Test seam: force the GPS-locking/resolved state for golden tests, where
  /// the real geolocator plugin is unavailable. Null falls back to live state.
  @visibleForTesting
  static bool? debugLockingGps;

  /// Test seam: force the resolved-address card text for golden tests.
  @visibleForTesting
  static String? debugResolvedAddress;

  /// Test seam: force the accuracy chip for golden tests.
  @visibleForTesting
  static double? debugAccuracyMeters;

  const SmartMapPickerSheet({this.initialLat, this.initialLng, super.key});

  final double? initialLat;
  final double? initialLng;

  static Future<UserLocation?> show(
    BuildContext context, {
    double? initialLat,
    double? initialLng,
  }) {
    return showModalBottomSheet<UserLocation>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          SmartMapPickerSheet(initialLat: initialLat, initialLng: initialLng),
    );
  }

  @override
  ConsumerState<SmartMapPickerSheet> createState() =>
      _SmartMapPickerSheetState();
}

class _SmartMapPickerSheetState extends ConsumerState<SmartMapPickerSheet> {
  static const LatLng _cairoFallback = LatLng(30.0444, 31.2357);

  final Completer<GoogleMapController> _mapController = Completer();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _searchPaneScrollController = ScrollController();
  final ScrollController _mapContentScrollController = ScrollController();
  final PageController _searchResultsPageController = PageController();
  bool _hasSearchPaneOverflow = false;
  bool _hasMapContentOverflow = false;
  final SearchSession _searchSession = SearchSession.generate();
  Timer? _searchDebounce;
  late LatLng _center;
  bool _isMoving = false;
  bool _isGeocoding = false;
  bool _isLockingGps = false;
  bool _isConfirming = false;
  bool _isSearching = false;
  List<_MapSearchHit> _searchHits = const [];

  /// Walk defect D6: a search whose sources all failed (Places threw and
  /// Nominatim answered non-200/threw, e.g. a 502) used to fall into
  /// empty catch blocks and show nothing - indistinguishable from "no
  /// such place". [_searchFailed] surfaces that as an error with retry;
  /// [_searchSettled] marks a completed search so an answered-but-empty
  /// result can say "no results" instead of staying silent.
  bool _searchFailed = false;
  bool _searchSettled = false;

  /// Staleness guard for in-flight searches: bumped whenever the query
  /// changes, is cleared, a hit is selected, or a new search starts, so a
  /// search that completes after any of those cannot resurrect the
  /// failure/no-results state or overwrite a newer search's hits.
  int _searchGeneration = 0;
  String _resolvedAddress = '';
  double? _accuracyMeters;
  int _geocodeToken = 0;

  @override
  void initState() {
    super.initState();
    final currentLoc = ref.read(userLocationProvider).value;
    if (widget.initialLat != null && widget.initialLng != null) {
      _center = LatLng(widget.initialLat!, widget.initialLng!);
    } else if (currentLoc != null) {
      _center = LatLng(currentLoc.latitude, currentLoc.longitude);
      _resolvedAddress = currentLoc.detailedAddress;
      _accuracyMeters = currentLoc.accuracyMeters;
    } else {
      _center = _cairoFallback;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.initialLat == null && currentLoc == null) {
        _detectPreciseGps();
      } else if (_resolvedAddress.isEmpty) {
        _reverseGeocodeCenter(_center);
      }
    });
  }

  bool _onSearchPaneScrollMetrics(ScrollMetricsNotification notification) {
    final hasOverflow = notification.metrics.maxScrollExtent > 0;
    if (_hasSearchPaneOverflow != hasOverflow) {
      setState(() => _hasSearchPaneOverflow = hasOverflow);
    }
    return false;
  }

  bool _onMapScrollMetrics(ScrollMetricsNotification notification) {
    final hasOverflow = notification.metrics.maxScrollExtent > 0;
    if (_hasMapContentOverflow != hasOverflow) {
      setState(() => _hasMapContentOverflow = hasOverflow);
    }
    return false;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchPaneScrollController.dispose();
    _mapContentScrollController.dispose();
    _searchResultsPageController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _searchGeneration++;
    _searchDebounce?.cancel();
    final q = query.trim();
    if (q.length < 2) {
      setState(() {
        _searchHits = const [];
        _isSearching = false;
        _searchFailed = false;
        _searchSettled = false;
      });
      return;
    }
    setState(() {
      _isSearching = true;
      _searchFailed = false;
      _searchSettled = false;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _performSearch(q);
    });
  }

  Future<void> _performSearch(String query) async {
    final generation = ++_searchGeneration;
    final lang = Localizations.localeOf(context).languageCode;
    final hits = <_MapSearchHit>[];
    var placesFailed = false;
    var nominatimFailed = false;
    try {
      final places = ref.read(placesRepositoryProvider);
      final suggestions = await places.autocomplete(
        query: query,
        languageCode: lang,
        origin: GeoPoint(_center.latitude, _center.longitude),
        session: _searchSession,
      );
      for (final s in suggestions.take(5)) {
        hits.add(
          _MapSearchHit(
            title: s.primaryText,
            subtitle: s.secondaryText,
            placeId: s.placeId,
          ),
        );
      }
    } catch (_) {
      placesFailed = true;
    }

    if (hits.isEmpty) {
      try {
        final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
          'q': query,
          'format': 'json',
          'addressdetails': '1',
          'limit': '6',
          'countrycodes': 'eg',
          'accept-language': lang,
        });
        final resp = await http
            .get(uri, headers: {'User-Agent': 'DelwaqtyApp/1.0'})
            .timeout(const Duration(seconds: 6));
        if (resp.statusCode == 200) {
          final decoded = jsonDecode(resp.body);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map) {
                final lat = double.tryParse('${item['lat']}');
                final lng = double.tryParse('${item['lon']}');
                final display = (item['display_name'] ?? '').toString();
                if (lat != null && lng != null && display.isNotEmpty) {
                  final parts = display.split(',');
                  hits.add(
                    _MapSearchHit(
                      title: parts.first.trim(),
                      subtitle: parts.skip(1).take(2).join(', ').trim(),
                      lat: lat,
                      lng: lng,
                    ),
                  );
                }
              }
            }
          }
        } else {
          nominatimFailed = true;
        }
      } catch (_) {
        nominatimFailed = true;
      }
    }

    if (!mounted || generation != _searchGeneration) return;
    setState(() {
      _searchHits = hits;
      _isSearching = false;
      _searchSettled = true;
      // Failed only when every source failed: one answered source with
      // zero hits is "no results", not an outage.
      _searchFailed = hits.isEmpty && placesFailed && nominatimFailed;
    });
  }

  Future<void> _selectSearchHit(_MapSearchHit hit) async {
    final lang = Localizations.localeOf(context).languageCode;
    _searchGeneration++;
    FocusScope.of(context).unfocus();
    setState(() {
      _searchHits = const [];
      _isSearching = false;
      _searchFailed = false;
      _searchSettled = false;
    });
    double? lat = hit.lat;
    double? lng = hit.lng;
    String? address = hit.subtitle.isNotEmpty
        ? '${hit.title}, ${hit.subtitle}'
        : hit.title;

    if ((lat == null || lng == null) && hit.placeId != null) {
      try {
        final details = await ref
            .read(placesRepositoryProvider)
            .details(
              placeId: hit.placeId!,
              languageCode: lang,
              session: _searchSession,
            )
            .timeout(const Duration(seconds: 6));
        lat = details.location.latitude;
        lng = details.location.longitude;
        if (details.formattedAddress.isNotEmpty) {
          address = details.formattedAddress;
        }
      } catch (_) {}
    }

    if (lat == null || lng == null || !mounted) return;
    final target = LatLng(lat, lng);
    setState(() {
      _center = target;
      _resolvedAddress = address ?? '';
      _searchController.text = hit.title;
    });
    if (_mapController.isCompleted) {
      final ctrl = await _mapController.future;
      await ctrl.animateCamera(CameraUpdate.newLatLngZoom(target, 17));
    }
    unawaited(_reverseGeocodeCenter(target));
  }

  Future<void> _reverseGeocodeCenter(LatLng target) async {
    final token = ++_geocodeToken;
    if (mounted) {
      setState(() => _isGeocoding = true);
    }
    // Batch 20: the provider fans out to several geocode backends with no
    // deadline; on web one hung request stalled the sheet forever. Bound it.
    String address;
    try {
      address = await ref
          .read(userLocationProvider.notifier)
          .reverseGeocodePoint(target.latitude, target.longitude)
          .timeout(Duration(seconds: kIsWeb ? 8 : 12), onTimeout: () => '');
    } catch (_) {
      address = '';
    }
    if (!mounted || token != _geocodeToken) return;
    setState(() {
      _resolvedAddress = _fallbackAddress(address, target);
      _isGeocoding = false;
    });
  }

  /// What to show when the geocoder fails or times out: the address the user
  /// typed (search box) beats raw coordinates.
  String _fallbackAddress(String address, LatLng target) {
    if (address.isNotEmpty) return address;
    final typed = _searchController.text.trim();
    if (typed.isNotEmpty) return typed;
    return '${target.latitude.toStringAsFixed(5)}, ${target.longitude.toStringAsFixed(5)}';
  }

  Future<void> _detectPreciseGps() async {
    if (_isLockingGps) return;
    setState(() => _isLockingGps = true);
    try {
      final loc = await ref
          .read(userLocationProvider.notifier)
          .refreshDeepLocked()
          // Web browsers can hold the permission prompt open indefinitely;
          // give up sooner there so the spinner always resolves.
          .timeout(Duration(seconds: kIsWeb ? 8 : 12), onTimeout: () => null);
      if (!mounted) return;
      if (loc != null) {
        final target = LatLng(loc.latitude, loc.longitude);
        setState(() {
          _center = target;
          _resolvedAddress = loc.detailedAddress;
          _accuracyMeters = loc.accuracyMeters;
        });
        if (_mapController.isCompleted) {
          final ctrl = await _mapController.future;
          await ctrl.animateCamera(CameraUpdate.newLatLngZoom(target, 18));
        }
      } else {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.locationUnavailable)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLockingGps = false);
      }
    }
  }

  Future<void> _confirmSelection() async {
    if (_isConfirming) return;
    setState(() => _isConfirming = true);
    try {
      final saved = await ref
          .read(userLocationProvider.notifier)
          .setCustomCoordinates(
            latitude: _center.latitude,
            longitude: _center.longitude,
            addressOverride: _resolvedAddress.isNotEmpty
                ? _resolvedAddress
                : _searchController.text.trim(),
          )
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (_) {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.locationConfirmFailed)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isConfirming = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // Subtract the keyboard inset: with the keyboard open the sheet must
    // shrink into the space above it instead of running off the top of the
    // screen (#149 keyboard-open coverage).
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    // At large text scales the overlays (status banner, GPS action) must not
    // eat the map: the banner moves out of the map into a slim strip and the
    // GPS action compacts to a small circular button (#149).
    final compactOverlays = textScale > 1.3;
    final compactNarrowSheet =
        compactOverlays && MediaQuery.sizeOf(context).width < 360;
    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final height = compactNarrowSheet
        ? availableHeight
        : availableHeight * 0.90;
    final isLockingGps = SmartMapPickerSheet.debugLockingGps ?? _isLockingGps;
    final resolvedAddress =
        SmartMapPickerSheet.debugResolvedAddress ?? _resolvedAddress;
    final accuracyMeters =
        SmartMapPickerSheet.debugAccuracyMeters ?? _accuracyMeters;

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compactNarrowLayout =
              compactOverlays && constraints.maxWidth < 360;
          final hasSearchResults =
              _searchHits.isNotEmpty ||
              SmartMapPickerSheet.debugSearchHits?.isNotEmpty == true;
          final searchResultCount =
              SmartMapPickerSheet.debugSearchHits?.length ?? _searchHits.length;
          Widget searchResultTile(int index) {
            final debugHit = SmartMapPickerSheet.debugSearchHits != null
                ? SmartMapPickerSheet.debugSearchHits![index]
                : null;
            final hit = debugHit == null ? _searchHits[index] : null;
            final title = debugHit?.title ?? hit!.title;
            final subtitle = debugHit?.subtitle ?? hit!.subtitle;
            return ListTile(
              dense: true,
              leading: const Icon(
                Icons.place_rounded,
                color: AppColors.brandPurple,
                size: 20,
              ),
              title: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: subtitle.isNotEmpty ? Text(subtitle) : null,
              onTap: hit == null ? null : () => _selectSearchHit(hit),
            );
          }

          final mapViewportHeight = compactNarrowLayout
              ? MediaQuery.sizeOf(context).height * 0.47
              : 160.0;
          // With the keyboard open on a small phone the sheet is very
          // short: fixed sections can no longer share the space, so
          // everything scrolls and the map keeps a usable fixed height.
          final tight =
              constraints.maxHeight < 380 ||
              (compactOverlays && constraints.maxWidth < 360);
          final topColumn = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top bar
              if (!compactNarrowLayout || !hasSearchResults)
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    compactNarrowLayout ? 12 : 20,
                    compactNarrowLayout ? 0 : 12,
                    compactNarrowLayout ? 8 : 12,
                    0,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.satellite_alt_rounded,
                        color: AppColors.brandPurple,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          compactNarrowLayout
                              ? l10n.pickLocationOnMapCompact
                              : l10n.pickLocationOnMap,
                          style:
                              (compactOverlays
                                      ? AppTextStyles.titleSmall
                                      : AppTextStyles.titleMedium)
                                  .copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      SizedBox(
                        height: compactNarrowLayout ? 40 : kToolbarHeight,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: BoxConstraints.tightFor(
                            width: compactNarrowLayout ? 40 : kToolbarHeight,
                            height: compactNarrowLayout ? 40 : kToolbarHeight,
                          ),
                          tooltip: l10n.close,
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ),
                    ],
                  ),
                ),
              if (!compactNarrowLayout || !hasSearchResults)
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    16,
                    0,
                    16,
                    compactNarrowLayout ? 4 : 8,
                  ),
                  child: Text(
                    kIsWeb
                        ? l10n.webMapSearchHint
                        : compactNarrowLayout
                        ? l10n.dragMapToRefineLocationCompact
                        : l10n.dragMapToRefineLocation,
                    style:
                        (compactNarrowLayout
                                ? AppTextStyles.labelSmall
                                : AppTextStyles.bodySmall)
                            .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              // Live Search Bar
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  0,
                  16,
                  compactNarrowLayout ? (hasSearchResults ? 0 : 4) : 8,
                ),
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _performSearch,
                  decoration: InputDecoration(
                    hintText: '${l10n.search}…',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: compactNarrowLayout && hasSearchResults
                        ? IconButton(
                            tooltip: l10n.close,
                            icon: const Icon(Icons.close_rounded, size: 20),
                            onPressed: () => Navigator.of(context).pop(),
                          )
                        : _isSearching
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : _searchController.text.isNotEmpty
                        ? IconButton(
                            tooltip: l10n.clear,
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchGeneration++;
                              _searchController.clear();
                              setState(() {
                                _searchHits = const [];
                                _searchFailed = false;
                                _searchSettled = false;
                              });
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: compactNarrowLayout
                        ? const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          )
                        : null,
                    prefixIconConstraints: compactNarrowLayout
                        ? const BoxConstraints(minWidth: 44, minHeight: 44)
                        : null,
                    suffixIconConstraints: compactNarrowLayout
                        ? const BoxConstraints(minWidth: 44, minHeight: 44)
                        : null,
                    filled: true,
                    fillColor: cs.surfaceContainerHighest.withValues(
                      alpha: 0.45,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              if (hasSearchResults)
                Container(
                  margin: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    compactNarrowLayout ? 0 : 8,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: compactNarrowLayout
                        ? SizedBox(
                            height: 97,
                            child: Scrollbar(
                              controller: _searchResultsPageController,
                              thumbVisibility: searchResultCount > 1,
                              trackVisibility: searchResultCount > 1,
                              thickness: 4,
                              radius: const Radius.circular(4),
                              child: PageView.builder(
                                controller: _searchResultsPageController,
                                scrollDirection: Axis.vertical,
                                physics: const PageScrollPhysics(),
                                itemCount: searchResultCount,
                                itemBuilder: (_, index) =>
                                    Center(child: searchResultTile(index)),
                              ),
                            ),
                          )
                        : ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 190),
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: searchResultCount,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, index) =>
                                  searchResultTile(index),
                            ),
                          ),
                  ),
                ),
              if (_searchFailed)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.cloud_off_rounded, color: cs.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          AppLocalizations.of(context).somethingWentWrong,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          final q = _searchController.text.trim();
                          if (q.length < 2) return;
                          setState(() {
                            _isSearching = true;
                            _searchFailed = false;
                            _searchSettled = false;
                          });
                          _performSearch(q);
                        },
                        child: Text(AppLocalizations.of(context).retry),
                      ),
                    ],
                  ),
                )
              else if (_searchSettled &&
                  _searchHits.isEmpty &&
                  SmartMapPickerSheet.debugSearchHits == null)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.search_off_rounded,
                        color: AppColors.brandPurple,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(AppLocalizations.of(context).noResults),
                      ),
                    ],
                  ),
                ),
            ],
          );
          // The search pane owns its scrolling. Show a scrollbar only when
          // its allocated viewport cannot contain the current copy/results,
          // so retry and result actions remain reachable without stealing
          // height from the map.
          final topSection = tight
              ? topColumn
              : ScrollbarTheme(
                  data: ScrollbarThemeData(
                    thumbVisibility: WidgetStatePropertyAll(
                      _hasSearchPaneOverflow,
                    ),
                    trackVisibility: WidgetStatePropertyAll(
                      _hasSearchPaneOverflow,
                    ),
                    thickness: const WidgetStatePropertyAll(6),
                    radius: const Radius.circular(6),
                    thumbColor: WidgetStatePropertyAll(cs.primary),
                    trackColor: WidgetStatePropertyAll(
                      cs.surfaceContainerHighest,
                    ),
                  ),
                  child: Scrollbar(
                    key: const Key('map-picker-search-scrollbar'),
                    controller: _searchPaneScrollController,
                    thumbVisibility: _hasSearchPaneOverflow,
                    trackVisibility: _hasSearchPaneOverflow,
                    thickness: 6,
                    radius: const Radius.circular(6),
                    child: NotificationListener<ScrollMetricsNotification>(
                      onNotification: _onSearchPaneScrollMetrics,
                      child: SingleChildScrollView(
                        key: const Key('map-picker-search-scroll'),
                        controller: _searchPaneScrollController,
                        child: topColumn,
                      ),
                    ),
                  ),
                );
          final mapSection = Stack(
            alignment: Alignment.center,
            children: [
              if (SmartMapPickerSheet.debugMapOverride != null)
                SmartMapPickerSheet.debugMapOverride!(context)
              else if (kIsWeb)
                const _WebMapFallback()
              else
                GoogleMap(
                  initialCameraPosition: CameraPosition(
                    target: _center,
                    zoom: 17,
                  ),
                  myLocationEnabled: true,
                  myLocationButtonEnabled: false,
                  zoomControlsEnabled: false,
                  mapToolbarEnabled: false,
                  gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                    const Factory<OneSequenceGestureRecognizer>(
                      EagerGestureRecognizer.new,
                    ),
                  },
                  onMapCreated: (ctrl) {
                    if (!_mapController.isCompleted) {
                      _mapController.complete(ctrl);
                    }
                  },
                  onCameraMoveStarted: () {
                    if (!_isMoving || _accuracyMeters != null) {
                      setState(() {
                        _isMoving = true;
                        _accuracyMeters = null;
                      });
                    }
                  },
                  onCameraMove: (pos) {
                    _center = pos.target;
                  },
                  onCameraIdle: () {
                    if (_isMoving) {
                      setState(() => _isMoving = false);
                    }
                    _reverseGeocodeCenter(_center);
                  },
                ),
              // Animated floating center pin
              IgnorePointer(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutBack,
                      transform: Matrix4.translationValues(
                        0,
                        _isMoving ? -10 : 0,
                        0,
                      ),
                      child: const Icon(
                        Icons.location_on_rounded,
                        size: 46,
                        color: AppColors.brandPurple,
                      ),
                    ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: _isMoving ? 14 : 8,
                      height: _isMoving ? 6 : 4,
                      decoration: BoxDecoration(
                        color: cs.shadow.withValues(
                          alpha: _isMoving ? 0.25 : 0.45,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    const SizedBox(height: 36),
                  ],
                ),
              ),
              if (compactNarrowLayout &&
                  (isLockingGps || accuracyMeters != null))
                Positioned(
                  top: 4,
                  left: 8,
                  right: 8,
                  child: Center(
                    child: Container(
                      key: const Key('map-picker-compact-status'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surface.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusButton,
                        ),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Text(
                        isLockingGps
                            ? l10n.acquiringLocationCompact
                            : l10n.gpsAccuracyCompact(
                                accuracyMeters!.toStringAsFixed(1),
                              ),
                        style: AppTextStyles.labelSmall.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              // Accuracy or locking status chip at top of map. At large
              // text scales it moves out of the map (see the slim strip
              // below the map) so it cannot blanket the pin area.
              if (!compactOverlays)
                Positioned(
                  top: 12,
                  left: 16,
                  right: 16,
                  child: Center(
                    child: isLockingGps
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surface.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: cs.outlineVariant.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    l10n.acquiringHighAccuracyGps,
                                    style: AppTextStyles.labelSmall.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : accuracyMeters != null
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.successLight.withValues(
                                alpha: 0.92,
                              ),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.gps_fixed_rounded,
                                  size: 14,
                                  color: cs.onPrimary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  l10n.gpsLockedWithinMeters(
                                    accuracyMeters!.toStringAsFixed(1),
                                  ),
                                  style: AppTextStyles.labelSmall.copyWith(
                                    color: cs.onPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              // Floating Smart GPS button: a compact circular button at
              // large text scales so the label never clips and the pin
              // area stays clear; the full label lives in the tooltip.
              Positioned(
                bottom: 16,
                right: 16,
                child: compactOverlays
                    ? FloatingActionButton.small(
                        heroTag: 'smart_gps_btn',
                        tooltip: l10n.useSmartGpsLocation,
                        onPressed: isLockingGps ? null : _detectPreciseGps,
                        backgroundColor: cs.surface,
                        foregroundColor: AppColors.brandPurple,
                        child: const Icon(Icons.my_location_rounded),
                      )
                    : FloatingActionButton.extended(
                        heroTag: 'smart_gps_btn',
                        onPressed: isLockingGps ? null : _detectPreciseGps,
                        backgroundColor: cs.surface,
                        foregroundColor: AppColors.brandPurple,
                        icon: const Icon(Icons.my_location_rounded),
                        label: Text(
                          l10n.useSmartGpsLocation,
                          style: AppTextStyles.labelMedium.copyWith(
                            color: AppColors.brandPurple,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
              ),
            ],
          );
          final stripSection = compactNarrowLayout
              ? const SizedBox.shrink()
              : compactOverlays
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Center(
                    child: isLockingGps
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  l10n.acquiringHighAccuracyGps,
                                  style: AppTextStyles.labelSmall.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : accuracyMeters != null
                        ? Text(
                            l10n.gpsLockedWithinMeters(
                              accuracyMeters!.toStringAsFixed(1),
                            ),
                            style: AppTextStyles.labelSmall.copyWith(
                              color: AppColors.successLight,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                )
              : const SizedBox.shrink();
          final bottomCard = SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                compactNarrowLayout ? 12 : 20,
                compactNarrowLayout ? 0 : 14,
                compactNarrowLayout ? 12 : 20,
                compactNarrowLayout ? 4 : 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: compactNarrowLayout ? 8 : 14,
                      vertical: compactNarrowLayout ? 5 : 14,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: compactNarrowLayout ? 32 : 40,
                          height: compactNarrowLayout ? 32 : 40,
                          decoration: BoxDecoration(
                            color: AppColors.brandPurple.withValues(
                              alpha: 0.12,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.place_rounded,
                            color: AppColors.brandPurple,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.selectedAddressLabel,
                                style: AppTextStyles.labelSmall.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _isGeocoding
                                    ? l10n.searchingForLocation
                                    : (resolvedAddress.isNotEmpty
                                          ? resolvedAddress
                                          : l10n.locationUnavailable),
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: compactNarrowLayout ? 0 : 12),
                  SizedBox(
                    height: compactNarrowLayout ? 56 : 52,
                    child: FilledButton.icon(
                      onPressed:
                          _isConfirming ||
                              _isGeocoding ||
                              isLockingGps ||
                              resolvedAddress.isEmpty
                          ? null
                          : _confirmSelection,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.brandPurple,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      icon: _isConfirming
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: cs.onPrimary,
                              ),
                            )
                          : const Icon(Icons.check_circle_rounded),
                      label: Text(
                        l10n.confirmSelectedLocation,
                        style: AppTextStyles.titleSmall.copyWith(
                          color: cs.onPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
          final mapContentScrollbarTheme = ScrollbarThemeData(
            thumbVisibility: WidgetStatePropertyAll(_hasMapContentOverflow),
            trackVisibility: WidgetStatePropertyAll(_hasMapContentOverflow),
            thickness: const WidgetStatePropertyAll(8),
            radius: const Radius.circular(8),
            thumbColor: WidgetStatePropertyAll(cs.primary),
            trackColor: WidgetStatePropertyAll(cs.surfaceContainerHighest),
          );
          final pinAndSearchScroll = ScrollbarTheme(
            data: mapContentScrollbarTheme,
            child: Scrollbar(
              controller: _mapContentScrollController,
              thumbVisibility: _hasMapContentOverflow,
              trackVisibility: _hasMapContentOverflow,
              thickness: 8,
              radius: const Radius.circular(8),
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: _onMapScrollMetrics,
                child: SingleChildScrollView(
                  controller: _mapContentScrollController,
                  child: Column(
                    children: [
                      topSection,
                      SizedBox(height: mapViewportHeight, child: mapSection),
                      stripSection,
                    ],
                  ),
                ),
              ),
            ),
          );
          // Keyboard-constrained sheets scroll the full stack, including the
          // confirm card. Keep a visible cue while any of that content is off
          // screen so the bottom action is discoverable.
          final tightContentScroll = RawScrollbar(
            key: const Key('map-picker-tight-scrollbar'),
            controller: _mapContentScrollController,
            thumbVisibility: _hasMapContentOverflow,
            trackVisibility: _hasMapContentOverflow,
            thumbColor: cs.primary,
            trackColor: cs.surfaceContainerHighest,
            thickness: 8,
            radius: const Radius.circular(8),
            fadeDuration: Duration.zero,
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: _onMapScrollMetrics,
              child: SingleChildScrollView(
                key: const Key('map-picker-tight-scroll'),
                controller: _mapContentScrollController,
                child: Column(
                  children: [
                    topSection,
                    SizedBox(height: mapViewportHeight, child: mapSection),
                    stripSection,
                    bottomCard,
                  ],
                ),
              ),
            ),
          );
          final pinBottomAction =
              compactOverlays &&
              constraints.maxWidth < 360 &&
              MediaQuery.viewInsetsOf(context).bottom == 0;
          if (pinBottomAction) {
            return Column(
              children: [
                Expanded(child: pinAndSearchScroll),
                bottomCard,
              ],
            );
          }
          if (tight) {
            return tightContentScroll;
          }
          return Column(
            children: [
              Flexible(flex: 3, fit: FlexFit.loose, child: topSection),
              Expanded(flex: 4, child: mapSection),
              stripSection,
              bottomCard,
            ],
          );
        },
      ),
    );
  }
}

/// Web has no Google Maps JS key, so the native map plugin throws a raw
/// null-check error. Show a calm placeholder instead; Detect/Confirm still
/// work, so checkout is never blocked by the map.
class _WebMapFallback extends StatelessWidget {
  const _WebMapFallback();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const GenieArt(
                kind: GenieKind.trackSearching,
                size: 48,
                artSize: 67,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.mapUnavailableOnWeb,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
