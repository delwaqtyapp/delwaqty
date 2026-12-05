import 'dart:async';

import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/admin/location_tracking/presentation/location_providers.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class AdminLiveTrackingPage extends ConsumerStatefulWidget {
  const AdminLiveTrackingPage({super.key});

  @override
  ConsumerState<AdminLiveTrackingPage> createState() =>
      _AdminLiveTrackingPageState();
}

class _AdminLiveTrackingPageState extends ConsumerState<AdminLiveTrackingPage> {
  // Live tracking used to be a one-shot load: the admin had to tap refresh
  // to see anything move (F2). Re-fetch every 30s while the page is open.
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) ref.invalidate(activeDriversLocationProvider);
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final driversAsync = ref.watch(activeDriversLocationProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.liveTracking),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(activeDriversLocationProvider),
          ),
        ],
      ),
      body: driversAsync.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => PremiumEmptyState(
          art: GenieKind.error,
          icon: Icons.error_outline,
          title: l10n.error,
          message: appErrorText(context, e),
        ),
        data: (drivers) {
          if (drivers.isEmpty) {
            return PremiumEmptyState(
              art: GenieKind.emptyAddresses,
              icon: Icons.map_outlined,
              title: l10n.noActiveDrivers,
              message: l10n.noActiveDriversDescription,
            );
          }

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: Text(
                  '${drivers.length} ${l10n.activeDrivers}',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  l10n.activeDriversList,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  itemCount: drivers.length,
                  itemBuilder: (context, index) {
                    final d = drivers[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AnimatedFadeIn(
                        child: GlassCard(
                          child: ListTile(
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: cs.primary.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.local_shipping_rounded),
                            ),
                            title: Text(
                              d.userId.length > 8
                                  ? d.userId.substring(0, 8)
                                  : d.userId,
                              maxLines: 1,
                            ),
                            subtitle: Text(
                              '${d.latitude.toStringAsFixed(4)}, ${d.longitude.toStringAsFixed(4)}'
                              ' · ${_lastSeen(d.recordedAt)}',
                            ),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                if (d.speed != null)
                                  Text(
                                    l10n.speedKmh(d.speed!.toStringAsFixed(1)),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                if (d.heading != null)
                                  Text(
                                    '${d.heading!.toStringAsFixed(0)}°',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

String _lastSeen(DateTime recordedAt) {
  final t = recordedAt.toLocal();
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}
