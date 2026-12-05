import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/delivery_order.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/driver/domain/route/stop_route_planner.dart';
import 'package:delwaqty/features/driver/presentation/providers/route_plan_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart'
    show kFloatingNavClearance;
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

/// The captain's run: every order he is carrying, in the order he should
/// drive them, on a map that lives inside this app.
///
/// The order is computed on the device ([StopRoutePlanner]) because the
/// platform has no routing budget: no Directions API, no key, no monthly
/// bill. Distances are straight-line and are labelled as such. The map is
/// OpenStreetMap raster tiles, which need no account; the tile client sends
/// its own User-Agent and keeps a bounded on-disk cache, as the OSM tile
/// policy requires.
///
/// Finishing a stop is not decided here: the button opens the delivery screen
/// that owns the customer's code and the proof, because migration 604 makes
/// that the only way an order may close.
class DriverRoutePlanPage extends ConsumerWidget {
  const DriverRoutePlanPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authStateProvider);
    final userId = authState is AuthAuthenticated ? authState.user.id : null;
    if (userId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.routePlanTitle)),
        body: Center(child: Text(l10n.pleaseLogIn)),
      );
    }
    final profileAsync = ref.watch(driverProfileProvider(userId));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.routePlanTitle)),
      body: profileAsync.when(
        loading: () => const _RouteLoading(),
        error: (error, _) => ErrorState(
          message: appErrorText(context, error),
          retryLabel: l10n.errorRetryCta,
          onRetry: () => ref.invalidate(driverProfileProvider(userId)),
        ),
        data: (profile) {
          if (profile == null) {
            return AppEmptyState(
              icon: Icons.delivery_dining_outlined,
              title: l10n.becomeADriver,
              message: l10n.joinFleetSubtitle,
            );
          }
          return _RouteBody(driverId: profile.id);
        },
      ),
    );
  }
}

class _RouteLoading extends StatelessWidget {
  const _RouteLoading();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.d16),
      children: const [
        ShimmerCard(height: AppSpacing.d96 * 2),
        SizedBox(height: AppSpacing.d12),
        ShimmerCard(height: AppSpacing.d72),
        SizedBox(height: AppSpacing.d12),
        ShimmerCard(height: AppSpacing.d72),
      ],
    );
  }
}

class _RouteBody extends ConsumerStatefulWidget {
  const _RouteBody({required this.driverId});

  final String driverId;

  @override
  ConsumerState<_RouteBody> createState() => _RouteBodyState();
}

class _RouteBodyState extends ConsumerState<_RouteBody> {
  /// Names this app to the tile server. The OSM policy blocks clients that
  /// send a library default or another app's agent.
  static const String _userAgent = 'DelwaqtyDriver/1.0 (com.delwaqty.driver)';

  /// 100 MB of tiles on disk: enough for the streets a captain drives, small
  /// enough that the cache cannot eat a cheap phone's storage.
  static const int _tileCacheBytes = 100 * 1024 * 1024;

  /// The map takes a little over a third of the screen; the ordered list is
  /// what the captain works from, so it keeps the rest.
  static const double _mapHeightFactor = 0.38;

  /// The last run that actually loaded. A failed poll must not blank the
  /// screen: the driver keeps his stops and is told they are out of date.
  List<DeliveryOrder> _lastRun = const <DeliveryOrder>[];

  late final MapController _mapController = MapController();
  late final NetworkTileProvider _tileProvider = NetworkTileProvider(
    headers: const {'User-Agent': _userAgent},
    silenceExceptions: true,
    cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(
      maxCacheSize: _tileCacheBytes,
    ),
  );

  @override
  void dispose() {
    _mapController.dispose();
    _tileProvider.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(captainActiveDeliveriesProvider(widget.driverId));
  }

  PlannedRoute _plan(List<DeliveryOrder> deliveries, Position? position) {
    final stops = <RouteStop>[
      for (final order in deliveries)
        RouteStop(
          id: order.id,
          label: _nameOf(order),
          address: order.dropoffAddress,
          phone: order.recipientPhone,
          latitude: order.dropoffLatitude,
          longitude: order.dropoffLongitude,
        ),
    ];
    final first = deliveries.isEmpty ? null : deliveries.first;
    return ref
        .watch(stopRoutePlannerProvider)
        .plan(
          stops: stops,
          fromLatitude: position?.latitude ?? first?.pickupLatitude,
          fromLongitude: position?.longitude ?? first?.pickupLongitude,
        );
  }

  String _nameOf(DeliveryOrder order) {
    final name = order.recipientName?.trim() ?? '';
    if (name.isNotEmpty) return name;
    return AppLocalizations.of(context).customer;
  }

  void _openStop(RouteStop stop) {
    context.push('/driver/delivery/${stop.id}');
  }

  Future<void> _callCustomer(RouteStop stop) async {
    final phone = stop.phone?.trim() ?? '';
    if (phone.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    try {
      final launched = await launchUrl(
        Uri(scheme: 'tel', path: phone),
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
      }
    } catch (_) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
    }
  }

  void _fitToRun(List<LatLng> points) {
    if (points.isEmpty) return;
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: const EdgeInsets.all(AppSpacing.d40),
        maxZoom: 16,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final deliveriesAsync = ref.watch(
      captainActiveDeliveriesProvider(widget.driverId),
    );
    final position = ref.watch(driverLivePositionProvider(widget.driverId));
    final fresh = deliveriesAsync.value ?? const <DeliveryOrder>[];
    // A good read replaces the remembered run, empty included: when the last
    // stop is done the screen must clear, not keep the finished run.
    if (!deliveriesAsync.hasError && deliveriesAsync.hasValue) {
      _lastRun = fresh;
    }
    // 663: a failed poll keeps the last known run on screen and marks it
    // stale, instead of freezing or blanking while looking healthy.
    final deliveries = fresh.isNotEmpty ? fresh : _lastRun;
    final isStale = deliveriesAsync.hasError && deliveries.isNotEmpty;

    if (deliveries.isEmpty) {
      if (deliveriesAsync.isLoading) return const _RouteLoading();
      if (deliveriesAsync.hasError) {
        return ErrorState(
          message: appErrorText(context, deliveriesAsync.error!),
          retryLabel: l10n.errorRetryCta,
          onRetry: () =>
              ref.invalidate(captainActiveDeliveriesProvider(widget.driverId)),
        );
      }
      return _EmptyRun(onRefresh: _refresh);
    }

    final plan = _plan(deliveries, position);
    final captainPoint = position == null
        ? null
        : LatLng(position.latitude, position.longitude);
    final stopPoints = <LatLng>[
      for (final leg in plan.legs)
        LatLng(leg.stop.latitude!, leg.stop.longitude!),
    ];
    final cameraPoints = <LatLng>[
      if (captainPoint != null) captainPoint,
      ...stopPoints,
    ];
    final next = plan.nextStop;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontalPadding,
          AppSpacing.d12,
          AppSpacing.screenHorizontalPadding,
          kFloatingNavClearance +
              MediaQuery.paddingOf(context).bottom +
              AppSpacing.d16,
        ),
        children: [
          if (isStale) const _OfflineNotice(),
          if (cameraPoints.isNotEmpty)
            _RouteMap(
              controller: _mapController,
              tileProvider: _tileProvider,
              stops: stopPoints,
              captain: captainPoint,
              onRecenter: () => _fitToRun(cameraPoints),
              height: (MediaQuery.sizeOf(context).height * _mapHeightFactor)
                  .clamp(AppSpacing.d96 * 2, AppSpacing.d96 * 4),
            ),
          const SizedBox(height: AppSpacing.d16),
          _RunSummary(
            plan: plan,
            startedFromShop: captainPoint == null,
            stopCount: deliveries.length,
          ),
          if (next != null) ...[
            const SizedBox(height: AppSpacing.d16),
            FilledButton.icon(
              onPressed: () => _openStop(next),
              icon: const Icon(Icons.flag_rounded),
              label: Text(l10n.routeFinishStop),
            ),
            const SizedBox(height: AppSpacing.d4),
            Text(
              l10n.routeFinishHint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.d24),
          for (var i = 0; i < plan.legs.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.d12),
              child: _StopTile(
                position: i + 1,
                leg: plan.legs[i],
                isNext: i == 0,
                onOpen: () => _openStop(plan.legs[i].stop),
                onCall: plan.legs[i].stop.phone?.trim().isNotEmpty ?? false
                    ? () => _callCustomer(plan.legs[i].stop)
                    : null,
              ),
            ),
          if (plan.unlocated.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.d12),
            Text(
              l10n.routeNoLocation,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.d4),
            Text(
              l10n.routeNoLocationHint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.d12),
            for (final stop in plan.unlocated)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.d12),
                child: _UnlocatedStopTile(
                  stop: stop,
                  onOpen: () => _openStop(stop),
                  onCall: stop.phone?.trim().isNotEmpty ?? false
                      ? () => _callCustomer(stop)
                      : null,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _EmptyRun extends StatelessWidget {
  const _EmptyRun({required this.onRefresh});

  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.d24),
        children: [
          AppEmptyState(
            icon: Icons.route_rounded,
            title: l10n.routeEmptyTitle,
            message: l10n.routeEmptyBody,
          ),
        ],
      ),
    );
  }
}

class _OfflineNotice extends StatelessWidget {
  const _OfflineNotice();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.d12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer,
          borderRadius: AppSpacing.borderRadiusMd,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.d12),
          child: Row(
            children: [
              Icon(
                Icons.cloud_off_rounded,
                color: theme.colorScheme.onErrorContainer,
              ),
              const SizedBox(width: AppSpacing.d8),
              Expanded(
                child: Text(
                  AppLocalizations.of(context).routeOffline,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteMap extends StatelessWidget {
  const _RouteMap({
    required this.controller,
    required this.tileProvider,
    required this.stops,
    required this.captain,
    required this.onRecenter,
    required this.height,
  });

  final MapController controller;
  final NetworkTileProvider tileProvider;
  final List<LatLng> stops;
  final LatLng? captain;
  final VoidCallback onRecenter;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final points = <LatLng>[if (captain != null) captain!, ...stops];
    final initial = points.isEmpty
        ? const LatLng(30.0444, 31.2357)
        : points.first;
    return SizedBox(
      height: height,
      child: ClipRRect(
        borderRadius: AppSpacing.borderRadiusCard,
        child: Stack(
          children: [
            FlutterMap(
              mapController: controller,
              options: MapOptions(
                initialCenter: initial,
                initialZoom: 14,
                initialCameraFit: points.length > 1
                    ? CameraFit.bounds(
                        bounds: LatLngBounds.fromPoints(points),
                        padding: const EdgeInsets.all(AppSpacing.d40),
                        maxZoom: 16,
                      )
                    : null,
                minZoom: 10,
                maxZoom: 18,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.delwaqty.driver',
                  maxNativeZoom: 18,
                  // Smaller look-ahead than the default: fewer decoded tiles
                  // held in RAM on a phone with a small memory budget.
                  keepBuffer: 1,
                  panBuffer: 0,
                  tileDisplay: const TileDisplay.instantaneous(),
                  evictErrorTileStrategy:
                      EvictErrorTileStrategy.notVisibleRespectMargin,
                  tileProvider: tileProvider,
                ),
                if (points.length > 1)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: points,
                        strokeWidth: 4,
                        color: theme.colorScheme.primary,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    for (var i = 0; i < stops.length; i++)
                      Marker(
                        point: stops[i],
                        width: AppSpacing.d40,
                        height: AppSpacing.d40,
                        child: _StopPin(position: i + 1, isNext: i == 0),
                      ),
                    if (captain != null)
                      Marker(
                        point: captain!,
                        width: AppSpacing.d24,
                        height: AppSpacing.d24,
                        child: const _CaptainPin(),
                      ),
                  ],
                ),
              ],
            ),
            const _OsmAttribution(),
            Positioned(
              right: AppSpacing.d12,
              bottom: AppSpacing.d12,
              child: FloatingActionButton.small(
                heroTag: 'route-recenter',
                onPressed: onRecenter,
                tooltip: AppLocalizations.of(context).routeRecenter,
                child: const Icon(Icons.my_location_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StopPin extends StatelessWidget {
  const _StopPin({
    required this.position,
    required this.isNext,
    this.size = AppSpacing.d40,
  });

  final int position;
  final bool isNext;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isNext ? theme.colorScheme.primary : theme.colorScheme.surface,
          shape: BoxShape.circle,
          border: Border.all(color: theme.colorScheme.primary, width: 2),
        ),
        child: Center(
          child: Text(
            '$position',
            style: theme.textTheme.labelLarge?.copyWith(
              color: isNext
                  ? theme.colorScheme.onPrimary
                  : theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptainPin extends StatelessWidget {
  const _CaptainPin();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.2),
            blurRadius: 4,
          ),
        ],
      ),
      child: Icon(
        Icons.navigation_rounded,
        size: AppSpacing.d16,
        color: theme.colorScheme.primary,
      ),
    );
  }
}

class _OsmAttribution extends StatelessWidget {
  const _OsmAttribution();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.bottomLeft,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface.withValues(alpha: 0.8),
          borderRadius: AppSpacing.borderRadiusSm,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.d4,
            vertical: AppSpacing.d0,
          ),
          child: Text(
            '© OpenStreetMap contributors',
            style: theme.textTheme.labelSmall,
          ),
        ),
      ),
    );
  }
}

class _RunSummary extends StatelessWidget {
  const _RunSummary({
    required this.plan,
    required this.startedFromShop,
    required this.stopCount,
  });

  final PlannedRoute plan;
  final bool startedFromShop;
  final int stopCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final kilometres = plan.totalDistanceMetres / 1000;
    final minutes = (plan.totalDuration.inSeconds / 60).ceil();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: AppSpacing.borderRadiusCard,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.d16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _SummaryStat(
                    label: l10n.distance,
                    value: '${kilometres.toStringAsFixed(1)} ${l10n.kmShort}',
                  ),
                ),
                Expanded(
                  child: _SummaryStat(
                    label: l10n.routeEstimatedTime,
                    value: '$minutes ${l10n.minutesShort}',
                  ),
                ),
                Expanded(
                  child: _SummaryStat(
                    label: l10n.routeStops,
                    value: '$stopCount',
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.d8),
            Text(
              startedFromShop ? l10n.routeFromShop : l10n.routeStraightLine,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryStat extends StatelessWidget {
  const _SummaryStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _StopTile extends StatelessWidget {
  const _StopTile({
    required this.position,
    required this.leg,
    required this.isNext,
    required this.onOpen,
    required this.onCall,
  });

  final int position;
  final RouteLeg leg;
  final bool isNext;
  final VoidCallback onOpen;
  final VoidCallback? onCall;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final kilometres = leg.distanceMetres / 1000;
    final minutes = (leg.duration.inSeconds / 60).ceil();
    return Material(
      color: isNext
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.4)
          : theme.colorScheme.surface,
      borderRadius: AppSpacing.borderRadiusCard,
      child: InkWell(
        borderRadius: AppSpacing.borderRadiusCard,
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.d12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _StopPin(
                position: position,
                isNext: isNext,
                size: AppSpacing.d32,
              ),
              const SizedBox(width: AppSpacing.d12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            leg.stop.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (isNext) const _NextChip(),
                      ],
                    ),
                    if (leg.stop.address.trim().isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.d4),
                      Text(
                        leg.stop.address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.d4),
                    Text(
                      '${kilometres.toStringAsFixed(1)} ${l10n.kmShort} · '
                      '$minutes ${l10n.minutesShort}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (onCall != null)
                IconButton(
                  onPressed: onCall,
                  tooltip: l10n.callCustomer,
                  icon: const Icon(Icons.call_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NextChip extends StatelessWidget {
  const _NextChip();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: AppSpacing.borderRadiusPill,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.d8,
          vertical: AppSpacing.d4,
        ),
        child: Text(
          AppLocalizations.of(context).routeNextStop,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

class _UnlocatedStopTile extends StatelessWidget {
  const _UnlocatedStopTile({
    required this.stop,
    required this.onOpen,
    required this.onCall,
  });

  final RouteStop stop;
  final VoidCallback onOpen;
  final VoidCallback? onCall;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: AppSpacing.borderRadiusCard,
      child: InkWell(
        borderRadius: AppSpacing.borderRadiusCard,
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.d12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.location_off_rounded, color: theme.colorScheme.error),
              const SizedBox(width: AppSpacing.d12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stop.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (stop.address.trim().isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.d4),
                      Text(
                        stop.address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onCall != null)
                IconButton(
                  onPressed: onCall,
                  tooltip: l10n.callCustomer,
                  icon: const Icon(Icons.call_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
