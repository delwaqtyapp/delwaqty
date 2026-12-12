import 'package:flutter/material.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/customer_refused_result.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The captain is at the door and the customer will not take the delivery.
///
/// He is the only person there, so the report is his to make: one tap and an
/// optional note. The three answers that mean something to him stay on the
/// screen instead of passing by in a snackbar - recorded, already reported,
/// and delivery proven, where the customer did scan and nothing can be
/// reported at all. None of the three reads as his mistake.
///
/// A recorded report is not the same as a paid one. When the server says the
/// fee is held, the answer says it is held and promises nothing: telling a
/// captain the platform pays a fee that is waiting on a decision is a promise
/// the platform may not keep, and he finds out at the end of the week.
class CustomerRefusedButton extends StatefulWidget {
  const CustomerRefusedButton({
    super.key,
    required this.onReport,
    this.busy = false,
  });

  /// Sends the report and returns the server's answer. The screen decides what
  /// to refresh; this widget only shows the answer.
  final Future<CustomerRefusedResult> Function(String? note) onReport;

  /// Another action on the screen is already in flight.
  final bool busy;

  @override
  State<CustomerRefusedButton> createState() => _CustomerRefusedButtonState();
}

class _CustomerRefusedButtonState extends State<CustomerRefusedButton> {
  CustomerRefusedResult? _answer;
  bool _sending = false;

  Future<void> _tap() async {
    final l10n = AppLocalizations.of(context);
    final note = await showDialog<String>(
      context: context,
      builder: (_) => const CustomerRefusedDialog(),
    );
    if (note == null || !mounted) return; // dismissed: nothing was sent

    setState(() => _sending = true);
    CustomerRefusedResult result;
    try {
      result = await widget.onReport(note.isEmpty ? null : note);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.customerRefusedFailed)),
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (result.recorded || result.alreadyReported || result.deliveryProven) {
        _answer = result;
      }
    });
    if (_answer == null) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.customerRefusedFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final answer = _answer;
    if (answer != null) {
      if (answer.deliveryProven) {
        return _AnswerLine(
          icon: Icons.verified_outlined,
          color: AppColors.warningTextLight,
          text: l10n.customerRefusedDeliveryProven,
        );
      }
      if (answer.captainFeeHeld) {
        // Recorded, and the fee is waiting on a decision. Same line, same
        // surface; what changes is that it no longer says the money is his.
        return _AnswerLine(
          icon: Icons.hourglass_empty,
          color: AppColors.warningTextLight,
          text: l10n.customerRefusedFeeHeld,
        );
      }
      return _AnswerLine(
        icon: Icons.check_circle_outline,
        color: AppColors.successLight,
        text: answer.recorded
            ? l10n.customerRefusedRecorded
            : l10n.customerRefusedAlready,
      );
    }
    return TextButton(
      onPressed: widget.busy || _sending ? null : _tap,
      child: Text(l10n.customerRefusedAction),
    );
  }
}

/// Asks for the optional note. Returns the trimmed note, or null when the
/// captain backs out.
class CustomerRefusedDialog extends StatefulWidget {
  const CustomerRefusedDialog({super.key});

  @override
  State<CustomerRefusedDialog> createState() => _CustomerRefusedDialogState();
}

class _CustomerRefusedDialogState extends State<CustomerRefusedDialog> {
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.customerRefusedTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.customerRefusedBody),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLines: 2,
              // The server refuses anything longer, so the field never offers it.
              maxLength: 300,
              decoration: InputDecoration(
                hintText: l10n.customerRefusedNoteHint,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_note.text.trim()),
          child: Text(l10n.confirm),
        ),
      ],
    );
  }
}

class _AnswerLine extends StatelessWidget {
  const _AnswerLine({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(color: color, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
