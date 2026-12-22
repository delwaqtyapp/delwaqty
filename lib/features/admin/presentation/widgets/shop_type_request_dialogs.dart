import 'package:flutter/material.dart';

import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/admin/presentation/widgets/shop_type_label.dart';
import 'package:delwaqty/features/admin/shop_type_requests/domain/shop_type_request.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// What a decision dialog settled on, for the page to announce.
/// A fixable refusal ('Not a cashier type', a transient failure)
/// never becomes an outcome: the dialog stays open with the refusal
/// written inside it, so the admin can correct the choice without
/// losing the note they typed.
enum ShopTypeDecisionOutcome {
  cancelled,
  success,
  alreadyDecided,
  requestNotFound,
  merchantNotFound,
  forbidden,
  outsideRegion,
}

/// Maps a decide refusal to a dialog-closing outcome, or null when
/// the dialog must stay open (the admin can fix the input).
ShopTypeDecisionOutcome? shopTypeOutcomeForError(ShopTypeRequestError? error) {
  return switch (error) {
    null => ShopTypeDecisionOutcome.success,
    ShopTypeRequestError.alreadyDecided =>
      ShopTypeDecisionOutcome.alreadyDecided,
    ShopTypeRequestError.requestNotFound =>
      ShopTypeDecisionOutcome.requestNotFound,
    ShopTypeRequestError.merchantNotFound =>
      ShopTypeDecisionOutcome.merchantNotFound,
    ShopTypeRequestError.forbidden => ShopTypeDecisionOutcome.forbidden,
    ShopTypeRequestError.outsideRegion => ShopTypeDecisionOutcome.outsideRegion,
    ShopTypeRequestError.notCashierType => null,
    ShopTypeRequestError.unavailable => null,
    ShopTypeRequestError.other => null,
  };
}

String _inlineErrorText(AppLocalizations l10n, ShopTypeRequestError error) {
  return switch (error) {
    ShopTypeRequestError.notCashierType => l10n.shopTypeNotCashierType,
    ShopTypeRequestError.unavailable => l10n.shopTypeUnavailableBody,
    _ => l10n.shopTypeDecideFailed,
  };
}

/// Approval: the admin picks which of the 29 cashier types the
/// merchant's written activity is, with an optional note. The
/// confirm button stays disabled until a type is chosen — approval
/// without a type is a server refusal by contract, so the dialog
/// never sends it.
Future<ShopTypeDecisionOutcome> showShopTypeApproveDialog(
  BuildContext context, {
  required ShopTypeRequest request,
  required Future<ShopTypeRequestError?> Function(String type, String? note)
  onConfirm,
}) async {
  final outcome = await showDialog<ShopTypeDecisionOutcome>(
    context: context,
    builder: (ctx) =>
        _ShopTypeApproveDialog(request: request, onConfirm: onConfirm),
  );
  return outcome ?? ShopTypeDecisionOutcome.cancelled;
}

/// Rejection: an optional note, no type needed.
Future<ShopTypeDecisionOutcome> showShopTypeRejectDialog(
  BuildContext context, {
  required ShopTypeRequest request,
  required Future<ShopTypeRequestError?> Function(String? note) onConfirm,
}) async {
  final outcome = await showDialog<ShopTypeDecisionOutcome>(
    context: context,
    builder: (ctx) =>
        _ShopTypeRejectDialog(request: request, onConfirm: onConfirm),
  );
  return outcome ?? ShopTypeDecisionOutcome.cancelled;
}

class _ShopTypeApproveDialog extends StatefulWidget {
  const _ShopTypeApproveDialog({
    required this.request,
    required this.onConfirm,
  });

  final ShopTypeRequest request;
  final Future<ShopTypeRequestError?> Function(String type, String? note)
  onConfirm;

  @override
  State<_ShopTypeApproveDialog> createState() => _ShopTypeApproveDialogState();
}

class _ShopTypeApproveDialogState extends State<_ShopTypeApproveDialog> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  String? _selectedType;
  ShopTypeRequestError? _error;
  bool _busy = false;

  @override
  void dispose() {
    _searchController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _cancel() {
    Navigator.of(context).pop(ShopTypeDecisionOutcome.cancelled);
  }

  List<String> _filteredTypes(AppLocalizations l10n) {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return cashierShopTypes;
    return cashierShopTypes.where((code) {
      final label = shopTypeLabel(l10n, code).toLowerCase();
      return code.toLowerCase().contains(query) || label.contains(query);
    }).toList();
  }

  Future<void> _confirm() async {
    final type = _selectedType;
    if (type == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final note = _noteController.text.trim();
    final error = await widget.onConfirm(type, note.isEmpty ? null : note);
    if (!mounted) return;
    final outcome = shopTypeOutcomeForError(error);
    if (outcome != null) {
      Navigator.of(context).pop(outcome);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final types = _filteredTypes(l10n);
    return AlertDialog(
      scrollable: true,
      title: Text(l10n.shopTypeApproveTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.request.merchantName,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.shopTypeRequestedNameValue(widget.request.requestedName),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              key: const Key('shopTypeSearch'),
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: l10n.shopTypeSearchType,
                prefixIcon: const Icon(Icons.search_rounded),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              height: 240,
              child: types.isEmpty
                  ? Center(child: Text(l10n.shopTypeNoTypeMatches))
                  : ListView.builder(
                      itemCount: types.length,
                      itemBuilder: (context, index) {
                        final code = types[index];
                        final selected = code == _selectedType;
                        return ListTile(
                          key: Key('shopTypeOption-$code'),
                          leading: Icon(
                            shopTypeIcon(code),
                            // primaryForeground: brandPurple in light,
                            // the foreground violet in dark — the raw
                            // brandPurple glyph measures 2.75:1 on
                            // the dark surface.
                            color: selected
                                ? theme.colorScheme.primaryForeground
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          title: Text(shopTypeLabel(l10n, code)),
                          trailing: selected
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: theme.colorScheme.primaryForeground,
                                )
                              : null,
                          selected: selected,
                          // The selected title takes selectedColor;
                          // the default (colorScheme.primary) is the
                          // fill violet in dark and fails as text on
                          // primaryContainer.
                          selectedColor: theme.colorScheme.primaryForeground,
                          selectedTileColor: theme.colorScheme.primaryContainer,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusLg,
                            ),
                          ),
                          onTap: _busy
                              ? null
                              : () => setState(() {
                                  _selectedType = code;
                                  _error = null;
                                }),
                        );
                      },
                    ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _noteController,
              decoration: InputDecoration(labelText: l10n.shopTypeNoteOptional),
            ),
            if (_selectedType == null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                l10n.shopTypePickTypeRequired,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _inlineErrorText(l10n, _error!),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : _cancel,
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          key: const Key('shopTypeApproveConfirm'),
          onPressed: (_selectedType == null || _busy) ? null : _confirm,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.shopTypeConfirmApprove),
        ),
      ],
    );
  }
}

class _ShopTypeRejectDialog extends StatefulWidget {
  const _ShopTypeRejectDialog({required this.request, required this.onConfirm});

  final ShopTypeRequest request;
  final Future<ShopTypeRequestError?> Function(String? note) onConfirm;

  @override
  State<_ShopTypeRejectDialog> createState() => _ShopTypeRejectDialogState();
}

class _ShopTypeRejectDialogState extends State<_ShopTypeRejectDialog> {
  final TextEditingController _noteController = TextEditingController();
  ShopTypeRequestError? _error;
  bool _busy = false;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _cancel() {
    Navigator.of(context).pop(ShopTypeDecisionOutcome.cancelled);
  }

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final note = _noteController.text.trim();
    final error = await widget.onConfirm(note.isEmpty ? null : note);
    if (!mounted) return;
    final outcome = shopTypeOutcomeForError(error);
    if (outcome != null) {
      Navigator.of(context).pop(outcome);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      // Scrollable like the approve dialog, so a small-height
      // surface cannot overflow the note field and actions.
      scrollable: true,
      title: Text(l10n.shopTypeRejectTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.request.merchantName, style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          Text(
            l10n.shopTypeRequestedNameValue(widget.request.requestedName),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _noteController,
            decoration: InputDecoration(labelText: l10n.shopTypeNoteOptional),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _inlineErrorText(l10n, _error!),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : _cancel,
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          key: const Key('shopTypeRejectConfirm'),
          onPressed: _busy ? null : _confirm,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.shopTypeConfirmReject),
        ),
      ],
    );
  }
}
