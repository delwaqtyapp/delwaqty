import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/data/datasources/remote/platform_intelligence_data_source.dart';
import 'package:delwaqty/features/admin/domain/entities/platform_intelligence.dart';
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';

/// Records the region the dashboard asks the revenue RPC for. The RPC takes a
/// p_region_id and scopes its own queries, so the wiring is what matters here.
class _RecordingDataSource implements PlatformIntelligenceDataSource {
  String? lastRegionId;
  int calls = 0;

  @override
  Future<RevenueOverview> getRevenueBreakdown({
    DateTime? from,
    DateTime? to,
    String? regionId,
  }) async {
    calls++;
    lastRegionId = regionId;
    return RevenueOverview.fromJson(const <String, dynamic>{});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('revenue breakdown asks for the selected scope region', () async {
    final fake = _RecordingDataSource();
    final container = ProviderContainer(
      overrides: [
        platformIntelligenceDataSourceProvider.overrideWithValue(fake),
      ],
    );
    addTearDown(container.dispose);

    // No selection: the RPC is asked for the whole footprint.
    await container.read(revenueBreakdownProvider.future);
    expect(fake.lastRegionId, isNull);

    // A scope selection is passed through to the RPC.
    container.read(adminScopeRegionProvider.notifier).state = 'region-a';
    await Future<void>.delayed(Duration.zero);
    await container.read(revenueBreakdownProvider.future);
    expect(fake.lastRegionId, 'region-a');

    // Clearing it goes back to the whole footprint.
    container.read(adminScopeRegionProvider.notifier).state = null;
    await Future<void>.delayed(Duration.zero);
    await container.read(revenueBreakdownProvider.future);
    expect(fake.lastRegionId, isNull);
  });
}
