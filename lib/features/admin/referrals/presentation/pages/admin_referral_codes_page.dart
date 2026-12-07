import 'package:flutter/material.dart';

import 'package:delwaqty/features/admin/referrals/data/admin_referral_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Invite codes, and the one action an admin has over them: cancel (1025).
///
/// Cancelling stops new customers from redeeming the code. It never takes a
/// reward back: the inviter keeps every free delivery already paid, and the
/// server counts them so the confirmation can say how many were kept. The
/// dialog says that in as many words, because a person cancelling a code
/// should not have to find out afterwards.
///
/// There is no un-cancel. The server has no restore RPC, and the copy says so
/// rather than leaving the admin to discover it.
class AdminReferralCodesPage extends StatefulWidget {
  const AdminReferralCodesPage({super.key});

  @override
  State<AdminReferralCodesPage> createState() => _AdminReferralCodesPageState();
}

class _AdminReferralCodesPageState extends State<AdminReferralCodesPage> {
  final _api = AdminReferralApi();
  List<AdminReferralCode> _rows = const [];
  bool _loading = true;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      final rows = await _api.list();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } on AdminReferralRefusal catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = _refusalText(l10n, e.code);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorText = l10n.adminReferralLoadFailed;
        _loading = false;
      });
    }
  }

  String _refusalText(AppLocalizations l10n, String code) => switch (code) {
    'FORBIDDEN' => l10n.adminReferralForbidden,
    _ => l10n.adminReferralGenericError,
  };

  Future<void> _revoke(AdminReferralCode row) async {
    final l10n = AppLocalizations.of(context);
    // Read the count again just before the dialog. The figure on the card was
    // taken when the page loaded, and this is the number the admin decides on:
    // a stale count here would be a stale count on an irreversible action.
    var fresh = row;
    try {
      final latest = await _api.list();
      for (final c in latest) {
        if (c.code == row.code) fresh = c;
      }
    } catch (_) {
      // A failed refresh does not block the decision; the card's count stands.
    }
    if (!mounted) return;
    if (fresh.isRevoked) {
      // Somebody cancelled it between the load and now. Say so instead of
      // opening a confirmation for an action that can no longer happen.
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.adminReferralCancelled)));
      await _load();
      return;
    }
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RevokeCodeDialog(
        code: fresh.code,
        freeDeliveriesUsed: fresh.freeDeliveriesUsed,
      ),
    );
    if (reason == null || !mounted) return;
    try {
      await _api.revoke(code: fresh.code, reason: reason);
      if (!mounted) return;
      // No count here on purpose: the dialog carried the number the admin
      // decided on, and a second figure in the toast could disagree with it.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.adminReferralRevokedDone(fresh.code))),
      );
    } on AdminReferralRefusal catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_refusalText(l10n, e.code))));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.adminReferralGenericError)));
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.adminReferralsTitle)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _errorText != null
            ? ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(_errorText!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  Center(
                    child: FilledButton(
                      onPressed: _load,
                      child: Text(l10n.retry),
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  Text(
                    l10n.adminReferralsIntro,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  if (_rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 48),
                      child: Text(
                        l10n.adminReferralEmpty,
                        textAlign: TextAlign.center,
                      ),
                    )
                  else
                    for (final row in _rows)
                      _CodeCard(row: row, onRevoke: _revoke),
                ],
              ),
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.row, required this.onRevoke});

  final AdminReferralCode row;
  final Future<void> Function(AdminReferralCode) onRevoke;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final created = row.createdAt;
    final who = row.inviterName.isNotEmpty ? row.inviterName : row.inviterPhone;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    row.code,
                    style: theme.textTheme.titleMedium?.copyWith(
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: row.isRevoked
                        ? scheme.errorContainer
                        : scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    row.isRevoked
                        ? l10n.adminReferralCancelled
                        : l10n.adminReferralActive,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: row.isRevoked
                          ? scheme.onErrorContainer
                          : scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(who, style: theme.textTheme.bodyMedium),
            if (created != null)
              Text(
                MaterialLocalizations.of(context).formatShortDate(created),
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 6),
            Text(
              '${l10n.adminReferralInvites(row.invites)}  ·  '
              '${l10n.adminReferralFreeDeliveries(row.freeDeliveriesUsed)}',
              style: theme.textTheme.bodySmall,
            ),
            if (row.isRevoked && (row.revocationReason ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                l10n.adminReferralCancelReason(row.revocationReason!),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            if (!row.isRevoked) ...[
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => onRevoke(row),
                  icon: const Icon(Icons.block_rounded, size: 18),
                  label: Text(l10n.adminReferralRevokeAction),
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Confirmation for a cancellation. The reason is required because the server
/// refuses a revocation without one, and the body states what a cancellation
/// does not do before the admin can confirm.
///
/// It names how many free deliveries the inviter has already used. A person
/// deciding whether to cut someone off is weighing what that person has
/// already had, and "some free deliveries have been used" leaves them
/// guessing whether it is one or forty.
class _RevokeCodeDialog extends StatefulWidget {
  const _RevokeCodeDialog({
    required this.code,
    required this.freeDeliveriesUsed,
  });

  final String code;

  /// The inviter's paid rewards, as the list counted them when this dialog
  /// opened. The only place the screen states the number: the toast after a
  /// cancellation confirms the action and does not repeat a figure.
  final int freeDeliveriesUsed;

  @override
  State<_RevokeCodeDialog> createState() => _RevokeCodeDialogState();
}

class _RevokeCodeDialogState extends State<_RevokeCodeDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final empty = _reason.text.trim().isEmpty;
    return AlertDialog(
      title: Text(l10n.adminReferralRevokeTitle(widget.code)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.freeDeliveriesUsed == 0
                ? l10n.adminReferralRevokeBodyNone
                : l10n.adminReferralRevokeBody(widget.freeDeliveriesUsed),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            maxLength: 500,
            maxLines: 3,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(hintText: l10n.adminReferralReasonHint),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: empty
              ? null
              : () => Navigator.of(context).pop(_reason.text.trim()),
          child: Text(
            l10n.adminReferralRevokeAction,
            style: TextStyle(color: empty ? null : scheme.onError),
          ),
        ),
      ],
    );
  }
}
