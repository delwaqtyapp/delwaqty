import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_card.dart';
import 'package:delwaqty/shared/widgets/readable_fit_text.dart';
import 'package:delwaqty/shared/widgets/delivery_handoff_button.dart';
import 'package:delwaqty/shared/widgets/delivery_incident_dialog.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/features/customer/delivery/data/datasources/remote/delivery_trip_tracking_source.dart';
import 'package:delwaqty/features/customer/ride/presentation/widgets/ride_map.dart';
import 'package:delwaqty/features/customer/ride/domain/entities/ride.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/driver_rating_bar.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class DeliveryTrackingPage extends ConsumerStatefulWidget {
  const DeliveryTrackingPage({required this.deliveryId, super.key});
  final String deliveryId;

  @override
  ConsumerState<DeliveryTrackingPage> createState() =>
      _DeliveryTrackingPageState();
}

class _DeliveryTrackingPageState extends ConsumerState<DeliveryTrackingPage> {
  int _rating = 0;
  final _commentController = TextEditingController();

  /// Load timeout (Area A finding 24): a stream that never emits used to
  /// leave the page on the shimmer forever. After 15s of loading, show
  /// the error state with a retry instead.
  Timer? _loadTimer;
  bool _timedOut = false;

  @override
  void initState() {
    super.initState();
    _armLoadTimer();
    // ref.listen inside build re-subscribes on every rebuild; listenManual
    // in initState subscribes once. The callback cancels the LOAD TIMER
    // when the stream settles, not the subscription: the subscription
    // itself lives for the page lifetime and Riverpod closes it on
    // unmount (ConsumerStatefulElement.unmount closes manual listeners —
    // no manual close in dispose). Same pattern at
    // service_booking_page.dart:72, also unclosed by design.
    ref.listenManual(deliveryTripStreamProvider(widget.deliveryId), (_, next) {
      if (!next.isLoading) {
        _loadTimer?.cancel();
        _loadTimer = null;
      }
    });
  }

  void _armLoadTimer() {
    _loadTimer?.cancel();
    _loadTimer = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => _timedOut = true);
    });
  }

  void _retryLoad() {
    setState(() => _timedOut = false);
    _armLoadTimer();
    ref.invalidate(deliveryTripStreamProvider(widget.deliveryId));
  }

  @override
  void dispose() {
    _loadTimer?.cancel();
    _commentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final rideAsync = ref.watch(deliveryTripStreamProvider(widget.deliveryId));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.orderTracking),
        actions: [
          ...rideAsync.when(
            loading: () => <Widget>[],
            error: (_, _) => <Widget>[],
            data: (ride) {
              if (!ride.status.isTerminal) {
                return [
                  IconButton(
                    tooltip: l10n.close,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => _showCancelDialog(context, ref, ride),
                  ),
                ];
              }
              return <Widget>[];
            },
          ),
        ],
      ),
      body: rideAsync.when(
        loading: () => _timedOut
            ? _LoadTimeoutState(onRetry: _retryLoad)
            : ListView(
                padding: const EdgeInsets.all(16),
                children: const [
                  ShimmerCard(height: 300),
                  SizedBox(height: 12),
                  ShimmerCard(),
                  SizedBox(height: 12),
                  ShimmerCard(height: 160),
                ],
              ),
        error: (e, _) => e is StateError && e.message == 'ride_not_found'
            ? _LoadTimeoutState(
                message: l10n.trackingNotFound,
                onRetry: _retryLoad,
              )
            : Center(child: Text(appErrorText(context, e))),
        data: (ride) =>
            _TrackingBody(ride: ride, deliveryId: widget.deliveryId),
      ),
      // Rating opens once the delivery is completed — and, for cash
      // deliveries, only after the captain's collection stamp lands
      // (migration 392), the same rule the ride_ratings RLS uses. Non-cash
      // completion is unchanged.
      bottomNavigationBar:
          rideAsync.value != null &&
              rideAsync.value!.status == RideStatus.completed &&
              (rideAsync.value!.paymentMethod != 'cash' ||
                  rideAsync.value!.cashCollectedAt != null)
          ? DriverRatingBar(
              rating: _rating,
              onRatingChanged: (r) => setState(() => _rating = r),
              controller: _commentController,
              onSubmit: () =>
                  _submitRating(context, ref, rideAsync.value!.driverId ?? ''),
            )
          : null,
    );
  }

  Future<void> _reportIncident(
    BuildContext context,
    WidgetRef ref,
    Ride ride,
  ) async {
    final l10n = AppLocalizations.of(context);
    final report = await showDeliveryIncidentDialog(context);
    if (report == null) return;
    try {
      await ref
          .read(deliveryRepositoryProvider)
          .reportIncident(ride.id, report.kind, note: report.note);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showTrackedSnackBar(SnackBar(content: Text(l10n.incidentReported)));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  void _showCancelDialog(BuildContext context, WidgetRef ref, Ride ride) {
    final l10n = AppLocalizations.of(context);
    // Goods already with the driver: the server refuses plain cancellation,
    // so the customer files an incident for support instead.
    if (ride.status == RideStatus.inTrip) {
      _reportIncident(context, ref, ride);
      return;
    }
    showDialog<void>(
      context: context,
      barrierColor: kGlassBarrierColor,
      builder: (ctx) => GlassDialog(
        genieAsset: GenieKind.error.path,
        title: Text(l10n.cancel),
        content: Text(l10n.confirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.no),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await ref
                    .read(deliveryRepositoryProvider)
                    .cancelDelivery(ride.id);
                if (context.mounted) context.pop();
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showTrackedSnackBar(
                    SnackBar(content: Text(appErrorText(context, e))),
                  );
                }
              }
            },
            child: Text(l10n.yes),
          ),
        ],
      ),
    );
  }

  Future<void> _submitRating(
    BuildContext context,
    WidgetRef ref,
    String driverId,
  ) async {
    if (_rating == 0) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(deliveryRepositoryProvider)
          .rateDelivery(
            widget.deliveryId,
            driverId,
            _rating,
            comment: _commentController.text.isEmpty
                ? null
                : _commentController.text,
          );
      messenger.showTrackedSnackBar(SnackBar(content: Text(l10n.success)));
    } catch (e) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(appErrorMessage(l10n, e))),
      );
    }
  }
}

class _LoadTimeoutState extends StatelessWidget {
  const _LoadTimeoutState({required this.onRetry, this.message});
  final VoidCallback onRetry;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.location_off_rounded, size: 48),
            const SizedBox(height: 12),
            Text(
              message ?? l10n.trackingLoadTimeout,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: Text(l10n.retryNow)),
          ],
        ),
      ),
    );
  }
}

class _TrackingBody extends ConsumerWidget {
  const _TrackingBody({required this.ride, required this.deliveryId});
  final Ride ride;
  final String deliveryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final delivery = ref.watch(deliveryOrderByIdProvider(deliveryId)).value;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        AnimatedFadeIn(child: _MapSection(ride: ride)),
        if (ride.status == RideStatus.completed)
          DeliveryProofCard(rideId: ride.id),
        if (ride.driverId != null && !ride.status.isTerminal) ...[
          if (ride.status != RideStatus.inTrip &&
              delivery != null &&
              delivery.merchantId == null)
            DeliveryHandoffButton(rideId: ride.id, pickup: true),
          DeliveryHandoffButton(rideId: ride.id, pickup: false),
        ],
        const SizedBox(height: 16),
        if (ride.driverId != null)
          AnimatedFadeIn(
            delay: const Duration(milliseconds: 50),
            child: _DriverInfoCard(ride: ride),
          ),
        const SizedBox(height: 16),
        AnimatedFadeIn(
          delay: const Duration(milliseconds: 150),
          child: _StatusTimeline(status: ride.status, ride: ride),
        ),
        if (ride.status == RideStatus.searching) ...[
          const SizedBox(height: 16),
          AnimatedFadeIn(
            delay: const Duration(milliseconds: 170),
            child: _RescueDispatchCard(rideId: ride.id),
          ),
        ],
        const SizedBox(height: 16),
        if (ride.estimatedMinutes != null)
          AnimatedFadeIn(
            delay: const Duration(milliseconds: 150),
            child: _EtaCard(estimatedMinutes: ride.estimatedMinutes!),
          ),
        const SizedBox(height: 16),
        AnimatedFadeIn(
          delay: const Duration(milliseconds: 200),
          child: _ReceiptCard(ride: ride),
        ),
      ],
    );
  }
}

class _MapSection extends StatelessWidget {
  const _MapSection({required this.ride});
  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final pickup = LatLng(ride.pickupLatitude, ride.pickupLongitude);
    final dropoff = LatLng(ride.dropoffLatitude, ride.dropoffLongitude);
    final driver = ride.driverLatitude != null && ride.driverLongitude != null
        ? LatLng(ride.driverLatitude!, ride.driverLongitude!)
        : null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: RideMap(
        pickup: pickup,
        dropoff: dropoff,
        driver: driver,
        height: 300,
      ),
    );
  }
}

class _DriverInfoCard extends StatelessWidget {
  const _DriverInfoCard({required this.ride});
  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundImage: ride.driverPhoto != null
                  ? NetworkImage(ride.driverPhoto!)
                  : null,
              onBackgroundImageError: ride.driverPhoto != null
                  ? (_, _) {}
                  : null,
              child: ride.driverPhoto == null
                  ? const Icon(Icons.person_rounded)
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ride.driverName ?? l10n.notSet,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      ride.vehicleType,
                      ride.vehicleColor,
                      ride.vehiclePlate,
                    ].where((e) => e != null && e.isNotEmpty).join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (ride.driverPhone != null)
              IconButton(
                tooltip: AppLocalizations.of(context).callDriver,
                icon: const Icon(Icons.phone_rounded),
                onPressed: () =>
                    unawaited(_callDriver(context, ride.driverPhone!)),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _callDriver(BuildContext context, String phone) async {
    final uri = Uri.parse('tel:$phone');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }
}

class _RescueDispatchCard extends ConsumerStatefulWidget {
  const _RescueDispatchCard({required this.rideId});
  final String rideId;

  @override
  ConsumerState<_RescueDispatchCard> createState() =>
      _RescueDispatchCardState();
}

class _RescueDispatchCardState extends ConsumerState<_RescueDispatchCard> {
  bool _busy = false;

  Future<void> _retryDispatch() async {
    setState(() => _busy = true);
    try {
      await ref
          .read(deliveryRepositoryProvider)
          .dispatchDelivery(widget.rideId);
      if (!mounted) return;
      context.showAppSnackBar(AppLocalizations.of(context).driverSearchRetried);
    } catch (e) {
      if (!mounted) return;
      context.showAppSnackBar(appErrorText(context, e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Card(
      // Card defaults to 1dp and surface tint; its fill and hairline carry the edge.
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.sensors_rounded,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                l10n.dispatchStuckMessage,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _busy ? null : _retryDispatch,
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.retryNow),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusTimeline extends StatelessWidget {
  const _StatusTimeline({required this.status, required this.ride});
  final RideStatus status;
  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final steps = [
      (RideStatus.searching, l10n.searchingForDriver, Icons.search_rounded),
      (RideStatus.matched, l10n.driverFound, Icons.person_add_rounded),
      (RideStatus.arrived, l10n.driverArrived, Icons.location_on_rounded),
      (RideStatus.inTrip, l10n.driverOnTheWay, Icons.delivery_dining_rounded),
      (RideStatus.completed, l10n.delivered, Icons.check_circle_rounded),
    ];

    final currentIndex = steps.indexWhere((s) => s.$1 == status);
    final activeIndex = currentIndex >= 0 ? currentIndex : 0;

    final card = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.orderTracking,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            for (int i = 0; i < steps.length; i++) ...[
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i <= activeIndex
                          ? theme.colorScheme.primary
                          : theme.colorScheme.surfaceContainerHighest,
                    ),
                    child: Icon(
                      steps[i].$3,
                      size: 16,
                      color: i <= activeIndex
                          ? theme.colorScheme.onPrimary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      steps[i].$2,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: i <= activeIndex
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight: i == activeIndex
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
              if (i < steps.length - 1)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 15),
                  child: Container(
                    width: 2,
                    height: 20,
                    color: i < activeIndex
                        ? theme.colorScheme.primary
                        : theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
    // Overlay in the empty corner of the title row: the card keeps its size.
    return Stack(
      children: [
        card,
        PositionedDirectional(
          top: 6,
          end: 12,
          child: IgnorePointer(
            child: GenieArt(
              kind: switch (status) {
                RideStatus.searching => GenieKind.trackSearching,
                RideStatus.matched => GenieKind.trackFound,
                RideStatus.arrived => GenieKind.trackArrived,
                RideStatus.inTrip => GenieKind.trackOnway,
                RideStatus.completed => GenieKind.trackDelivered,
                RideStatus.cancelled => GenieKind.scooter,
              },
              size: 44,
            ),
          ),
        ),
      ],
    );
  }
}

class _EtaCard extends StatelessWidget {
  const _EtaCard({required this.estimatedMinutes});
  final int estimatedMinutes;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              Icons.timer_outlined,
              color: theme.colorScheme.primary,
              size: 32,
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.deliveryTime,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    '$estimatedMinutes ${l10n.minutesShort}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.ride});
  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.orderSummary,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            _ReceiptRow(
              label: l10n.deliveryFee,
              value: l10n.amountWithCurrency(
                (ride.baseFare ?? 0).toStringAsFixed(2),
                _localizedCurrency(l10n, ride.currency),
              ),
            ),
            if (ride.discountAmount > 0)
              _ReceiptRow(
                label: l10n.offers,
                value:
                    '-${l10n.amountWithCurrency(ride.discountAmount.toStringAsFixed(2), _localizedCurrency(l10n, ride.currency))}',
              ),
            const Divider(),
            _ReceiptRow(
              label: l10n.subtotal,
              value: l10n.amountWithCurrency(
                (ride.fare ?? 0).toStringAsFixed(2),
                _localizedCurrency(l10n, ride.currency),
              ),
              bold: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({
    required this.label,
    required this.value,
    this.bold = false,
  });
  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      // Money stays fully readable: the label wraps, the amount scales
      // down on its own bounded slot instead of ellipsizing.
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 2,
            child: ReadableFitText(
              value,
              atomic: true,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _localizedCurrency(AppLocalizations l10n, String code) =>
    code == 'EGP' ? l10n.egp : code;
