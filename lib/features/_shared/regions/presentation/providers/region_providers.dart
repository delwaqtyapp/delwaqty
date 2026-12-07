import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/geo_entity.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/spatial_resolution.dart';
import 'package:delwaqty/features/_shared/regions/domain/repositories/region_repository.dart';
import 'package:delwaqty/features/_shared/regions/domain/services/region_resolver.dart';
import 'package:delwaqty/features/_shared/regions/data/datasources/remote/supabase_region_data_source.dart';
import 'package:delwaqty/features/_shared/regions/data/repositories/region_repository_impl.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';

final supabaseRegionDataSourceProvider = Provider<RegionDataSource>((ref) {
  return SupabaseRegionDataSource(ref.watch(supabaseClientProvider));
});

final regionRepositoryProvider = Provider<RegionRepository>((ref) {
  return RegionRepositoryImpl(ref.watch(supabaseRegionDataSourceProvider));
});

final governoratesProvider = FutureProvider<List<Region>>((ref) {
  return ref.watch(regionRepositoryProvider).getGovernorates();
});

final regionChildrenProvider = FutureProvider.family<List<Region>, String>((
  ref,
  parentId,
) {
  return ref.watch(regionRepositoryProvider).getChildren(parentId);
});

/// Resolves a single region by id (any depth), swallowing missing-row errors so
/// stale admin assignments degrade to a placeholder instead of a red screen.
final regionByIdProvider = FutureProvider.family<Region?, String>((ref, id) {
  return ref
      .watch(regionRepositoryProvider)
      .getRegion(id)
      .then<Region?>((region) => region, onError: (Object _) => null);
});

final regionSearchProvider = FutureProvider.family<List<Region>, String>((
  ref,
  query,
) {
  final q = query.trim();
  if (q.isEmpty) return Future.value(<Region>[]);
  return ref.watch(regionRepositoryProvider).searchRegions(q);
});

/// Device key for the area a guest confirmed (no account to store it on).
const guestRegionPrefsKey = 'home_area_confirmed_region_v1';

/// The region the app uses for this person: the account preference when signed
/// in, or the area a guest confirmed on this device. Everything that watches
/// this provider follows the confirmed area.
final currentUserRegionProvider = FutureProvider<UserRegionPreference?>((
  ref,
) async {
  final authState = ref.watch(authStateProvider);
  final user = authState is AuthAuthenticated ? authState.user : null;
  if (user == null) {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(guestRegionPrefsKey);
    if (id == null || id.isEmpty) return null;
    // 971: an area confirmed on this device is the person's own answer, not an
    // admin verification. Labelling it 'verified' made the client's own model
    // claim a verification that never happened, before any server was involved.
    // It is 'manual' rather than 'detected' because the member asserted it: the
    // client's 'detected' means we inferred the area ourselves, and that is the
    // one source a later inference may overwrite and the one a stored area may
    // not be read back from.
    return UserRegionPreference(
      userId: 'guest',
      regionId: id,
      source: RegionPreferenceSource.manual,
      updatedAt: DateTime.now(),
    );
  }
  return ref.watch(regionRepositoryProvider).getUserRegion(user.id);
});

/// Persists an explicit user selection (manual / detected). No member path
/// writes 'verified': that is an admin assertion the server refuses with
/// SOURCE_NOT_ALLOWED, and only an admin path produces it.
final selectRegionProvider =
    Provider<
      Future<void> Function({
        required Region region,
        required RegionPreferenceSource source,
      })
    >((ref) {
      return ({
        required Region region,
        required RegionPreferenceSource source,
      }) async {
        final authState = ref.read(authStateProvider);
        final user = authState is AuthAuthenticated ? authState.user : null;
        if (user == null) {
          // A guest has no account: the choice stays on this device and no
          // server write happens.
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(guestRegionPrefsKey, region.id);
          ref.invalidate(currentUserRegionProvider);
          return;
        }
        await ref
            .read(regionRepositoryProvider)
            .setUserRegion(
              userId: user.id,
              regionId: region.id,
              source: source,
            );
        ref.invalidate(currentUserRegionProvider);
      };
    });

/// Resolves the current GPS location to a canonical governorate (read-only).
final detectedRegionProvider = FutureProvider<Region?>((ref) async {
  final location = await ref.watch(userLocationProvider.future);
  if (location == null) return null;
  final governorates = await ref.watch(governoratesProvider.future);
  final regionId = RegionResolver.resolveGovernorateId(
    governorates: governorates,
    candidateStrings: [location.detailedAddress],
  );
  if (regionId == null) return null;
  return governorates.firstWhere((g) => g.id == regionId);
});

/// Geo-places search (tourism / transport / landmarks), optional type filter.
final geoPlacesProvider = FutureProvider.family<List<GeoPlace>, String?>((
  ref,
  type,
) {
  return ref.watch(regionRepositoryProvider).getGeoPlaces(type: type);
});

final geoPlaceSearchProvider = FutureProvider.family<List<GeoPlace>, String>((
  ref,
  query,
) {
  final q = query.trim();
  if (q.isEmpty) return Future.value(<GeoPlace>[]);
  return ref.watch(regionRepositoryProvider).getGeoPlaces(query: q);
});

/// Server-side spatial resolution of a GPS fix via the
/// `geo_region_for_point` RPC (PostGIS point-in-polygon / snapping).
final spatialResolutionProvider =
    FutureProvider.family<SpatialResolution?, ({double lat, double lon})>((
      ref,
      coords,
    ) {
      return ref
          .watch(regionRepositoryProvider)
          .resolveRegionForPoint(
            lat: coords.lat,
            lon: coords.lon,
            // 3 = village/area polygons (server side, after migration 513).
            maxDepth: 3,
          );
    });

/// Applies GPS detection, honoring the state-preservation + confidence gates.
final applyDetectedRegionProvider = Provider<Future<Region?> Function()>((ref) {
  return () async {
    final authState = ref.read(authStateProvider);
    final user = authState is AuthAuthenticated ? authState.user : null;
    if (user == null) return null;

    final detected = await ref.read(detectedRegionProvider.future);
    if (detected == null) return null;

    final repository = ref.read(regionRepositoryProvider);
    final existing = await repository.getUserRegion(user.id);
    if (!RegionPreferencePolicy.shouldUpdate(
      existing: existing,
      incoming: RegionPreferenceSource.detected,
    )) {
      return null;
    }
    await repository.setUserRegion(
      userId: user.id,
      regionId: detected.id,
      source: RegionPreferenceSource.detected,
    );
    ref.invalidate(currentUserRegionProvider);
    return detected;
  };
});

/// Resolves the current GPS location via the server-side spatial RPC,
/// applying the ADR-057 confidence gates (never auto-persist LOW; MEDIUM only
/// when no preference exists; HIGH refines detected but never manual/verified).
/// Returns the resolution when it may be persisted as `detected`, else null.
final applySpatialDetectionProvider =
    Provider<Future<SpatialResolution?> Function()>((ref) {
      return () async {
        final authState = ref.read(authStateProvider);
        final user = authState is AuthAuthenticated ? authState.user : null;
        if (user == null) return null;

        final location = await ref.read(userLocationProvider.future);
        if (location == null) return null;
        final resolution = await ref.read(
          spatialResolutionProvider((
            lat: location.latitude,
            lon: location.longitude,
          )).future,
        );
        if (resolution == null ||
            resolution.confidence == GeoConfidence.invalid) {
          return null;
        }
        final regionId = resolution.regionId;
        if (regionId == null) return null;

        final repository = ref.read(regionRepositoryProvider);
        final existing = await repository.getUserRegion(user.id);
        if (!RegionPreferencePolicy.shouldPersistDetected(
          confidence: resolution.confidence,
          existing: existing,
        )) {
          return null;
        }
        await repository.setUserRegion(
          userId: user.id,
          regionId: regionId,
          source: RegionPreferenceSource.detected,
        );
        ref.invalidate(currentUserRegionProvider);
        return resolution;
      };
    });
