import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/escalation/presentation/escalation_providers.dart';
import 'package:delwaqty/features/admin/escalation/domain/entities/escalation_event.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_glass_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class AdminEscalationsPage extends ConsumerStatefulWidget {
  const AdminEscalationsPage({super.key});

  @override
  ConsumerState<AdminEscalationsPage> createState() =>
      _AdminEscalationsPageState();
}

class _AdminEscalationsPageState extends ConsumerState<AdminEscalationsPage> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final eventsAsync = ref.watch(escalationEventsProvider);

    return Scaffold(
      appBar: adminGlassAppBar(context, title: l10n.escalationQueueTitle),
      body: eventsAsync.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => PremiumEmptyState(
          art: GenieKind.error,
          icon: Icons.error_outline,
          title: l10n.error,
          message: appErrorText(context, e),
        ),
        data: (events) {
          if (events.isEmpty) {
            return PremiumEmptyState(
              art: GenieKind.escalations,
              icon: Icons.trending_up_rounded,
              title: l10n.escalationPending,
              message: l10n.noEscalationsDescription,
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
                          Icons.trending_up_rounded,
                          color: AppColors.brandPurple,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.d12),
                      Expanded(
                        child: Text(
                          l10n.escalationPending,
                          style: AppTextStyles.titleSmall.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      AdminStatusChip(
                        label: '${events.length}',
                        color: AppColors.warningLight,
                        icon: Icons.priority_high_rounded,
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  itemCount: events.length,
                  itemBuilder: (context, index) {
                    final event = events[index];
                    return _EscalationTile(event: event, l10n: l10n);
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

class _EscalationTile extends StatelessWidget {
  const _EscalationTile({required this.event, required this.l10n});
  final EscalationEvent event;
  final AppLocalizations l10n;

  String _scopeLabel(String? scope, AppLocalizations l10n) {
    switch (scope) {
      case 'unassigned':
        return l10n.escalationUnassigned;
      case 'scoped':
        return l10n.escalationScoped;
      case 'global':
        return l10n.escalationGlobal;
      case 'owner':
        return l10n.escalationOwnerQueue;
      default:
        return scope ?? '';
    }
  }

  String _entityTypeLabel(String type, AppLocalizations l10n) {
    switch (type) {
      case 'complaint':
        return l10n.complaint;
      default:
        return type;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedFadeIn(
        child: GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.d8),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.15),
                      borderRadius: AppSpacing.borderRadiusMd,
                    ),
                    child: Icon(
                      Icons.swap_vert_circle_rounded,
                      color: cs.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.d12),
                  Expanded(
                    child: Text(
                      '${_entityTypeLabel(event.entityType, l10n)} · ${event.createdAt.toLocal()}',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.d8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  AdminStatusChip(
                    label: _scopeLabel(event.previousScope, l10n),
                    color: AppColors.textMuted,
                  ),
                  const Icon(Icons.arrow_forward_rounded, size: 14),
                  AdminStatusChip(
                    label: _scopeLabel(event.newScope, l10n),
                    color: AppColors.brandPurple,
                    icon: Icons.trending_up_rounded,
                  ),
                ],
              ),
              if (event.reason.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.d8),
                Text(
                  event.reason,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
