import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/spatial_resolution.dart';
import 'package:delwaqty/features/_shared/regions/domain/repositories/region_repository.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';

class _Guest extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.guest();
}

class _FakeLocation extends UserLocationNotifier {
  _FakeLocation(this._fix);
  final UserLocation? _fix;
  @override
  Future<UserLocation?> build() async => _fix;
}

class _Picked extends HomeMapPickNotifier {
  @override
  bool build() => true;
}

class _Repo implements RegionRepository {
  _Repo(this.resolution);
  SpatialResolution? resolution;

  @override
  Future<SpatialResolution?> resolveRegionForPoint({
    required double lat,
    required double lon,
    int maxDepth = 2,
    double toleranceM = 25000,
  }) async => resolution;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Region _region(String id, String nameAr, {String? parentId}) => Region(
  id: id,
  code: id,
  parentRegionId: parentId,
  type: id.startsWith('g')
      ? RegionType.governorate
      : (id.startsWith('m') ? RegionType.markaz : RegionType.village),
  nameAr: nameAr,
  nameEn: nameAr,
  createdAt: DateTime(2026, 1, 1),
);

const _fix = UserLocation(
  latitude: 30.05,
  longitude: 31.23,
  detailedAddress: 'شارع التحرير، القاهرة',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<HomeArea?> resolve({
    UserLocation? fix,
    String? savedRegionId,
    SpatialResolution? resolution,
    bool mapPick = false,
  }) async {
    if (savedRegionId != null) {
      SharedPreferences.setMockInitialValues({
        guestRegionPrefsKey: savedRegionId,
      });
    }
    final regions = {
      // The stored area: السويس (what the owner saw while being in Cairo).
      'rSaved': _region('rSaved', 'السويس', parentId: 'gSaved'),
      'gSaved': _region('gSaved', 'السويس'),
      // Where the GPS fix resolves: a village in Cairo.
      'rGps': _region('rGps', 'مدينة نصر', parentId: 'mCairo'),
      'mCairo': _region('mCairo', 'مدينة نصر', parentId: 'gCairo'),
      'gCairo': _region('gCairo', 'القاهرة'),
    };
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith(_Guest.new),
        userLocationProvider.overrideWith(() => _FakeLocation(fix)),
        regionRepositoryProvider.overrideWithValue(_Repo(resolution)),
        regionByIdProvider.overrideWith((ref, id) async => regions[id]),
        if (mapPick) homeMapPickProvider.overrideWith(_Picked.new),
      ],
    );
    addTearDown(container.dispose);
    return container.read(homeAreaProvider.future);
  }

  test('a fresh GPS fix wins over the stored confirmed area', () async {
    final area = await resolve(
      fix: _fix,
      savedRegionId: 'rSaved',
      resolution: const SpatialResolution(
        regionId: 'rGps',
        nameAr: 'مدينة نصر',
        confidence: GeoConfidence.high,
        governorateNameAr: 'القاهرة',
      ),
    );
    expect(area, isNotNull);
    expect(area!.regionId, 'rGps');
    expect(area.name(ar: true), 'مدينة نصر');
    expect(area.governorateAr, 'القاهرة');
    expect(area.autoDetected, isTrue);
    expect(area.doubtful, isFalse);
  });

  test('an APPROX fix still wins and is flagged doubtful', () async {
    final area = await resolve(
      fix: _fix,
      savedRegionId: 'rSaved',
      resolution: const SpatialResolution(
        regionId: 'rGps',
        nameAr: 'مدينة نصر',
        confidence: GeoConfidence.approx,
      ),
    );
    expect(area!.regionId, 'rGps');
    expect(area.doubtful, isTrue);
  });

  // Policy (#1566): GPS wins over a stale OR deliberately picked saved
  // region. The discovery catalog keys off the same userLocationProvider,
  // so the header and the catalog never name different areas. The map pick
  // (session) is the supported way to browse another area.
  test(
    'a deliberate region-selection pick does not beat a fresh fix',
    () async {
      final regions = {
        'rSaved': _region('rSaved', 'السويس'),
        'rGps': _region('rGps', 'مدينة نصر', parentId: 'gCairo'),
        'gCairo': _region('gCairo', 'القاهرة'),
      };
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith(_Guest.new),
          userLocationProvider.overrideWith(() => _FakeLocation(_fix)),
          regionRepositoryProvider.overrideWithValue(
            _Repo(
              const SpatialResolution(
                regionId: 'rGps',
                nameAr: 'مدينة نصر',
                confidence: GeoConfidence.high,
              ),
            ),
          ),
          regionByIdProvider.overrideWith((ref, id) async => regions[id]),
          // A manual pick saved just now from the region-selection page.
          currentUserRegionProvider.overrideWith(
            (ref) async => UserRegionPreference(
              userId: 'u1',
              regionId: 'rSaved',
              source: RegionPreferenceSource.manual,
              updatedAt: DateTime.now(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final area = await container.read(homeAreaProvider.future);
      expect(area!.regionId, 'rGps');
      expect(area.autoDetected, isTrue);
    },
  );

  test('the stored area is the fallback when there is no fix', () async {
    final area = await resolve(fix: null, savedRegionId: 'rSaved');
    expect(area, isNotNull);
    expect(area!.regionId, 'rSaved');
    expect(area.name(ar: true), 'السويس');
    expect(area.autoDetected, isFalse);
    expect(area.doubtful, isFalse);
  });

  test('no fix and no stored area resolves to null', () async {
    final area = await resolve(fix: null);
    expect(area, isNull);
  });

  test('a map pick this session is never doubtful or auto-detected', () async {
    final area = await resolve(
      fix: _fix,
      savedRegionId: 'rSaved',
      resolution: const SpatialResolution(
        regionId: 'rGps',
        nameAr: 'مدينة نصر',
        confidence: GeoConfidence.approx,
      ),
      mapPick: true,
    );
    expect(area!.regionId, 'rGps');
    expect(area.doubtful, isFalse);
    expect(area.autoDetected, isFalse);
  });
}
