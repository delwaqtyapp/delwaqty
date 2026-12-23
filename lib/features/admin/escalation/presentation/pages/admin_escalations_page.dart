import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/admin/escalation/presentation/escalation_providers.dart';
import 'package:delwaqty/features/admin/escalation/domain/entities/escalation_event.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/_shared/admin_registered_value_labels.dart';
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
    final cs = Theme.of(context).colorScheme;
    final eventsAsync = ref.watch(escalationEventsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.escalationQueueTitle)),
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
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: events.length,
            itemBuilder: (context, index) {
              final event = events[index];
              return _EscalationTile(event: event, cs: cs, l10n: l10n);
            },
          );
        },
      ),
    );
  }
}

class _EscalationTile extends StatelessWidget {
  const _EscalationTile({
    required this.event,
    required this.cs,
    required this.l10n,
  });
  final EscalationEvent event;
  final ColorScheme cs;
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

  String _entityTypeLabel(String type, AppLocalizations l10n) =>
      AdminRegisteredValueLabels.label(
        AdminRegisteredValueLabels.escalationEntityTypes(l10n),
        type,
      );

  @override
  Widget build(BuildContext context) {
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
              child: Icon(Icons.swap_vert_circle_rounded, color: cs.primary),
            ),
            title: Text(
              '${_entityTypeLabel(event.entityType, l10n)}\u00A0· ${event.createdAt.toLocal()}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '${_scopeLabel(event.previousScope, l10n)} → '
              '${_scopeLabel(event.newScope, l10n)}\n${event.reason}',
            ),
          ),
        ),
      ),
    );
  }
}
