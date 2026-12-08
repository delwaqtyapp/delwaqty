import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/pharmacy_call.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/providers/pharmacy_providers.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/widgets/pharmacy_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';

/// The gap between two pharmacy cards, in both list states.
const SizedBox _gap = SizedBox(height: AppSpacing.d12);

/// Nearby pharmacies, nearest first. Each row carries the pharmacy's number
/// and calls it; there is no catalogue, no cart and no order on this screen by
/// design, because the pharmacy prices and dispenses at its own counter.
class PharmacyDirectoryPage extends ConsumerWidget {
  const PharmacyDirectoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final placement = ref.watch(pharmacyPlacementProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.pharmaciesTitle)),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(pharmaciesProvider);
        },
        child: placement.when(
          loading: () => ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.d16),
            itemCount: 4,
            separatorBuilder: (_, _) => _gap,
            itemBuilder: (_, _) => const ShimmerCard(height: 168),
          ),
          error: (_, _) => _ScrollableCenter(
            child: ErrorState(
              title: l10n.pharmaciesErrorTitle,
              message: l10n.errorLoading,
              onRetry: () => ref.invalidate(pharmaciesProvider),
            ),
          ),
          data: (placed) {
            if (placed.pharmacies.isEmpty) {
              return _ScrollableCenter(
                // No retry button: nothing the customer can do fills this
                // list, and an empty state that invites a retry which cannot
                // help is a false affordance. Pull-to-refresh stays available.
                child: AppEmptyState(
                  icon: Icons.local_pharmacy_outlined,
                  title: l10n.pharmaciesEmptyTitle,
                  message: l10n.pharmaciesEmptyMessage,
                ),
              );
            }
            return ListView.separated(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppSpacing.d16,
                AppSpacing.d8,
                AppSpacing.d16,
                AppSpacing.d24,
              ),
              itemCount: placed.pharmacies.length + 1,
              separatorBuilder: (_, _) => _gap,
              itemBuilder: (context, index) {
                if (index == 0) return _Intro(text: l10n.pharmaciesIntro);
                final pharmacy = placed.pharmacies[index - 1];
                return PharmacyCard(
                  pharmacy: pharmacy,
                  distanceKm: placed.distanceKm[pharmacy.id],
                  onOpen: () => context.push('/pharmacy/${pharmacy.id}'),
                  onCall: () => callPharmacy(context, pharmacy.phone),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTextStyles.bodySmall.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Keeps an empty or failed state pull-to-refreshable: a plain Center is not
/// a scrollable, so RefreshIndicator would have nothing to drag.
class _ScrollableCenter extends StatelessWidget {
  const _ScrollableCenter({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(child: child),
        ),
      ),
    );
  }
}
