import 'dart:async';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_elevation.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/delivery_order.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/driver/domain/route/route_tile_config.dart';
import 'package:delwaqty/features/driver/domain/route/stop_route_planner.dart';
import 'package:delwaqty/features/driver/presentation/providers/route_plan_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart'
    show kFloatingNavClearance;
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/gradient_background.dart';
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
///
/// Styling is the app's glass house style: one lilac-blue wash behind the
/// whole page, translucent cards over it, and nothing floating over the map
/// except the recenter button, so no layout moves between states.
/// Where the map comes from: URL, attribution, User-Agent and key in one
/// place. Switching provider is a one-line change here.
const RouteTileConfig _routeTiles = RouteTileConfig.openStreetMap;

class DriverRoutePlanPage extends ConsumerWidget {
  const DriverRoutePlanPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authStateProvider);
    final userId = authState is AuthAuthenticated ? authState.user.id : null;
    if (userId == null) {
      return _WashedScaffold(
        title: l10n.routePlanTitle,
        child: Center(child: Text(l10n.pleaseLogIn)),
      );
    }
    final profileAsync = ref.watch(driverProfileProvider(userId));
    return _WashedScaffold(
      title: l10n.routePlanTitle,
      child: profileAsync.when(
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

/// One continuous lilac-blue surface from the status bar to the nav bar.
///
/// The wash sits outside the [Scaffold] so the transparent app bar shares the
/// same surface instead of stacking a second colour on top of it.
class _WashedScaffold extends StatelessWidget {
  const _WashedScaffold({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return GradientBackground(
      // The shared wash starts from a light lavender in dark mode, which
      // leaves the title and the card text with nothing to sit on. The dark
      // surface here runs deep purple into the app's dark base instead.
      colors: isDark
          ? [AppColors.brandPurpleDeep, AppColors.surfaceDark]
          : null,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        body: child,
      ),
    );
  }
}

/// The glass tints the route screen uses, resolved once per build so every
/// card on the page sits on the same surface.
class _RouteGlass {
  const _RouteGlass._({
    required this.card,
    required this.cardBorder,
    required this.raised,
    required this.raisedBorder,
    required this.staleTint,
    required this.staleBorder,
    required this.offlineTint,
    required this.offlineBorder,
  });

  factory _RouteGlass.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return _RouteGlass._(
        card: Colors.white.withValues(alpha: 0.08),
        cardBorder: Colors.white.withValues(alpha: 0.16),
        raised: Colors.white.withValues(alpha: 0.16),
        raisedBorder: AppColors.brandGradientEndSoft.withValues(alpha: 0.85),
        staleTint: AppColors.warningDark.withValues(alpha: 0.20),
        staleBorder: AppColors.warningDark.withValues(alpha: 0.55),
        offlineTint: AppColors.errorDark.withValues(alpha: 0.22),
        offlineBorder: AppColors.errorDark.withValues(alpha: 0.55),
      );
    }
    return _RouteGlass._(
      card: Colors.white.withValues(alpha: 0.55),
      cardBorder: Colors.white.withValues(alpha: 0.75),
      raised: Colors.white.withValues(alpha: 0.82),
      raisedBorder: AppColors.brandPurple.withValues(alpha: 0.85),
      staleTint: AppColors.warningLight.withValues(alpha: 0.24),
      staleBorder: AppColors.warningLight.withValues(alpha: 0.55),
      offlineTint: AppColors.errorLight.withValues(alpha: 0.26),
      offlineBorder: AppColors.errorLight.withValues(alpha: 0.65),
    );
  }

  final Color card;
  final Color cardBorder;
  final Color raised;
  final Color raisedBorder;
  final Color staleTint;
  final Color staleBorder;
  final Color offlineTint;
  final Color offlineBorder;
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
    // A mutable map on purpose: flutter_map adds its own header entries to
    // this map while building the tile layer, and a const map throws there.
    headers: <String, String>{'User-Agent': _routeTiles.userAgent},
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
        // The hole this closes: a failed read with nothing cached used to
        // drop the captain on a bare error screen. He is in the street with
        // no signal at exactly that moment, so he gets a plain sentence and
        // a retry, not a stack of diagnostics.
        return _OfflineNoRun(onRefresh: _refresh);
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
          // One banner, over the run it describes: the read failed, so what
          // is on screen is the last thing that loaded. It pushes the content
          // down instead of covering it.
          if (isStale) const _StaleBanner(),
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
          // Below the map, never over it: the owner's rule is that nothing on
          // this screen moves between states.
          _RunSummary(
            plan: plan,
            startedFromShop: captainPoint == null,
            stopCount: deliveries.length,
          ),
          if (next != null) ...[
            const SizedBox(height: AppSpacing.d16),
            _FinishStopButton(
              label: l10n.routeFinishStop,
              onPressed: () => _openStop(next),
            ),
            const SizedBox(height: AppSpacing.d8),
            // The hint sits on the wash, not on glass: gray on that lilac
            // measured about 2.7:1, so it gets its own surface like the rest.
            Align(
              child: GlassCard(
                borderRadius: AppSpacing.d24,
                blurAmount: 12,
                boxShadow: const [],
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.d12,
                  vertical: AppSpacing.d8,
                ),
                backgroundColor: isDark
                    ? AppColors.surfaceDark.withValues(alpha: 0.78)
                    : Colors.white.withValues(alpha: 0.84),
                child: Text(
                  l10n.routeFinishHint,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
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

/// The banner over a run that could not be refreshed.
///
/// The state rides on an accent edge and the icon, not on a full-surface
/// tint: a translucent yellow over the lilac wash blends to dusty rose on a
/// real phone, and dark text on that is hard to read. The base stays a light
/// glass sheet, so the words keep their contrast.
class _StaleBanner extends StatelessWidget {
  const _StaleBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.d12),
      child: _StateBanner(
        accent: isDark ? AppColors.warningDark : AppColors.warningLight,
        icon: Icons.history_rounded,
        message: AppLocalizations.of(context).routeStale,
      ),
    );
  }
}

/// One banner shape for both states: light glass sheet, accent edge, icon and
/// message. The icon grows with the text so it does not shrink to a dot next
/// to doubled copy.
class _StateBanner extends StatelessWidget {
  const _StateBanner({
    required this.accent,
    required this.icon,
    required this.message,
    this.footer,
  });

  final Color accent;
  final IconData icon;
  final String message;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final iconSize = MediaQuery.textScalerOf(context)
        .scale(AppSpacing.d20)
        .clamp(AppSpacing.d20, AppSpacing.d32);
    return GlassCard(
      backgroundColor: isDark
          ? AppColors.surfaceDark.withValues(alpha: 0.82)
          : Colors.white.withValues(alpha: 0.86),
      borderColor: accent.withValues(alpha: 0.45),
      padding: EdgeInsets.zero,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: AppSpacing.d4, color: accent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.d12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, color: accent, size: iconSize),
                        const SizedBox(width: AppSpacing.d8),
                        Expanded(
                          child: Text(
                            message,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (footer != null) ...[
                      const SizedBox(height: AppSpacing.d12),
                      footer!,
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The state that had no screen at all: the read failed and there is no
/// earlier run on this phone to fall back to.
///
/// No map and no stop list, because there is nothing to draw. One sentence, a
/// real button, and a hint. It never shows the empty-run text: telling a
/// captain with orders that he has none is worse than telling him nothing.
class _OfflineNoRun extends StatelessWidget {
  const _OfflineNoRun({required this.onRefresh});

  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = isDark ? AppColors.errorDark : AppColors.errorLight;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.screenHorizontalPadding),
        children: [
          _StateBanner(
            accent: accent,
            icon: Icons.cloud_off_rounded,
            message: l10n.routeOfflineEmpty,
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // minHeight keeps the 48dp tap target while letting the
                // button grow with the text scale instead of clipping the
                // label.
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.d48,
                    minWidth: AppSpacing.d96,
                  ),
                  child: FilledButton.tonalIcon(
                    onPressed: onRefresh,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(AppSpacing.d96, AppSpacing.d48),
                    ),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(l10n.errorRetryCta),
                  ),
                ),
                const SizedBox(height: AppSpacing.d8),
                Text(
                  l10n.routeOfflineEmptyHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The one primary action: a purple gradient with the brand glow, so it reads
/// as the same button as the rest of the app.
class _FinishStopButton extends StatelessWidget {
  const _FinishStopButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(AppSpacing.radiusXl);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [AppColors.brandGradientStart, AppColors.brandGradientEnd],
        ),
        borderRadius: radius,
        boxShadow: AppElevation.shadowGlow,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.d16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.flag_rounded, color: Colors.white),
                const SizedBox(width: AppSpacing.d8),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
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
                  urlTemplate: _routeTiles.resolvedUrlTemplate,
                  userAgentPackageName: _routeTiles.packageName,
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
              top: AppSpacing.d12,
              child: _MapControlButton(
                onPressed: onRecenter,
                tooltip: AppLocalizations.of(context).routeRecenter,
                icon: Icons.my_location_rounded,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The one control that floats over the map: a white glass circle, matching
/// the mockup, instead of a Material floating button.
class _MapControlButton extends StatelessWidget {
  const _MapControlButton({
    required this.onPressed,
    required this.tooltip,
    required this.icon,
  });

  final VoidCallback onPressed;
  final String tooltip;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.92),
        shape: const CircleBorder(),
        elevation: 0,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.d8),
            child: Icon(
              icon,
              color: AppColors.brandPurple,
              size: AppSpacing.d20,
            ),
          ),
        ),
      ),
    );
  }
}

/// The next stop wears the brand gradient; the rest are white glass with a
/// purple ring, so the eye lands on the stop the captain drives to first.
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
    final radius = BorderRadius.circular(size);
    final isDark = theme.brightness == Brightness.dark;
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: isNext
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.brandGradientStart,
                    AppColors.brandGradientEnd,
                  ],
                )
              : null,
          color: isNext
              ? null
              : Colors.white.withValues(alpha: isDark ? 0.9 : 0.95),
          shape: BoxShape.circle,
          border: Border.all(
            color: isNext
                ? Colors.white.withValues(alpha: 0.9)
                : AppColors.brandPurple,
            width: 2,
          ),
          boxShadow: AppElevation.shadowSm,
        ),
        child: Center(
          child: Text(
            '$position',
            style: theme.textTheme.labelLarge?.copyWith(
              color: isNext ? Colors.white : AppColors.brandPurple,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}

/// The captain's own position stays blue so it never reads as a stop.
class _CaptainPin extends StatelessWidget {
  const _CaptainPin();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.brandBlue,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: AppElevation.shadowSm,
      ),
      child: Icon(
        Icons.navigation_rounded,
        size: AppSpacing.d16,
        color: Colors.white,
      ),
    );
  }
}

/// The OpenStreetMap credit: always on the map, never a label across it.
///
/// The text scale is clamped here on purpose. This is a licence notice, not
/// body copy: at a doubled text scale it would otherwise spread across the
/// map corner and cover the streets the captain is reading.
class _OsmAttribution extends StatelessWidget {
  const _OsmAttribution();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // The chip stays legible over light raster tiles in both themes: white
    // glass with dark text in light mode, dark glass with light text in dark.
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.d4),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.surfaceDark.withValues(alpha: 0.78)
                  : Colors.white.withValues(alpha: 0.78),
              borderRadius: AppSpacing.borderRadiusSm,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.d4,
                vertical: AppSpacing.d0,
              ),
              child: Text(
                _routeTiles.attribution,
                maxLines: 1,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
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
    final glass = _RouteGlass.of(context);
    final kilometres = plan.totalDistanceMetres / 1000;
    final minutes = (plan.totalDuration.inSeconds / 60).ceil();
    return GlassCard(
      backgroundColor: glass.card,
      borderColor: glass.cardBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Three figures across at normal scale. At 1.5 and above they
          // become label-left / value-right rows, so the value keeps its unit
          // on one line and no label is squeezed into a third of 320dp.
          Builder(
            builder: (context) {
              final large = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
              final stats = <Widget>[
                _SummaryStat(
                  label: l10n.distance,
                  number: kilometres.toStringAsFixed(1),
                  unit: l10n.kmShort,
                ),
                _SummaryStat(
                  label: l10n.routeEstimatedTime,
                  number: '$minutes',
                  unit: l10n.minutesShort,
                ),
                _SummaryStat(label: l10n.routeStops, number: '$stopCount'),
              ];
              if (large) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < stats.length; i++) ...[
                      if (i > 0) const SizedBox(height: AppSpacing.d12),
                      stats[i],
                    ],
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final stat in stats) Expanded(child: stat)],
              );
            },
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
    );
  }
}

/// One figure of the run summary.
///
/// The unit is its own line under the number, never beside it: at a doubled
/// text scale a number and its unit on one line split apart, and "6.4" with
/// "كم" on the next row reads correctly where "6.4 / كم" would not.
class _SummaryStat extends StatelessWidget {
  const _SummaryStat({required this.label, required this.number, this.unit});

  final String label;
  final String number;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unitText = unit;
    final numberStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );
    final unitStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // Number and unit never separate: they are separate Text widgets in a row
    // that cannot wrap, so a line break can only fall between figures.
    final value = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(number, style: numberStyle),
        if (unitText != null) ...[
          const SizedBox(width: AppSpacing.d4),
          Text(unitText, style: unitStyle),
        ],
      ],
    );

    if (MediaQuery.textScalerOf(context).scale(1) >= 1.5) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: Text(label, style: labelStyle)),
          const SizedBox(width: AppSpacing.d12),
          value,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(number, style: numberStyle),
        if (unitText != null) Text(unitText, style: unitStyle),
        const SizedBox(height: AppSpacing.d4),
        Text(label, style: labelStyle),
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
    final glass = _RouteGlass.of(context);
    final kilometres = leg.distanceMetres / 1000;
    final minutes = (leg.duration.inSeconds / 60).ceil();
    final radius = BorderRadius.circular(AppSpacing.radiusCard);
    // At a large text scale the chip takes its own line: sharing the name row
    // squeezes the name into two broken lines beside it.
    final large = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    return GlassCard(
      padding: EdgeInsets.zero,
      backgroundColor: isNext ? glass.raised : glass.card,
      borderColor: isNext ? glass.raisedBorder : glass.cardBorder,
      borderWidth: isNext ? 1.5 : 1,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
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
                      if (isNext && large)
                        const Padding(
                          padding: EdgeInsets.only(bottom: AppSpacing.d4),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: _NextChip(),
                          ),
                        ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              leg.stop.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (isNext && !large) const _NextChip(),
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
                      // Distance and time as two unbreakable pairs: at a
                      // doubled text scale a single string splits between a
                      // number and its unit, and "3" alone on a line is a
                      // different number.
                      Wrap(
                        spacing: AppSpacing.d12,
                        runSpacing: AppSpacing.d4,
                        children: [
                          _MetaPair(
                            number: kilometres.toStringAsFixed(1),
                            unit: l10n.kmShort,
                          ),
                          _MetaPair(
                            number: '$minutes',
                            unit: l10n.minutesShort,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (onCall != null)
                  IconButton(
                    onPressed: onCall,
                    tooltip: l10n.callCustomer,
                    // 48dp target, and the glyph grows with the text so it
                    // does not look like a 24dp speck at a doubled scale.
                    constraints: const BoxConstraints.tightFor(
                      width: AppSpacing.d48,
                      height: AppSpacing.d48,
                    ),
                    iconSize: MediaQuery.textScalerOf(context)
                        .scale(AppSpacing.d24)
                        .clamp(AppSpacing.d24, AppSpacing.d32),
                    icon: const Icon(Icons.call_rounded),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A number with its unit, kept on one line whatever the text scale.
class _MetaPair extends StatelessWidget {
  const _MetaPair({required this.number, required this.unit});

  final String number;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(number, style: style),
        const SizedBox(width: AppSpacing.d4),
        Text(unit, style: style),
      ],
    );
  }
}

/// The "next stop" chip, in V2 purple: solid, so it stays readable on the
/// more opaque next-stop card.
class _NextChip extends StatelessWidget {
  const _NextChip();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.brandPurple,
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
            color: Colors.white,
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
    final glass = _RouteGlass.of(context);
    final radius = BorderRadius.circular(AppSpacing.radiusCard);
    return GlassCard(
      padding: EdgeInsets.zero,
      backgroundColor: glass.card,
      borderColor: glass.cardBorder,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.d12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.location_off_rounded,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: AppSpacing.d12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stop.label,
                        maxLines: 2,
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
      ),
    );
  }
}
