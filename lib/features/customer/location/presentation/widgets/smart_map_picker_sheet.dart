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

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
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
    // Subtract the keyboard inset. Large text uses all remaining height and
    // scrolls the middle content between the pinned header and confirm action.
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    // At large text scales the overlays (status banner, GPS action) must not
    // eat the map: the banner moves out of the map into a slim strip and the
    // GPS action compacts to a small circular button (#149).
    final compactOverlays = textScale > 1.3;
    final height =
        (MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom) *
        (compactOverlays ? 1.0 : 0.90);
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
          // High text scale scrolls the sheet rather than clipping wrapped
          // copy. With a keyboard-sized viewport, pin the title and instruction
          // while the search and map content scroll below them.
          final keyboardTight = constraints.maxHeight < 380;
          final tight = keyboardTight || compactOverlays;
          final titleAndInstruction = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.pickLocationOnMap,
                style: AppTextStyles.titleMedium.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                kIsWeb ? l10n.webMapSearchHint : l10n.dragMapToRefineLocation,
                style: AppTextStyles.bodySmall.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          );
          final closeButton = IconButton(
            visualDensity: compactOverlays
                ? VisualDensity.compact
                : VisualDensity.standard,
            padding: compactOverlays ? EdgeInsets.zero : null,
            constraints: compactOverlays
                ? const BoxConstraints.tightFor(width: 36, height: 36)
                : null,
            tooltip: l10n.close,
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(),
          );
          final topBar = Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              compactOverlays ? 12 : 20,
              compactOverlays ? 8 : 12,
              compactOverlays ? 8 : 12,
              compactOverlays ? 4 : 6,
            ),
            child: compactOverlays
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Icon(
                            Icons.satellite_alt_rounded,
                            color: AppColors.brandPurple,
                            size: 18,
                          ),
                          closeButton,
                        ],
                      ),
                      titleAndInstruction,
                    ],
                  )
                : Row(
                    children: [
                      const Icon(
                        Icons.satellite_alt_rounded,
                        color: AppColors.brandPurple,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: titleAndInstruction),
                      closeButton,
                    ],
                  ),
          );
          final searchSection = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Live Search Bar
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _performSearch,
                  decoration: InputDecoration(
                    hintText: '${l10n.search}…',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _isSearching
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
              if (_searchHits.isNotEmpty ||
                  SmartMapPickerSheet.debugSearchHits?.isNotEmpty == true)
                Container(
                  constraints: const BoxConstraints(maxHeight: 190),
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount:
                          SmartMapPickerSheet.debugSearchHits?.length ??
                          _searchHits.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final debugHit =
                            SmartMapPickerSheet.debugSearchHits != null
                            ? SmartMapPickerSheet.debugSearchHits![idx]
                            : null;
                        final hit = debugHit == null ? _searchHits[idx] : null;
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: subtitle.isNotEmpty
                              ? Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                          onTap: hit == null
                              ? null
                              : () => _selectSearchHit(hit),
                        );
                      },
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
          final topColumn = Column(
            mainAxisSize: MainAxisSize.min,
            children: [topBar, searchSection],
          );
          final topSection = tight
              ? topColumn
              : SingleChildScrollView(child: topColumn);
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
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x22000000),
                                  blurRadius: 8,
                                ),
                              ],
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
                top: compactOverlays ? 0 : null,
                bottom: compactOverlays ? null : 16,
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
          final stripSection = compactOverlays
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: isLockingGps
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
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
                      ? Center(
                          child: Text(
                            l10n.gpsLockedWithinMeters(
                              accuracyMeters!.toStringAsFixed(1),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.labelSmall.copyWith(
                              color: AppColors.successLight,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                )
              : const SizedBox.shrink();
          final addressCard = Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.brandPurple.withValues(alpha: 0.12),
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
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
          final canConfirm =
              !_isConfirming &&
              !_isGeocoding &&
              !isLockingGps &&
              resolvedAddress.isNotEmpty;
          final confirmButton = SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: canConfirm ? _confirmSelection : null,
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
                  color: canConfirm ? cs.onPrimary : cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          );
          final bottomCard = SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  addressCard,
                  const SizedBox(height: 12),
                  confirmButton,
                ],
              ),
            ),
          );
          final pinnedConfirmAction = SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: confirmButton,
            ),
          );
          if (keyboardTight || compactOverlays || constraints.maxHeight < 520) {
            return Column(
              children: [
                topBar,
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        searchSection,
                        SizedBox(
                          height: compactOverlays ? 128 : 160,
                          child: mapSection,
                        ),
                        stripSection,
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                          child: addressCard,
                        ),
                      ],
                    ),
                  ),
                ),
                pinnedConfirmAction,
              ],
            );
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
