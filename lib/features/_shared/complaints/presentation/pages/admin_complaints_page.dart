import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/complaints/presentation/complaints_providers.dart';
import 'package:delwaqty/features/admin/escalation/presentation/escalation_providers.dart';
import 'package:delwaqty/features/_shared/complaints/domain/entities/complaint.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/_shared/admin_registered_value_labels.dart';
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
    final cs = Theme.of(context).colorScheme;
    final complaintsAsync = ref.watch(complaintsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.complaintsManagement)),
      body: Column(
        children: [
          _buildFilters(cs, l10n),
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
                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    return _ComplaintTile(
                      complaint: filtered[index],
                      cs: cs,
                      l10n: l10n,
                      onTap: () => _showComplaintDetail(filtered[index]),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilters(ColorScheme cs, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      // On narrow screens the two dropdowns stack full-width instead of
      // overflowing; wide screens keep them side by side.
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
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      items: ['all', ...AdminRegisteredValueLabels.complaintStatuses(l10n).keys]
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
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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

String _complaintStatusLabel(AppLocalizations l10n, String status) {
  if (status == 'all') return l10n.all;
  return AdminRegisteredValueLabels.label(
    AdminRegisteredValueLabels.complaintStatuses(l10n),
    status,
  );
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

class _ComplaintTile extends StatelessWidget {
  const _ComplaintTile({
    required this.complaint,
    required this.cs,
    required this.l10n,
    required this.onTap,
  });
  final Complaint complaint;
  final ColorScheme cs;
  final AppLocalizations l10n;
  final VoidCallback onTap;

  Color _statusColor(String status) {
    switch (status) {
      case 'pending':
        return cs.tertiary;
      case 'investigating':
        return Colors.orange;
      case 'resolved':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      case 'escalated':
        return Colors.deepPurple;
      default:
        return cs.onSurface;
    }
  }

  @override
  Widget build(BuildContext context) {
    final typeLabel = _complaintTypeLabel(l10n, complaint.complaintType);
    final statusLabel = _complaintStatusLabel(l10n, complaint.status);
    final priorityChip = Chip(
      key: const ValueKey('complaint-tile-priority'),
      label: Text(
        _complaintPriorityLabel(l10n, complaint.priority),
        style: Theme.of(context).textTheme.labelSmall,
      ),
      backgroundColor: complaint.priority == 'urgent'
          ? Colors.red.withValues(alpha: 0.2)
          : null,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedFadeIn(
        child: GlassCard(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth < 300 ||
                  MediaQuery.textScalerOf(context).scale(14) > 18;
              final metadataText = Column(
                key: const ValueKey('complaint-tile-metadata'),
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    typeLabel,
                    key: const ValueKey('complaint-tile-type'),
                    softWrap: true,
                  ),
                  Text(
                    statusLabel,
                    key: const ValueKey('complaint-tile-status'),
                    softWrap: true,
                  ),
                ],
              );

              return ListTile(
                isThreeLine: compact,
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _statusColor(complaint.status)
                        .withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.warning_rounded,
                    color: _statusColor(complaint.status),
                  ),
                ),
                title: Text(
                  complaint.subject,
                  key: const ValueKey('complaint-tile-subject'),
                  softWrap: true,
                ),
                subtitle: compact
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          metadataText,
                          const SizedBox(height: 8),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: priorityChip,
                          ),
                        ],
                      )
                    : metadataText,
                trailing: compact ? null : priorityChip,
                onTap: onTap,
              );
            },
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
              Text(c.subject, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                c.description,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(
                    label: Text(
                      '${AppLocalizations.of(context).type}: ${_complaintTypeLabel(AppLocalizations.of(context), c.complaintType)}',
                    ),
                  ),
                  Chip(
                    label: Text(
                      '${AppLocalizations.of(context).statusLabel}: ${_complaintStatusLabel(AppLocalizations.of(context), c.status)}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue:
                    AdminRegisteredValueLabels.complaintStatuses(
                      AppLocalizations.of(context),
                    ).containsKey(_selectedStatus)
                    ? _selectedStatus
                    : null,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).updateStatus,
                ),
                items:
                    AdminRegisteredValueLabels.complaintStatuses(
                          AppLocalizations.of(context),
                        ).entries
                        .map(
                          (entry) => DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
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
                    labelText: AppLocalizations.of(context)
                        .complaintDecisionLabel,
                    helperText: AppLocalizations.of(context)
                        .complaintDecisionHint,
                    helperMaxLines: 2,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              FilledButton(
                onPressed: _saving ? null : () => _saveStatus(c),
                child: Text(AppLocalizations.of(context).save),
              ),
              const SizedBox(height: 8),
              if (!c.isClosed)
                OutlinedButton.icon(
                  onPressed: () => _escalateWithReason(c),
                  icon: const Icon(Icons.swap_vert_circle_rounded),
                  label: Text(AppLocalizations.of(context).escalationEscalate),
                ),
              const SizedBox(height: 8),
              if (!c.isClosed)
                OutlinedButton.icon(
                  onPressed: () => _assignToMe(c),
                  icon: const Icon(Icons.assignment_ind_outlined),
                  label: Text(AppLocalizations.of(context).assignToMe),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: _noteController,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).addAdminNote,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                maxLines: 3,
              ),
              const SizedBox(height: 8),
              FilledButton.tonal(
                onPressed: _saving ? null : () => _addNote(c),
                child: Text(AppLocalizations.of(context).addNote),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: _saving ? null : () => _confirmDelete(c),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                  side: BorderSide(color: Theme.of(context).colorScheme.error),
                ),
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(AppLocalizations.of(context).complaintDelete),
              ),
            ],
          ),
        );
      },
    );
  }
}
