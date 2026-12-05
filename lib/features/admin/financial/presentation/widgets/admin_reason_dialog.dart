import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';

/// Reason-entry dialog for admin money-review actions (605 UI review).
///
/// Used by both the driver-withdrawal and merchant-payout queues for
/// reject/reverse, where the server requires a non-empty reason. The
/// confirm button stays disabled until a reason is typed.
///
/// The text controller lives in this widget's State and is released in
/// [State.dispose]: disposing a controller in the caller right after
/// `showDialog` returns can hit "used after dispose" while the exit
/// animation is still rebuilding the field.
class AdminReasonDialog extends StatefulWidget {
  const AdminReasonDialog({
    super.key,
    required this.title,
    required this.hint,
    required this.confirmLabel,
    required this.cancelLabel,
  });

  final String title;
  final String hint;
  final String confirmLabel;
  final String cancelLabel;

  @override
  State<AdminReasonDialog> createState() => _AdminReasonDialogState();
}

class _AdminReasonDialogState extends State<AdminReasonDialog> {
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final empty = _note.text.trim().isEmpty;
    return AlertDialog(
      shape: const RoundedRectangleBorder(
        borderRadius: AppSpacing.borderRadiusDialog,
      ),
      title: Text(widget.title, style: AppTextStyles.titleMedium),
      content: TextField(
        controller: _note,
        maxLength: 500,
        maxLines: 3,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: widget.hint,
          border: const OutlineInputBorder(
            borderRadius: AppSpacing.borderRadiusLg,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(foregroundColor: colorScheme.onPrimary),
          onPressed: empty
              ? null
              : () => Navigator.of(context).pop(_note.text.trim()),
          child: Text(
            widget.confirmLabel,
            style: AppTextStyles.labelLarge.copyWith(
              color: empty ? null : colorScheme.onPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
