import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/delivery_order.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/ride_offer.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/driver_stats.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/driver/domain/entities/driver_profile.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class DriverDeliveryHubPage extends ConsumerWidget {
  const DriverDeliveryHubPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authStateProvider);
    final userId = authState is AuthAuthenticated ? authState.user.id : null;

    if (userId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.delivery)),
        body: Center(child: Text(l10n.pleaseLogIn)),
      );
    }

    final profileAsync = ref.watch(driverProfileProvider(userId));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.delivery)),
      body: profileAsync.when(
        loading: () => ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + kFloatingNavClearance + MediaQuery.paddingOf(context).bottom,
          ),
          children: const [
            ShimmerCard(height: 100),
            SizedBox(height: 12),
            ShimmerCard(height: 100),
            SizedBox(height: 12),
            ShimmerCard(height: 100),
          ],
        ),
        error: (e, _) => ErrorState(
          art: GenieKind.error,
          message: appErrorText(context, e),
          retryLabel: AppLocalizations.of(context).errorRetryCta,
          onRetry: () => ref.invalidate(driverProfileProvider(userId)),
        ),
        data: (profile) {
          if (profile == null || profile.vehicleType == null) {
            return _RegisterPrompt(userId: userId);
          }
          return _DeliveryHubBody(profile: profile);
        },
      ),
    );
  }
}

class _RegisterPrompt extends StatelessWidget {
  const _RegisterPrompt({required this.userId});
  final String userId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const GenieArt(kind: GenieKind.captainHub, size: 80, artSize: 104),
            const SizedBox(height: 16),
            Text(
              l10n.becomeADriver,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(l10n.joinFleetSubtitle, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => context.push('/driver/onboarding/$userId'),
              icon: const Icon(Icons.app_registration_rounded),
              label: Text(l10n.registerNow),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeliveryHubBody extends ConsumerStatefulWidget {
  const _DeliveryHubBody({required this.profile});
  final DriverProfile profile;

  @override
  ConsumerState<_DeliveryHubBody> createState() => _DeliveryHubBodyState();
}

/// Serializes the offer flow: while one run (sheet plus the accept/reject
/// call) is in flight, later runs are skipped, so a second offer arriving
/// from the stream never races the accept of the first.
class OfferFlowGate {
  bool _busy = false;

  bool get isBusy => _busy;

  /// Runs [action] unless a previous run is still in flight; returns null
  /// when skipped. The gate always releases, including on error.
  Future<T?> run<T>(Future<T> Function() action) async {
    if (_busy) return null;
    _busy = true;
    try {
      return await action();
    } finally {
      _busy = false;
    }
  }
}

class _DeliveryHubBodyState extends ConsumerState<_DeliveryHubBody> {
  final OfferFlowGate _offerGate = OfferFlowGate();
  // Ride ids whose offer flow already ran this session; the drain skips
  // them so a rejected or timed-out offer still in the stream is not
  // shown again.
  final Set<String> _handledOfferRideIds = <String>{};
  String? _pushedDeliveryId;

  String get _driverId => widget.profile.id;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final onlineState = ref.watch(driverOnlineProvider(_driverId));
    final online = onlineState.value ?? false;

    ref.listen<AsyncValue<DeliveryOrder?>>(activeDeliveryProvider(_driverId), (
      prev,
      next,
    ) {
      final order = next.value;
      if (order != null &&
          order.status != 'completed' &&
          order.status != 'cancelled') {
        // Batch 17 #5: don't stack a second detail page for the same order
        // when the stream re-emits while it is already open.
        if (_pushedDeliveryId == order.id) return;
        _pushedDeliveryId = order.id;
        context.push('/driver/delivery/${order.id}').then((_) {
          if (_pushedDeliveryId == order.id) _pushedDeliveryId = null;
        });
      }
    });

    // Batch 17 #2: a failed presence renewal flips the driver offline inside
    // DriverOnlineNotifier. Surface it instead of the toggle silently going
    // dark (was reported as "offer expiry sets driver offline").
    ref.listen<AsyncValue<bool>>(driverOnlineProvider(_driverId), (prev, next) {
      final wasOnline = prev?.value ?? false;
      if (wasOnline && next.hasError) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.wentOfflineLocation)),
        );
      }
    });

    if (online) {
      ref.listen<AsyncValue<List<RideOffer>>>(
        deliveryOffersProvider(_driverId),
        (prev, next) {
          final offers = next.value ?? const [];
          if (offers.isNotEmpty && !_offerGate.isBusy) {
            unawaited(_offerGate.run(() => _presentOffer(offers.first)));
          }
        },
      );
    }

    final statsAsync = ref.watch(driverStatsProvider(_driverId));
    final activeDeliveryAsync = ref.watch(activeDeliveryProvider(_driverId));
    final readinessAsync = ref.watch(
      driverDispatchReadinessProvider(_driverId),
    );

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(driverStatsProvider(_driverId));
        ref.invalidate(activeDeliveryProvider(_driverId));
        ref.invalidate(driverCapabilitiesProvider(_driverId));
        ref.invalidate(driverDispatchReadinessProvider(_driverId));
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + kFloatingNavClearance + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          AnimatedFadeIn(
            child: _OnlineCard(
              online: online,
              loading: onlineState.isLoading,
              onToggle: () =>
                  ref.read(driverOnlineProvider(_driverId).notifier).toggle(),
            ),
          ),
          const SizedBox(height: 16),
          readinessAsync.when(
            data: (readiness) {
              if (!online || readiness.eligible) {
                return const SizedBox.shrink();
              }
              return Column(
                children: [
                  AnimatedFadeIn(
                    delay: const Duration(milliseconds: 25),
                    child: _ReadinessCard(
                      readiness: readiness,
                      onGoOnline: _goOnline,
                      onOpenSettings: () =>
                          _showCapabilitiesSheet(context, ref),
                      onAddVehicle: () => context.push('/driver/vehicles'),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              );
            },
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
          ),
          activeDeliveryAsync.when(
            loading: () => const SizedBox.shrink(),
            error: (e, _) => _HubErrorCard(
              message: appErrorText(context, e),
              onRetry: () => ref.invalidate(activeDeliveryProvider(_driverId)),
            ),
            data: (order) {
              if (order == null ||
                  order.status == 'completed' ||
                  order.status == 'cancelled') {
                return const SizedBox.shrink();
              }
              return AnimatedFadeIn(
                delay: const Duration(milliseconds: 50),
                child: _ActiveDeliveryCard(order: order),
              );
            },
          ),
          const SizedBox(height: 16),
          // While offline the stats query is not refreshed; showing its
          // loading spinner above the offline card reads as a stuck load.
          if (online)
            statsAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (e, _) => _HubErrorCard(
                message: appErrorText(context, e),
                onRetry: () => ref.invalidate(driverStatsProvider(_driverId)),
              ),
              data: (stats) => AnimatedFadeIn(
                delay: const Duration(milliseconds: 100),
                child: _StatsRow(stats: stats),
              ),
            ),
          const SizedBox(height: 20),
          AnimatedFadeIn(
            delay: const Duration(milliseconds: 150),
            child: OutlinedButton.icon(
              onPressed: () => _showCapabilitiesSheet(context, ref),
              icon: const Icon(Icons.tune_rounded),
              label: Text(l10n.settings),
            ),
          ),
          const SizedBox(height: 32),
          if (online)
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 200),
              child: _RadarPulseWidget(paused: _offerGate.isBusy),
            )
          else
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 200),
              child: _OfflineHubHint(
                onGoOnline: () =>
                    ref.read(driverOnlineProvider(_driverId).notifier).toggle(),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _presentOffer(RideOffer offer) async {
    unawaited(HapticFeedback.mediumImpact());
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      // The hub lives in a retained indexed-stack branch; without the root
      // navigator an offer arriving while another tab is visible would land
      // on the hidden branch and never be seen (#49).
      useRootNavigator: true,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      builder: (_) => _DeliveryOfferSheet(offer: offer),
    );
    if (!mounted) return;
    if (accepted == true) {
      try {
        await ref
            .read(deliveryRepositoryProvider)
            .acceptDeliveryRequest(offer.rideId, offer.driverId);
        if (mounted) {
          unawaited(context.push('/driver/delivery/${offer.rideId}'));
        }
      } catch (e) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
      }
    } else if (accepted == false) {
      try {
        await ref
            .read(deliveryRepositoryProvider)
            .rejectDeliveryRequest(offer.rideId, offer.driverId);
      } catch (e) {
        debugPrint('Failed to reject delivery request: $e');
        // A reject that never lands leaves the offer open server-side;
        // tell the driver instead of failing silently.
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
      }
    } else {
      // Batch 17 #2: the countdown expired (non-dismissible sheet pops null).
      // Tell the driver instead of silently returning to the radar.
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.offerTimedOut)),
      );
    }
    _handledOfferRideIds.add(offer.rideId);
    // The offers stream does not re-emit while the gate is busy, so an
    // offer that arrived during this flow would never be shown. Once the
    // flow ends, present the first pending offer this session has not
    // handled yet. Skipped when the offer was accepted: the driver is on
    // the way to the active delivery. Deferred one turn so the gate has
    // released (its run is what we are inside).
    if (accepted == true) return;
    final pending =
        ref.read(deliveryOffersProvider(_driverId)).value ??
        const <RideOffer>[];
    final next = pending
        .where((o) => !_handledOfferRideIds.contains(o.rideId))
        .firstOrNull;
    if (next != null) {
      unawaited(
        Future(() {
          if (!mounted) return;
          unawaited(_offerGate.run(() => _presentOffer(next)));
        }),
      );
    }
  }

  void _toggleOnline() =>
      ref.read(driverOnlineProvider(_driverId).notifier).toggle();

  void _goOnline() =>
      ref.read(driverOnlineProvider(_driverId).notifier).goOnline();

  void _showCapabilitiesSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _CapabilitiesBottomSheet(driverId: _driverId),
    );
  }
}

class _RadarPulseWidget extends StatefulWidget {
  const _RadarPulseWidget({this.paused = false});

  /// Motion standard: the radar stops while an offer sheet is up.
  final bool paused;

  @override
  State<_RadarPulseWidget> createState() => _RadarPulseWidgetState();
}

class _RadarPulseWidgetState extends State<_RadarPulseWidget> {
  bool _expanded = false;
  Timer? _pulseTimer;

  @override
  void initState() {
    super.initState();
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 1100), (_) {
      if (mounted && !widget.paused) {
        setState(() => _expanded = !_expanded);
      }
    });
  }

  @override
  void dispose() {
    _pulseTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Center(
      child: Column(
        children: [
          SizedBox(
            width: 110,
            height: 110,
            child: Stack(
              alignment: Alignment.center,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 56, end: _expanded ? 104 : 64),
                  duration: const Duration(milliseconds: 1000),
                  curve: Curves.easeInOut,
                  builder: (context, size, _) {
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 1000),
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.successLight.withValues(
                          alpha: _expanded ? 0.10 : 0.24,
                        ),
                        border: Border.all(
                          color: AppColors.successLight.withValues(
                            alpha: _expanded ? 0.25 : 0.55,
                          ),
                          width: 2,
                        ),
                      ),
                    );
                  },
                ),
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.successLight.withValues(alpha: 0.18),
                  ),
                  child: const Icon(
                    Icons.wifi_tethering_rounded,
                    size: 30,
                    color: AppColors.successLight,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.radarSearchingForOrders,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.waitingForRides,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _OnlineCard extends StatelessWidget {
  const _OnlineCard({
    required this.online,
    required this.loading,
    required this.onToggle,
  });

  final bool online;
  final bool loading;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final card = Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: online
              ? [AppColors.successLight, AppColors.successLight]
              : [
                  theme.colorScheme.surfaceContainerHighest,
                  theme.colorScheme.surfaceContainerHigh,
                ],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Padding(
              // Keep the label clear of the genie overlay.
              padding: const EdgeInsetsDirectional.only(end: 64),
              child: Text(
                online ? l10n.online : l10n.offline,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: online
                      ? theme.colorScheme.onPrimary
                      : theme.colorScheme.onSurface,
                ),
              ),
            ),
          ),
          if (loading)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Switch(value: online, onChanged: (_) => onToggle()),
        ],
      ),
    );
    // Overlay between the label and the switch: the card keeps its size.
    return Stack(
      children: [
        card,
        PositionedDirectional(
          top: 8,
          bottom: 8,
          end: 84,
          child: IgnorePointer(
            child: GenieArt(
              kind: online ? GenieKind.captainOnline : GenieKind.captainOffline,
              size: 56,
            ),
          ),
        ),
      ],
    );
  }
}

class _ActiveDeliveryCard extends StatelessWidget {
  const _ActiveDeliveryCard({required this.order});
  final DeliveryOrder order;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/driver/delivery/${order.id}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.delivery_dining_rounded,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.serviceType,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      order.itemsSummary ?? order.dropoffAddress,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.stats});
  final dynamic stats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: _MiniStat(
            label: l10n.todayRides,
            value: '${stats.todayRides}',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _MiniStat(
            label: l10n.todayEarnings,
            value: l10n.amountWithCurrency(
              stats.todayEarnings.toStringAsFixed(0),
              l10n.currencySymbol,
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeliveryOfferSheet extends StatefulWidget {
  const _DeliveryOfferSheet({required this.offer});
  final RideOffer offer;

  @override
  State<_DeliveryOfferSheet> createState() => _DeliveryOfferSheetState();
}

class _DeliveryOfferSheetState extends State<_DeliveryOfferSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _timerController;
  late final Duration _total;

  @override
  void initState() {
    super.initState();
    _total = widget.offer.remaining;
    _timerController = AnimationController(vsync: this, duration: _total)
      ..addStatusListener((status) {
        // Timeout: same auto-decline semantics as the old dialog pop().
        if (status == AnimationStatus.completed && mounted) {
          Navigator.of(context).pop();
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _timerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final offer = widget.offer;
    final fareText = l10n.amountWithCurrency(
      offer.fare.toStringAsFixed(0),
      offer.currency,
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    fareText,
                    style: AppTextStyles.priceHero.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
                AnimatedBuilder(
                  animation: _timerController,
                  builder: (context, _) {
                    final secondsLeft =
                        (_total.inMilliseconds * (1 - _timerController.value))
                            .ceil() ~/
                        1000;
                    final warn = secondsLeft < 10;
                    final ringColor = warn
                        ? AppColors.warningLight
                        : cs.primary;
                    return SizedBox(
                      width: 56,
                      height: 56,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: 1 - _timerController.value,
                            strokeWidth: 4,
                            color: ringColor,
                            backgroundColor: cs.surfaceContainerHighest,
                          ),
                          Text(
                            '$secondsLeft',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: ringColor,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            _OfferRouteRow(
              dotColor: AppColors.successLight,
              label: l10n.pickupLabel,
              address: offerAddressText(
                offer.pickupAddress,
                l10n.offerAddressAfterAccept,
              ),
              meta:
                  l10n.kmAway(offer.pickupDistanceKm.toStringAsFixed(1)) +
                  ' · ' +
                  l10n.minutesAway('${offer.etaMinutes}'),
            ),
            const SizedBox(height: 12),
            _OfferRouteRow(
              dotColor: AppColors.warningLight,
              label: l10n.dropoffLabel,
              address: offerAddressText(
                offer.dropoffAddress,
                l10n.offerAddressAfterAccept,
              ),
              meta: l10n.kmAway(offer.distanceKm.toStringAsFixed(1)),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 56,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.successLight,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(
                  l10n.acceptRideWithFare(fareText),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.decline),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfferRouteRow extends StatelessWidget {
  const _OfferRouteRow({
    required this.dotColor,
    required this.label,
    required this.address,
    required this.meta,
  });

  final Color dotColor;
  final String label;
  final String address;
  final String meta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              Text(
                address,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                meta,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CapabilitiesBottomSheet extends ConsumerStatefulWidget {
  const _CapabilitiesBottomSheet({required this.driverId});
  final String driverId;

  @override
  ConsumerState<_CapabilitiesBottomSheet> createState() =>
      _CapabilitiesBottomSheetState();
}

class _CapabilitiesBottomSheetState
    extends ConsumerState<_CapabilitiesBottomSheet> {
  static const _serviceTypes = [
    ('food_delivery', Icons.restaurant_rounded),
    ('grocery_delivery', Icons.shopping_cart_rounded),
    ('marketplace_delivery', Icons.store_rounded),
    ('courier', Icons.local_shipping_rounded),
    ('package_delivery', Icons.inventory_2_rounded),
    ('document_delivery', Icons.description_rounded),
    ('flower_delivery', Icons.local_florist_rounded),
    ('retail_delivery', Icons.shopping_bag_rounded),
  ];

  String _serviceTypeLabel(AppLocalizations l10n, String type) {
    switch (type) {
      case 'food_delivery':
        return l10n.food;
      case 'grocery_delivery':
        return l10n.grocery;
      case 'marketplace_delivery':
        return l10n.shopping;
      case 'courier':
        return l10n.delivery;
      case 'package_delivery':
        return l10n.package;
      case 'document_delivery':
        return l10n.documents;
      case 'flower_delivery':
        return l10n.flowers;
      case 'retail_delivery':
        return l10n.storefront;
      default:
        return l10n.delivery;
    }
  }

  late Set<String> _selectedTypes;
  late bool _acceptsDeliveries;
  late double _maxDistance;
  late double _maxWeight;

  @override
  void initState() {
    super.initState();
    final cap = ref.read(driverCapabilitiesProvider(widget.driverId)).value;
    _selectedTypes = Set<String>.from(cap?.serviceTypes ?? const ['ride']);
    _acceptsDeliveries = cap?.acceptsDeliveries ?? false;
    _maxDistance = cap?.maxDeliveryDistanceKm ?? 15;
    _maxWeight = cap?.maxWeightKg ?? 20;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.settings,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 20),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.online),
              subtitle: Text(
                _acceptsDeliveries ? l10n.youAreOnline : l10n.youAreOffline,
              ),
              value: _acceptsDeliveries,
              onChanged: (v) => setState(() => _acceptsDeliveries = v),
            ),
            const Divider(),
            Text(
              l10n.delivery,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _serviceTypes.map((entry) {
                final (type, icon) = entry;
                final selected = _selectedTypes.contains(type);
                return FilterChip(
                  selected: selected,
                  avatar: Icon(icon, size: 18),
                  label: Text(_serviceTypeLabel(l10n, type)),
                  onSelected: (v) {
                    setState(() {
                      if (v) {
                        _selectedTypes.add(type);
                      } else {
                        _selectedTypes.remove(type);
                      }
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text(
              '${l10n.deliveryAddress} (${_maxDistance.toStringAsFixed(0)} ${l10n.kmUnit})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Slider(
              value: _maxDistance,
              min: 1,
              max: 50,
              divisions: 49,
              label: '${_maxDistance.toStringAsFixed(0)} ${l10n.kmUnit}',
              onChanged: (v) => setState(() => _maxDistance = v),
            ),
            Text(
              '${l10n.orderSummary} (${_maxWeight.toStringAsFixed(0)} ${l10n.kgUnit})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Slider(
              value: _maxWeight,
              min: 1,
              max: 50,
              divisions: 49,
              label: '${_maxWeight.toStringAsFixed(0)} ${l10n.kgUnit}',
              onChanged: (v) => setState(() => _maxWeight = v),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: _save, child: Text(l10n.save)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(deliveryRepositoryProvider)
          .updateDriverCapabilities(
            widget.driverId,
            serviceTypes: _selectedTypes.toList(),
            acceptsDeliveries: _acceptsDeliveries,
            maxDistance: _maxDistance,
            maxWeight: _maxWeight,
          );
      ref.invalidate(driverCapabilitiesProvider(widget.driverId));
      ref.invalidate(driverDispatchReadinessProvider(widget.driverId));
      navigator.pop();
    } catch (e) {
      if (mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }
}

class _HubErrorCard extends StatelessWidget {
  const _HubErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(child: Text(message)),
            const SizedBox(width: 8),
            TextButton(onPressed: onRetry, child: Text(l10n.retry)),
          ],
        ),
      ),
    );
  }
}

/// 716: the captain looks "online and ready" while dispatch silently
/// skips him (accepts_deliveries off, no vehicle, unverified, no GPS).
/// Name the exact failing check and its fix action instead. Shown only
/// while online and not eligible; while offline the _OfflineHubHint owns
/// the message, and while eligible there is nothing to fix.
class _ReadinessCard extends StatelessWidget {
  const _ReadinessCard({
    required this.readiness,
    required this.onGoOnline,
    required this.onOpenSettings,
    required this.onAddVehicle,
  });

  final DriverDispatchReadiness readiness;
  final VoidCallback onGoOnline;
  final VoidCallback onOpenSettings;
  final VoidCallback onAddVehicle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final String message;
    final String? actionLabel;
    final VoidCallback? onAction;
    switch (readiness.firstBlocker) {
      case 'not_verified':
        message = l10n.accountNotVerified;
        actionLabel = null;
        onAction = null;
      case 'no_vehicle':
        message = l10n.noActiveVehicle;
        actionLabel = l10n.addVehicle;
        onAction = onAddVehicle;
      case 'deliveries_off':
        message = l10n.deliveriesOff;
        actionLabel = l10n.settings;
        onAction = onOpenSettings;
      case 'no_location':
        message = l10n.locationUnavailable;
        actionLabel = l10n.goOnline;
        onAction = onGoOnline;
      default:
        message = l10n.notReceivingOrders;
        actionLabel = null;
        onAction = null;
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            if (onAction != null && actionLabel != null) ...[
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: onAction,
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: Text(actionLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Fills the offline hub so it never reads as a blank page: explains the
/// state and gives the one action that matters (go online).
class _OfflineHubHint extends StatelessWidget {
  const _OfflineHubHint({required this.onGoOnline});

  final VoidCallback onGoOnline;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant
              .withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        children: [
          const GenieArt(kind: GenieKind.captainOffline, size: 40, artSize: 64),
          const SizedBox(height: 12),
          Text(
            l10n.offlineTapToGoOnline,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurface
                  .withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: onGoOnline,
            icon: const Icon(Icons.wifi_rounded, size: 18),
            label: Text(l10n.goOnline),
          ),
        ],
      ),
    );
  }
}

/// 581: before acceptance the server returns only the area of an address, and
/// an empty string when there is no separable area. Show the fallback label
/// instead of a blank line.
String offerAddressText(String address, String fallback) =>
    address.trim().isEmpty ? fallback : address;
