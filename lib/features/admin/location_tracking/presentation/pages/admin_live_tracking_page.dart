import 'dart:async';

import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/location_tracking/presentation/location_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_glass_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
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
      appBar: adminGlassAppBar(
        context,
        title: l10n.liveTracking,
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
                child: GlassCard(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.d8),
                        decoration: BoxDecoration(
                          color: AppColors.brandPurple.withValues(alpha: 0.12),
                          borderRadius: AppSpacing.borderRadiusMd,
                        ),
                        child: const Icon(
                          Icons.local_shipping_rounded,
                          color: AppColors.brandPurple,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.d12),
                      Expanded(
                        child: Text(
                          '${drivers.length} ${l10n.activeDrivers}',
                          style: AppTextStyles.titleSmall.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      AdminStatusChip(
                        label: l10n.activeDriversList,
                        color: AppColors.successLight,
                        icon: Icons.circle,
                      ),
                    ],
                  ),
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
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(AppSpacing.d8),
                                decoration: BoxDecoration(
                                  color: cs.primary.withValues(alpha: 0.15),
                                  borderRadius: AppSpacing.borderRadiusMd,
                                ),
                                child: const Icon(Icons.local_shipping_rounded),
                              ),
                              const SizedBox(width: AppSpacing.d12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      d.userId.length > 8
                                          ? d.userId.substring(0, 8)
                                          : d.userId,
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${d.latitude.toStringAsFixed(4)}, ${d.longitude.toStringAsFixed(4)}'
                                      ' · ${_lastSeen(d.recordedAt)}',
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.d8),
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  if (d.speed != null)
                                    AdminStatusChip(
                                      label:
                                          '${d.speed!.toStringAsFixed(1)} km/h',
                                      color: AppColors.brandPurple,
                                    ),
                                  if (d.speed != null && d.heading != null)
                                    const SizedBox(height: 4),
                                  if (d.heading != null)
                                    AdminStatusChip(
                                      label:
                                          '${d.heading!.toStringAsFixed(0)}°',
                                      color: AppColors.textMuted,
                                    ),
                                ],
                              ),
                            ],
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
