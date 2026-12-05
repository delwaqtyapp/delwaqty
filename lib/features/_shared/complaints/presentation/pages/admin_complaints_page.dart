import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/complaints/presentation/complaints_providers.dart';
import 'package:delwaqty/features/admin/escalation/presentation/escalation_providers.dart';
import 'package:delwaqty/features/_shared/complaints/domain/entities/complaint.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_glass_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class AdminComplaintsPage extends ConsumerStatefulWidget {
  const AdminComplaintsPage({super.key});

  @override
  ConsumerState<AdminComplaintsPage> createState() =>
      _AdminComplaintsPageState();
}

class _AdminComplaintsPageState extends ConsumerState<AdminComplaintsPage> {
  String _statusFilter = 'all';
  String _typeFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final complaintsAsync = ref.watch(complaintsProvider);

    return Scaffold(
      appBar: adminGlassAppBar(context, title: l10n.complaintsManagement),
      body: Column(
        children: [
          _buildFilters(l10n),
          Expanded(
            child: complaintsAsync.when(
              loading: () => const Center(child: AppLoaderCircular()),
              error: (e, _) => PremiumEmptyState(
                art: GenieKind.error,
                icon: Icons.error_outline,
                title: l10n.error,
                message: appErrorText(context, e),
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(complaintsProvider),
              ),
              data: (complaints) {
                final filtered = _applyFilters(complaints);
                if (filtered.isEmpty) {
                  return PremiumEmptyState(
                    art: GenieKind.complaints,
                    icon: Icons.shield_outlined,
                    title: l10n.noComplaints,
                    message: l10n.noComplaintsDescription,
                  );
                }
                return Column(
                  children: [
                    if (filtered.any((c) => c.status == 'pending'))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                        child: GlassCard(
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(AppSpacing.d8),
                                decoration: BoxDecoration(
                                  color: AppColors.warningLight.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: AppSpacing.borderRadiusMd,
                                ),
                                child: const Icon(
                                  Icons.pending_actions_rounded,
                                  color: AppColors.warningLight,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.d12),
                              Expanded(
                                child: Text(
                                  l10n.pending,
                                  style: AppTextStyles.titleSmall.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              AdminStatusChip(
                                label:
                                    '${filtered.where((c) => c.status == 'pending').length}',
                                color: AppColors.warningLight,
                                icon: Icons.priority_high_rounded,
                              ),
                            ],
                          ),
                        ),
                      ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          return _ComplaintTile(
                            complaint: filtered[index],
                            l10n: l10n,
                            onTap: () => _showComplaintDetail(filtered[index]),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilters(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      // On narrow screens the two dropdowns stack full-width instead of
      // overflowing; wide screens keep them side by side.
      child: GlassCard(
        padding: const EdgeInsets.all(AppSpacing.d12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            const refreshWidth = 48.0;
            final sideBySide = constraints.maxWidth >= 360;
            final fieldWidth = sideBySide
                ? (constraints.maxWidth - refreshWidth - gap * 2) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                SizedBox(width: fieldWidth, child: _statusDropdown(l10n)),
                SizedBox(width: fieldWidth, child: _typeDropdown(l10n)),
                IconButton(
                  tooltip: l10n.refresh,
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: () => ref.invalidate(complaintsProvider),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _statusDropdown(AppLocalizations l10n) {
    return DropdownButtonFormField<String>(
      initialValue: _statusFilter,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: l10n.status,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        border: OutlineInputBorder(borderRadius: AppSpacing.borderRadiusMd),
      ),
      items:
          [
                'all',
                'pending',
                'investigating',
                'resolved',
                'rejected',
                'escalated',
              ]
              .map(
                (s) => DropdownMenuItem(
                  value: s,
                  child: Text(_complaintStatusLabel(l10n, s)),
                ),
              )
              .toList(),
      onChanged: (v) => setState(() => _statusFilter = v!),
    );
  }

  Widget _typeDropdown(AppLocalizations l10n) {
    return DropdownButtonFormField<String>(
      initialValue: _typeFilter,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: l10n.type,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        border: OutlineInputBorder(borderRadius: AppSpacing.borderRadiusMd),
      ),
      items: ['all', 'driver', 'merchant', 'customer', 'provider', 'other']
          .map(
            (s) => DropdownMenuItem(
              value: s,
              child: Text(_complaintTypeLabel(l10n, s)),
            ),
          )
          .toList(),
      onChanged: (v) => setState(() => _typeFilter = v!),
    );
  }

  List<Complaint> _applyFilters(List<Complaint> complaints) {
    var result = complaints;
    if (_statusFilter != 'all') {
      result = result.where((c) => c.status == _statusFilter).toList();
    }
    if (_typeFilter != 'all') {
      result = result.where((c) => c.complaintType == _typeFilter).toList();
    }
    return result;
  }

  void _showComplaintDetail(Complaint complaint) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusSheet),
        ),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: _ComplaintDetailSheet(
          complaint: complaint,
          onStatusChanged: () => ref.invalidate(complaintsProvider),
        ),
      ),
    );
  }
}

const _kComplaintStatuses = [
  'pending',
  'investigating',
  'resolved',
  'rejected',
  'escalated',
];

String _complaintStatusLabel(AppLocalizations l10n, String status) {
  switch (status) {
    case 'all':
      return l10n.all;
    case 'pending':
      return l10n.pending;
    case 'investigating':
      return l10n.inProgress;
    case 'resolved':
      return l10n.resolved;
    case 'rejected':
      return l10n.rejected;
    case 'escalated':
      return l10n.escalated;
    case 'closed':
      return l10n.closed;
    default:
      return status;
  }
}

String _complaintTypeLabel(AppLocalizations l10n, String type) {
  switch (type) {
    case 'all':
      return l10n.all;
    case 'delivery':
      return l10n.delivery;
    case 'driver':
      return l10n.driver;
    case 'merchant':
      return l10n.merchant;
    case 'customer':
      return l10n.customer;
    case 'provider':
      return l10n.providerAdminLabel;
    case 'other':
      return l10n.other;
    default:
      return type;
  }
}

String _complaintPriorityLabel(AppLocalizations l10n, String priority) {
  switch (priority) {
    case 'low':
      return l10n.lowPriority;
    case 'medium':
      return l10n.mediumPriority;
    case 'high':
      return l10n.highPriority;
    case 'urgent':
      return l10n.urgent;
    default:
      return priority;
  }
}

Color _complaintStatusColor(String status) {
  switch (status) {
    case 'pending':
      return AppColors.warningLight;
    case 'investigating':
      return AppColors.infoLight;
    case 'resolved':
      return AppColors.successLight;
    case 'rejected':
      return AppColors.errorLight;
    case 'escalated':
      return AppColors.brandPurple;
    default:
      return AppColors.textMuted;
  }
}

Color _complaintPriorityColor(String priority) {
  switch (priority) {
    case 'urgent':
      return AppColors.errorLight;
    case 'high':
      return AppColors.warningLight;
    case 'medium':
      return AppColors.infoLight;
    default:
      return AppColors.textMuted;
  }
}

class _ComplaintTile extends StatelessWidget {
  const _ComplaintTile({
    required this.complaint,
    required this.l10n,
    required this.onTap,
  });
  final Complaint complaint;
  final AppLocalizations l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final statusColor = _complaintStatusColor(complaint.status);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedFadeIn(
        child: GlassCard(
          child: InkWell(
            onTap: onTap,
            borderRadius: AppSpacing.borderRadiusCard,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.d8),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.15),
                    borderRadius: AppSpacing.borderRadiusMd,
                  ),
                  child: Icon(
                    Icons.warning_rounded,
                    color: statusColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: AppSpacing.d12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        complaint.subject,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_complaintTypeLabel(l10n, complaint.complaintType)} · ${_complaintStatusLabel(l10n, complaint.status)}',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          AdminStatusChip(
                            label: _complaintStatusLabel(
                              l10n,
                              complaint.status,
                            ),
                            color: statusColor,
                          ),
                          AdminStatusChip(
                            label: _complaintPriorityLabel(
                              l10n,
                              complaint.priority,
                            ),
                            color: _complaintPriorityColor(complaint.priority),
                            icon: complaint.priority == 'urgent'
                                ? Icons.priority_high_rounded
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ComplaintDetailSheet extends ConsumerStatefulWidget {
  const _ComplaintDetailSheet({
    required this.complaint,
    required this.onStatusChanged,
  });
  final Complaint complaint;
  final VoidCallback onStatusChanged;

  @override
  ConsumerState<_ComplaintDetailSheet> createState() =>
      _ComplaintDetailSheetState();
}

class _ComplaintDetailSheetState extends ConsumerState<_ComplaintDetailSheet> {
  final _noteController = TextEditingController();
  String _selectedStatus = '';
  bool _saving = false;
  late final TextEditingController _decisionController;

  Future<void> _saveStatus(Complaint c) async {
    if (_selectedStatus == 'escalated') {
      await _escalateWithReason(c);
      return;
    }
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    try {
      final decision = _decisionController.text.trim();
      final closing =
          _selectedStatus == 'resolved' || _selectedStatus == 'rejected';
      await ref
          .read(complaintsRepositoryProvider)
          .updateComplaintStatus(
            c.id,
            _selectedStatus,
            resolutionNote: closing && decision.isNotEmpty ? decision : null,
          );
      widget.onStatusChanged();
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.complaintStatusSaved)),
      );
      nav.pop();
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
    }
  }

  Future<void> _addNote(Complaint c) async {
    final text = _noteController.text.trim();
    if (text.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await ref.read(complaintsRepositoryProvider).addAdminNote(c.id, text);
      _noteController.clear();
      widget.onStatusChanged();
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.complaintNoteAdded)),
      );
    } catch (_) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete(Complaint c) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusDialog,
        ),
        title: Text(l10n.complaintDeleteConfirmTitle),
        content: Text(l10n.complaintDeleteConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dctx).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref.read(complaintsRepositoryProvider).deleteComplaint(c.id);
      widget.onStatusChanged();
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.complaintDeleted)),
      );
      nav.pop();
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      messenger.showTrackedSnackBar(
        SnackBar(
          content: Text(
            e is StateError
                ? l10n.complaintDeleteNoPermission
                : l10n.complaintDeleteFailed,
          ),
        ),
      );
    }
  }

  /// Claims the complaint for the signed-in admin.
  ///
  /// `assign_complaint(p_complaint_id, p_admin_id)` and its provider already
  /// existed but nothing in the console called them, so no admin could take
  /// ownership of a complaint.
  Future<void> _assignToMe(Complaint complaint) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final auth = ref.read(authStateProvider);
    final adminId = auth is AuthAuthenticated ? auth.user.id : null;
    if (adminId == null) {
      messenger.showTrackedSnackBar(SnackBar(content: Text(l10n.pleaseLogIn)));
      return;
    }

    try {
      await ref.read(assignComplaintProvider)(
        complaintId: complaint.id,
        adminId: adminId,
      );
      ref.invalidate(escalationEventsProvider);
      widget.onStatusChanged();
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.complaintAssignedToYou)),
      );
    } catch (e) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
    }
  }

  Future<void> _escalateWithReason(Complaint c) async {
    final l10n = AppLocalizations.of(context);
    final reasonController = TextEditingController();
    final escalated = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusDialog,
        ),
        title: Text(l10n.escalationEscalate),
        content: TextField(
          controller: reasonController,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: l10n.escalationReason,
            hintText: l10n.escalationReasonHint,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(false),
            child: Text(AppLocalizations.of(context).cancel),
          ),
          FilledButton(
            onPressed: () {
              if (reasonController.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showTrackedSnackBar(
                  SnackBar(content: Text(l10n.escalationRequired)),
                );
                return;
              }
              Navigator.of(dctx).pop(true);
            },
            child: Text(l10n.escalationEscalate),
          ),
        ],
      ),
    );
    final reason = reasonController.text.trim();
    reasonController.dispose();
    if (escalated != true || reason.isEmpty) return;

    final ctx = context;
    try {
      final repo = ref.read(complaintsRepositoryProvider);
      await repo.escalateComplaint(id: c.id, reason: reason);
      widget.onStatusChanged();
      if (ctx.mounted) {
        Navigator.of(ctx).pop();
        ScaffoldMessenger.of(ctx).showTrackedSnackBar(
          SnackBar(content: Text(l10n.escalationEscalatedSuccess)),
        );
      }
    } catch (_) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(
          ctx,
        ).showTrackedSnackBar(SnackBar(content: Text(l10n.escalationFailed)));
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _selectedStatus = widget.complaint.status;
    _decisionController = TextEditingController(
      text: widget.complaint.resolutionNote ?? '',
    );
  }

  @override
  void dispose() {
    _noteController.dispose();
    _decisionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.complaint;
    final l10n = AppLocalizations.of(context);
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder: (ctx, scrollController) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: ListView(
            controller: scrollController,
            children: [
              Text(c.subject, style: AppTextStyles.titleMedium),
              const SizedBox(height: 8),
              Text(c.description, style: AppTextStyles.bodyMedium),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AdminStatusChip(
                    label:
                        '${l10n.type}: ${_complaintTypeLabel(l10n, c.complaintType)}',
                    color: AppColors.brandPurple,
                  ),
                  AdminStatusChip(
                    label:
                        '${l10n.statusLabel}: ${_complaintStatusLabel(l10n, c.status)}',
                    color: _complaintStatusColor(c.status),
                  ),
                  AdminStatusChip(
                    label: _complaintPriorityLabel(l10n, c.priority),
                    color: _complaintPriorityColor(c.priority),
                    icon: Icons.flag_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _kComplaintStatuses.contains(_selectedStatus)
                    ? _selectedStatus
                    : null,
                decoration: InputDecoration(labelText: l10n.updateStatus),
                items: _kComplaintStatuses
                    .map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(_complaintStatusLabel(l10n, s)),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _selectedStatus = v!),
              ),
              const SizedBox(height: 12),
              if (_selectedStatus == 'resolved' ||
                  _selectedStatus == 'rejected') ...[
                TextField(
                  controller: _decisionController,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: InputDecoration(
                    alignLabelWithHint: true,
                    labelText: l10n.complaintDecisionLabel,
                    helperText: l10n.complaintDecisionHint,
                    helperMaxLines: 2,
                    border: OutlineInputBorder(
                      borderRadius: AppSpacing.borderRadiusMd,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              FilledButton(
                onPressed: _saving ? null : () => _saveStatus(c),
                child: Text(l10n.save),
              ),
              const SizedBox(height: 8),
              if (!c.isClosed)
                OutlinedButton.icon(
                  onPressed: () => _escalateWithReason(c),
                  icon: const Icon(Icons.swap_vert_circle_rounded),
                  label: Text(l10n.escalationEscalate),
                ),
              const SizedBox(height: 8),
              if (!c.isClosed)
                OutlinedButton.icon(
                  onPressed: () => _assignToMe(c),
                  icon: const Icon(Icons.assignment_ind_outlined),
                  label: Text(l10n.assignToMe),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: _noteController,
                decoration: InputDecoration(
                  labelText: l10n.addAdminNote,
                  border: OutlineInputBorder(
                    borderRadius: AppSpacing.borderRadiusMd,
                  ),
                ),
                maxLines: 3,
              ),
              const SizedBox(height: 8),
              FilledButton.tonal(
                onPressed: _saving ? null : () => _addNote(c),
                child: Text(l10n.addNote),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: _saving ? null : () => _confirmDelete(c),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                  side: BorderSide(color: Theme.of(context).colorScheme.error),
                ),
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(l10n.complaintDelete),
              ),
            ],
          ),
        );
      },
    );
  }
}
