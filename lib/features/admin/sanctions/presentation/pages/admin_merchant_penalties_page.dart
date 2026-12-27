import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/features/admin/sanctions/data/merchant_penalties_admin_api.dart';
import 'package:delwaqty/features/admin/sanctions/domain/entities/admin_merchant_penalty.dart';
import 'package:delwaqty/features/admin/sanctions/presentation/merchant_penalty_admin_providers.dart';
import 'package:delwaqty/features/provider/financial/presentation/widgets/merchant_penalty_card.dart'
    show merchantPenaltyStateStyle;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

String _formatDateTime(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}

/// Admin review queue for merchant fines: objections (`disputed`) and
/// ack-timeout escalations (`escalated`), with the evidence the server
/// recorded and accept/reject decisions. The ack timeout itself is
/// adjustable here (`admin_set_penalty_ack_timeout`).
class AdminMerchantPenaltiesPage extends ConsumerStatefulWidget {
  const AdminMerchantPenaltiesPage({super.key});

  @override
  ConsumerState<AdminMerchantPenaltiesPage> createState() =>
      _AdminMerchantPenaltiesPageState();
}

class _AdminMerchantPenaltiesPageState
    extends ConsumerState<AdminMerchantPenaltiesPage> {
  /// null = all states; otherwise 'disputed' or 'escalated'.
  String? _stateFilter = 'disputed';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final penaltiesAsync = ref.watch(
      adminMerchantPenaltiesProvider(_stateFilter),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adminMerchantPenaltiesTitle),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(adminMerchantPenaltiesProvider);
              ref.invalidate(penaltyAckTimeoutHoursProvider);
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(adminMerchantPenaltiesProvider);
          ref.invalidate(penaltyAckTimeoutHoursProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            const _AckTimeoutCard(),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text(l10n.adminMpFilterDisputed),
                  selected: _stateFilter == 'disputed',
                  onSelected: (_) => setState(() => _stateFilter = 'disputed'),
                ),
                ChoiceChip(
                  label: Text(l10n.adminMpFilterEscalated),
                  selected: _stateFilter == 'escalated',
                  onSelected: (_) => setState(() => _stateFilter = 'escalated'),
                ),
                ChoiceChip(
                  label: Text(l10n.adminMpFilterAll),
                  selected: _stateFilter == null,
                  onSelected: (_) => setState(() => _stateFilter = null),
                ),
              ],
            ),
            const SizedBox(height: 12),
            penaltiesAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: AppLoaderCircular()),
              ),
              error: (e, _) => PremiumEmptyState(
                art: GenieKind.error,
                icon: Icons.error_outline,
                title: l10n.error,
                message: appErrorText(context, e),
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(adminMerchantPenaltiesProvider),
              ),
              data: (list) {
                if (list.isEmpty) {
                  return PremiumEmptyState(
                    art: GenieKind.adminReports,
                    icon: Icons.gavel_outlined,
                    title: l10n.adminMpEmpty,
                    message: l10n.adminMpEmptyHint,
                  );
                }
                return Column(
                  children: list
                      .map(
                        (p) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _AdminPenaltyCard(penalty: p),
                        ),
                      )
                      .toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AckTimeoutCard extends ConsumerStatefulWidget {
  const _AckTimeoutCard();

  @override
  ConsumerState<_AckTimeoutCard> createState() => _AckTimeoutCardState();
}

class _AckTimeoutCardState extends ConsumerState<_AckTimeoutCard> {
  final _controller = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final hours = int.tryParse(_controller.text.trim());
    if (hours == null || hours <= 0) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminMpAckTimeoutInvalid)),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final stored = await ref
          .read(merchantPenaltiesAdminApiProvider)
          .setAckTimeoutHours(hours);
      if (!mounted) return;
      if (stored != null) {
        ref.invalidate(penaltyAckTimeoutHoursProvider);
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.adminMpAckTimeoutSaved(stored))),
        );
      } else {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.adminMpAckTimeoutInvalid)),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminMpAckTimeoutInvalid)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final currentAsync = ref.watch(penaltyAckTimeoutHoursProvider);
    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.adminMpAckTimeoutLabel, style: AppTextStyles.titleSmall),
            const SizedBox(height: 4),
            currentAsync.when(
              loading: () => const AppLoaderCircular(),
              error: (e, _) => Text(
                appErrorText(context, e),
                style: AppTextStyles.bodySmall,
              ),
              data: (hours) => Text(
                hours == null
                    ? l10n.adminMpAckTimeoutUnknown
                    : l10n.adminMpAckTimeoutCurrent(hours),
                style: AppTextStyles.bodyMedium,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      hintText: l10n.adminMpAckTimeoutHint,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(l10n.adminMpAckTimeoutSave),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The escalation snapshot as labeled decision rows. Known keys get the
/// admin's language; the notification log is summarized as its events;
/// an unknown key still renders under its own name rather than hiding
/// evidence the server froze.
List<(String, String)> _evidenceRows(
  AppLocalizations l10n,
  Map<String, dynamic> evidence,
  String currency,
) {
  String money(Object? v) => v is num
      ? l10n.amountWithCurrency(
          groupThousands(formatMoney(v, currency: currency)),
          currency,
        )
      : '$v';
  String time(Object? v) {
    final parsed = v is String ? DateTime.tryParse(v)?.toLocal() : null;
    return parsed == null ? '$v' : _formatDateTime(parsed);
  }

  final rows = <(String, String)>[];
  final orderId = evidence['order_id'];
  if (orderId is String && orderId.length >= 6) {
    rows.add((
      l10n.adminMpEvidenceOrder,
      orderId.substring(orderId.length - 6),
    ));
  }
  if (evidence['amount'] != null) {
    rows.add((l10n.adminMpEvidenceAmount, money(evidence['amount'])));
  }
  if (evidence['captain_share'] != null) {
    rows.add((
      l10n.adminMpEvidenceCaptainShare,
      money(evidence['captain_share']),
    ));
  }
  if (evidence['platform_share'] != null) {
    rows.add((
      l10n.adminMpEvidencePlatformShare,
      money(evidence['platform_share']),
    ));
  }
  final reason = evidence['reason'];
  if (reason is String && reason.isNotEmpty) {
    rows.add((l10n.adminMpEvidenceReason, reason));
  }
  if (evidence['accepted_distance_km'] != null) {
    rows.add((
      l10n.adminMpAcceptedDistance,
      l10n.adminMpEvidenceDistanceKm('${evidence['accepted_distance_km']}'),
    ));
  }
  if (evidence['arrival_distance_m'] != null) {
    rows.add((
      l10n.adminMpArrivalDistance,
      l10n.adminMpEvidenceDistanceM('${evidence['arrival_distance_m']}'),
    ));
  }
  if (evidence['created_at'] != null) {
    rows.add((l10n.adminMpEvidenceCreatedAt, time(evidence['created_at'])));
  }
  if (evidence['ack_deadline_at'] != null) {
    rows.add((l10n.adminMpEvidenceDeadline, time(evidence['ack_deadline_at'])));
  }
  if (evidence['ack_reminder_sent_at'] != null) {
    rows.add((
      l10n.adminMpEvidenceReminderAt,
      time(evidence['ack_reminder_sent_at']),
    ));
  }
  if (evidence['escalated_at'] != null) {
    rows.add((l10n.adminMpEvidenceEscalatedAt, time(evidence['escalated_at'])));
  }
  final notifications = evidence['notifications'];
  if (notifications is List && notifications.isNotEmpty) {
    final events = notifications
        .whereType<Map>()
        .map((n) => '${n['event'] ?? ''}')
        .where((e) => e.isNotEmpty)
        .join(l10n.localeName == 'ar' ? '، ' : ', ');
    rows.add((l10n.adminMpEvidenceNotifications, events));
  }
  const known = {
    'order_id',
    'merchant_id',
    'driver_id',
    'kind',
    'amount',
    'captain_share',
    'platform_share',
    'currency',
    'reason',
    'accepted_distance_km',
    'arrival_distance_m',
    'created_at',
    'ack_deadline_at',
    'ack_reminder_sent_at',
    'escalated_at',
    'notifications',
  };
  for (final e in evidence.entries) {
    if (!known.contains(e.key) && e.value != null) {
      rows.add((e.key, '${e.value}'));
    }
  }
  return rows;
}

class _AdminPenaltyCard extends ConsumerStatefulWidget {
  const _AdminPenaltyCard({required this.penalty});

  final AdminMerchantPenalty penalty;

  @override
  ConsumerState<_AdminPenaltyCard> createState() => _AdminPenaltyCardState();
}

class _AdminPenaltyCardState extends ConsumerState<_AdminPenaltyCard> {
  bool _busy = false;

  Future<void> _decide(String decision) async {
    final l10n = AppLocalizations.of(context);
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _DecisionDialog(decision: decision),
    );
    if (note == null) return;
    setState(() => _busy = true);
    try {
      final code = await ref
          .read(merchantPenaltiesAdminApiProvider)
          .decide(
            widget.penalty.id,
            decision: decision,
            note: note.isEmpty ? null : note,
          );
      if (!mounted) return;
      ref.invalidate(adminMerchantPenaltiesProvider);
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(
            (code == 'EXECUTED' || code == 'REJECTED')
                ? l10n.adminMpDecisionDone
                : l10n.adminMpDecisionFailed,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.adminMpDecisionFailed)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: AppTextStyles.bodySmall)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              style: AppTextStyles.bodyMedium,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = widget.penalty;
    final (stateLabel, stateColor) = merchantPenaltyStateStyle(l10n, p.state);
    final inReview = p.isDisputed || p.isEscalated;
    final evidence = p.escalationEvidence;

    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    p.orderId == null || p.orderId!.isEmpty
                        ? p.id
                        : l10n.mpOrderLabel(p.orderId!),
                    style: AppTextStyles.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: stateColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    stateLabel,
                    style: AppTextStyles.labelMedium.copyWith(
                      color: stateColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _row(
              l10n.adminMpTotalAmount,
              l10n.amountWithCurrency(
                groupThousands(formatMoney(p.amount, currency: p.currency)),
                p.currency,
              ),
            ),
            _row(
              l10n.adminMpCaptainShare,
              l10n.amountWithCurrency(
                groupThousands(
                  formatMoney(p.captainShare, currency: p.currency),
                ),
                p.currency,
              ),
            ),
            _row(
              l10n.adminMpPlatformShare,
              l10n.amountWithCurrency(
                groupThousands(
                  formatMoney(p.platformShare, currency: p.currency),
                ),
                p.currency,
              ),
            ),
            if (p.merchantName != null && p.merchantName!.isNotEmpty)
              _row(l10n.adminMpMerchant, p.merchantName!),
            if (p.reason != null && p.reason!.isNotEmpty)
              _row(l10n.adminMpEvidenceReason, p.reason!),
            if (p.acceptedDistanceKm != null)
              _row(
                l10n.adminMpAcceptedDistance,
                l10n.adminMpEvidenceDistanceKm(p.acceptedDistanceKm.toString()),
              ),
            if (p.arrivalDistanceM != null)
              _row(
                l10n.adminMpArrivalDistance,
                l10n.adminMpEvidenceDistanceM(p.arrivalDistanceM.toString()),
              ),
            _row(l10n.mpRecordedAt, _formatDateTime(p.createdAt)),
            if (p.ackDeadlineAt != null)
              _row(l10n.adminMpAckDeadline, _formatDateTime(p.ackDeadlineAt!)),
            if (p.objectedAt != null)
              _row(l10n.adminMpObjectedAt, _formatDateTime(p.objectedAt!)),
            if (p.escalatedAt != null)
              _row(l10n.adminMpEscalatedAt, _formatDateTime(p.escalatedAt!)),
            if (p.objectionNote != null && p.objectionNote!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '${l10n.adminMpObjectionNote}: ${p.objectionNote}',
                style: AppTextStyles.bodyMedium,
              ),
            ],
            if (evidence != null && evidence.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                l10n.adminMpEscalationEvidence,
                style: AppTextStyles.titleSmall.copyWith(
                  color: AppColors.errorLight,
                ),
              ),
              const SizedBox(height: 4),
              ..._evidenceRows(
                l10n,
                evidence,
                p.currency,
              ).map((r) => _row(r.$1, r.$2)),
            ],
            if (inReview) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _decide('accept'),
                      icon: const Icon(Icons.check_circle_outline_rounded),
                      label: Text(l10n.adminMpAccept),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () => _decide('reject'),
                      icon: const Icon(Icons.cancel_outlined),
                      label: Text(l10n.adminMpReject),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The admin decision note dialog. It owns its [TextEditingController] so
/// the controller is disposed with the dialog's State - after the route
/// is gone - never while the exit animation still rebuilds the field.
class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({required this.decision});

  final String decision;

  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(
        widget.decision == 'accept' ? l10n.adminMpAccept : l10n.adminMpReject,
      ),
      content: TextField(
        controller: _controller,
        maxLines: 3,
        decoration: InputDecoration(hintText: l10n.adminMpDecisionNoteHint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(l10n.confirm),
        ),
      ],
    );
  }
}
