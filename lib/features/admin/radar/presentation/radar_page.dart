import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/features/admin/radar/data/radar_api.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';

/// Owner-only problem radar: one light per signal, tap for the rows behind it.
/// The route is also guarded on the server: every radar RPC refuses non-owners.
class RadarPage extends ConsumerStatefulWidget {
  const RadarPage({super.key});

  @override
  ConsumerState<RadarPage> createState() => _RadarPageState();
}

class _RadarPageState extends ConsumerState<RadarPage> {
  Timer? _timer;
  RadarClass? _filter;

  @override
  void initState() {
    super.initState();
    // Auto refresh every 60 s while the screen is open.
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) ref.invalidate(radarOverviewProvider);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isOwner = ref.watch(adminIsOwnerProvider);
    // The owner check fails closed to false; this flag is what tells
    // "could not check" apart from "checked, not the owner" (#1583).
    final ownerCheckFailed = ref.watch(adminOwnerCheckFailedProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.problemRadarTitle),
        actions: [
          IconButton(
            tooltip: l10n.problemRadarRules,
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => context.push('/admin/radar/rules'),
          ),
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              // Refresh re-runs the owner check as well: when that check is
              // what failed, invalidating only the overview leaves the failed
              // state on screen with the button appearing to do nothing
              // (#1583). This is the half of #2226 that this change dropped.
              ref.invalidate(adminIsOwnerProvider);
              ref.invalidate(radarOverviewProvider);
            },
          ),
        ],
      ),
      body: isOwner.when(
        loading: () => const Center(child: AppLoaderCircular()),
        // The provider threw, which is a different failure from the owner
        // check answering false: the retry is what #2226 added and this keeps
        // it, because an error state with no action is a dead end even when the
        // message is the right one.
        error: (e, _) => AdminErrorState(
          message: appErrorText(context, e),
          onRetry: () => ref.invalidate(adminIsOwnerProvider),
        ),
        data: (owner) {
          if (owner) return _body(context, l10n);
          // A failed check is an error, not a permission verdict:
          // saying "owner only" here sends the owner hunting for a
          // permissions problem that does not exist.
          if (ownerCheckFailed) {
            return AdminErrorState(
              message: l10n.adminOwnerCheckFailed,
              onRetry: () => ref.invalidate(adminIsOwnerProvider),
            );
          }
          return AdminEmptyState(message: l10n.problemRadarOwnerOnly);
        },
      ),
    );
  }

  Widget _body(BuildContext context, AppLocalizations l10n) {
    final window = ref.watch(radarWindowProvider);
    final overview = ref.watch(radarOverviewProvider);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(radarOverviewProvider);
        await ref.read(radarOverviewProvider.future);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.d16,
          AppSpacing.d12,
          AppSpacing.d16,
          AppSpacing.d24,
        ),
        children: [
          Wrap(
            spacing: AppSpacing.d8,
            runSpacing: AppSpacing.d8,
            children: [
              for (final w in const [15, 60, 1440])
                ChoiceChip(
                  label: Text(switch (w) {
                    15 => l10n.problemRadarWindow15,
                    60 => l10n.problemRadarWindow60,
                    _ => l10n.problemRadarWindow1440,
                  }),
                  selected: window == w,
                  onSelected: (_) =>
                      ref.read(radarWindowProvider.notifier).state = w,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.d12),
          overview.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(AppSpacing.d32),
              child: Center(child: AppLoaderCircular()),
            ),
            error: (e, _) => PremiumCard(
              padding: const EdgeInsetsDirectional.all(AppSpacing.d16),
              child: AdminErrorState(
                message: appErrorText(context, e),
                onRetry: () => ref.invalidate(radarOverviewProvider),
              ),
            ),
            data: (data) => _overview(context, l10n, data),
          ),
        ],
      ),
    );
  }

  Widget _overview(
    BuildContext context,
    AppLocalizations l10n,
    RadarOverview data,
  ) {
    final shown = [
      for (final s in data.signals)
        if (_filter == null || s.radarClass == _filter) s,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _OverallCard(level: data.overall),
        const SizedBox(height: AppSpacing.d12),
        Wrap(
          spacing: AppSpacing.d8,
          runSpacing: AppSpacing.d8,
          children: [
            ChoiceChip(
              label: Text(l10n.problemRadarFilterAll),
              selected: _filter == null,
              onSelected: (_) => setState(() => _filter = null),
            ),
            for (final c in RadarClass.values)
              ChoiceChip(
                label: Text(radarClassLabel(l10n, c)),
                selected: _filter == c,
                onSelected: (_) => setState(() => _filter = c),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.d12),
        if (data.overall == RadarLevel.green && _filter == null)
          const SizedBox.shrink()
        else if (shown.isEmpty)
          AdminEmptyState(message: l10n.problemRadarAllClear),
        for (final s in shown) ...[
          _SignalCard(signal: s),
          const SizedBox(height: AppSpacing.d8),
        ],
      ],
    );
  }
}

class _OverallCard extends StatelessWidget {
  const _OverallCard({required this.level});
  final RadarLevel level;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final color = radarLevelColor(context, level);
    final text = switch (level) {
      RadarLevel.green => l10n.problemRadarOverallGreen,
      RadarLevel.amber => l10n.problemRadarOverallAmber,
      RadarLevel.red => l10n.problemRadarOverallRed,
    };
    return PremiumCard(
      pressAnimation: false,
      padding: const EdgeInsetsDirectional.all(AppSpacing.d16),
      borderColor: color.withValues(alpha: 0.5),
      child: Row(
        children: [
          if (level == RadarLevel.green)
            const GenieArt(
              kind: GenieKind.orderDelivered,
              size: 48,
              artSize: 72,
            )
          else
            Icon(radarLevelIcon(level), color: color, size: 40),
          const SizedBox(width: AppSpacing.d16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  level == RadarLevel.green ? l10n.problemRadarAllClear : text,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: AppSpacing.d4),
                RadarPill(
                  label: radarLevelLabel(l10n, level),
                  color: color,
                  icon: radarLevelIcon(level),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SignalCard extends StatelessWidget {
  const _SignalCard({required this.signal});
  final RadarSignal signal;

  String _fmt(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final color = radarLevelColor(context, signal.level);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final action = arabic ? signal.actionAr : signal.actionEn;
    final problem = signal.level != RadarLevel.green;
    final trend = signal.trend;
    return PremiumCard(
      padding: const EdgeInsetsDirectional.all(AppSpacing.d16),
      borderColor: color.withValues(alpha: problem ? 0.5 : 0.15),
      onTap: () => context.push('/admin/radar/${signal.key}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(radarLevelIcon(signal.level), color: color, size: 28),
              const SizedBox(width: AppSpacing.d12),
              Expanded(
                child: Text(
                  radarSignalName(l10n, signal.key),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.d8),
              Text(
                _fmt(signal.value),
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.d8),
          Wrap(
            spacing: AppSpacing.d8,
            runSpacing: AppSpacing.d4,
            children: [
              RadarPill(
                label: radarLevelLabel(l10n, signal.level),
                color: color,
                icon: radarLevelIcon(signal.level),
              ),
              RadarPill(
                label: radarClassLabel(l10n, signal.radarClass),
                color: theme.colorScheme.primary,
              ),
            ],
          ),
          if (trend != null && trend != 0) ...[
            const SizedBox(height: AppSpacing.d8),
            Text(
              l10n.problemRadarTrend(
                trend > 0 ? '+${_fmt(trend)}' : _fmt(trend),
              ),
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (problem) ...[
            const SizedBox(height: AppSpacing.d8),
            if (radarWhereLabel(l10n, signal.where) case final where?)
              Text(
                l10n.problemRadarWhere(where),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            if (action.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.d4),
              Text(
                '${l10n.problemRadarSuggested}: $action',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ],
        ],
      ),
    );
  }
}
