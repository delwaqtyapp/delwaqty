import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/spatial_resolution.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';

const _doneKeyBase = 'home_area_confirm_done_v1';

/// The done flag is kept per person: the signed-in user id, or 'guest'.
String _doneKeyFor(Ref ref) {
  final auth = ref.read(authStateProvider);
  final id = auth is AuthAuthenticated ? auth.user.id : 'guest';
  return '${_doneKeyBase}_$id';
}

/// The area the home top area shows: a village / unit name plus its
/// "markaz . governorate" line, and whether the match is only doubtful.
@immutable
class HomeArea {
  const HomeArea({
    this.regionId,
    this.nameAr,
    this.nameEn,
    this.markazAr,
    this.markazEn,
    this.governorateAr,
    this.governorateEn,
    this.address,
    this.doubtful = false,
    this.autoDetected = false,
  });

  final String? regionId;
  final String? nameAr;
  final String? nameEn;
  final String? markazAr;
  final String? markazEn;
  final String? governorateAr;
  final String? governorateEn;

  /// Reverse-geocoded text, used only when no region could be resolved.
  final String? address;

  /// True only for an APPROX spatial match (nearest village, not contained).
  final bool doubtful;

  /// True when the area comes from the GPS fix, not from a region the user
  /// confirmed. The header opens its location chip once for these.
  final bool autoDetected;

  String? name({required bool ar}) {
    final n = ar ? nameAr : (nameEn ?? nameAr);
    if (n != null && n.isNotEmpty) return n;
    return address;
  }

  /// "markaz . governorate" (either part may be missing).
  String? subtitle({required bool ar}) {
    final parts = <String>[
      if ((ar ? markazAr : (markazEn ?? markazAr))?.isNotEmpty ?? false)
        (ar ? markazAr : (markazEn ?? markazAr))!,
      if ((ar ? governorateAr : (governorateEn ?? governorateAr))?.isNotEmpty ??
          false)
        (ar ? governorateAr : (governorateEn ?? governorateAr))!,
    ];
    return parts.isEmpty ? null : parts.join(' \u2022 ');
  }
}

/// Set once the header has opened its location chip by itself for the first
/// auto-detected fix of this app session. It never opens by itself again.
class HomeLocationAutoOpenedNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void markDone() => state = true;
}

final homeLocationAutoOpenedProvider =
    NotifierProvider<HomeLocationAutoOpenedNotifier, bool>(
      HomeLocationAutoOpenedNotifier.new,
    );

/// True for this session once the user picked a point on the map: the picked
/// point (the session location) then wins over the stored confirmed area, and
/// it is never flagged doubtful because the user chose it on purpose.
class HomeMapPickNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void picked() => state = true;
}

final homeMapPickProvider = NotifierProvider<HomeMapPickNotifier, bool>(
  HomeMapPickNotifier.new,
);

/// Resolves the area for the home top area. A fresh GPS fix wins: it is
/// resolved on the server and only an APPROX match is flagged doubtful. The
/// region the user confirmed (manual / verified on the account, or confirmed
/// on this device as a guest) is the fallback for when there is no fix at
/// all (permission or service off, timeout). A point the user map-picked
/// this session arrives through the fix and is never doubtful. Nothing is
/// persisted here.
final homeAreaProvider = FutureProvider<HomeArea?>((ref) async {
  final repo = ref.watch(regionRepositoryProvider);

  Future<HomeArea?> fromRegion(String id) async {
    final region = await ref
        .watch(regionByIdProvider(id).future)
        .catchError((Object _) => null);
    if (region == null) return null;
    final chain = <Region>[];
    var parentId = region.parentRegionId;
    for (var i = 0; i < 3 && parentId != null; i++) {
      final p = await ref
          .watch(regionByIdProvider(parentId).future)
          .catchError((Object _) => null);
      if (p == null || p.type == RegionType.country) break;
      chain.add(p);
      parentId = p.parentRegionId;
    }
    final gov = chain.isNotEmpty ? chain.last : null;
    final markaz = chain.length > 1 ? chain.first : null;
    return HomeArea(
      regionId: region.id,
      nameAr: region.nameAr,
      nameEn: region.nameEn,
      markazAr: markaz?.nameAr,
      markazEn: markaz?.nameEn,
      governorateAr: gov?.nameAr,
      governorateEn: gov?.nameEn,
    );
  }

  final mapPick = ref.watch(homeMapPickProvider);

  // 1) The GPS fix, resolved on the server. A fresh fix beats the stored
  // confirmed area: the saved region can be from another city (an old trip,
  // a manual pick), while the fix says where the phone is now. The
  // discovery catalog reads the same userLocationProvider, so the header
  // and the catalog never name different areas; browsing another area is
  // the map pick's job (it writes that provider for the session).
  final location = await ref
      .watch(userLocationProvider.future)
      .catchError((Object _) => null);
  if (location == null) {
    // 2) No fix (permission or service off, timeout): fall back to the
    // region the user confirmed (account, or this device for a guest).
    final saved = mapPick
        ? null
        : await ref
              .watch(currentUserRegionProvider.future)
              .catchError((Object _) => null);
    if (saved != null && saved.source != RegionPreferenceSource.detected) {
      return fromRegion(saved.regionId);
    }
    return null;
  }
  SpatialResolution? res;
  try {
    res = await repo.resolveRegionForPoint(
      lat: location.latitude,
      lon: location.longitude,
      maxDepth: 3,
    );
  } catch (_) {
    res = null;
  }
  final usable =
      res != null &&
      res.regionId != null &&
      (res.confidence == GeoConfidence.high ||
          res.confidence == GeoConfidence.medium ||
          res.confidence == GeoConfidence.approx);
  if (usable) {
    final base = await fromRegion(res.regionId!);
    return HomeArea(
      regionId: res.regionId,
      nameAr: res.nameAr ?? base?.nameAr,
      nameEn: res.nameEn ?? base?.nameEn,
      markazAr: base?.markazAr,
      markazEn: base?.markazEn,
      governorateAr: res.governorateNameAr ?? base?.governorateAr,
      governorateEn: res.governorateNameEn ?? base?.governorateEn,
      doubtful: !mapPick && res.confidence == GeoConfidence.approx,
      autoDetected: !mapPick,
    );
  }
  return HomeArea(address: location.detailedAddress, autoDetected: !mapPick);
});

/// Whether the doubtful-location card is gone for good for this person
/// (answered Yes or dismissed). Stored on the device per user id, so a second
/// person on the same phone still sees the card.
class HomeConfirmDoneNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    ref.watch(
      authStateProvider.select(
        (a) => a is AuthAuthenticated ? a.user.id : 'guest',
      ),
    );
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_doneKeyFor(ref)) ?? false;
  }

  Future<void> markDone() async {
    final key = _doneKeyFor(ref);
    state = const AsyncData(true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, true);
    } catch (_) {
      // The card is already gone for this session; a failed write only means
      // it may come back on the next start.
    }
  }
}

final homeConfirmDoneProvider =
    AsyncNotifierProvider<HomeConfirmDoneNotifier, bool>(
      HomeConfirmDoneNotifier.new,
    );

bool _confirming = false;

/// "Yes, I am here": saves the doubtful area as verified (on the account, or
/// on this device for a guest), then retires the card. Returns false and
/// changes nothing when the save fails, so the card stays. A second tap while
/// a save is running is ignored. Once the area itself is saved the answer is
/// a success even if retiring the card fails.
Future<bool> confirmHomeArea(WidgetRef ref, HomeArea area) async {
  final id = area.regionId;
  if (id == null || _confirming) return false;
  _confirming = true;
  try {
    final auth = ref.read(authStateProvider);
    if (auth is AuthAuthenticated) {
      final region = await ref.read(regionByIdProvider(id).future);
      if (region == null) return false;
      await ref.read(selectRegionProvider)(
        region: region,
        source: RegionPreferenceSource.verified,
      );
    } else {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(guestRegionPrefsKey, id);
      ref.invalidate(currentUserRegionProvider);
    }
  } catch (_) {
    return false;
  } finally {
    _confirming = false;
  }
  try {
    await ref.read(homeConfirmDoneProvider.notifier).markDone();
  } catch (_) {}
  ref.invalidate(homeAreaProvider);
  return true;
}
