import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Limits enforced by admin_update_merchant_delivery_policy (592). Checked here
/// too so the admin sees the problem inside the dialog.
const double kMaxDeliveryFee = 500;
const double kMaxMinOrder = 10000;
const int kMinDeliveryMinutes = 5;
const int kMaxDeliveryMinutes = 240;

/// Parses the three fields. Returns null when any filled field is out of range
/// or not a number; blank fields mean "leave unchanged".
Map<String, Object>? parseDeliveryPolicy({
  required String fee,
  required String minOrder,
  required String minutes,
}) {
  final out = <String, Object>{};
  if (fee.trim().isNotEmpty) {
    final v = double.tryParse(fee.trim());
    if (v == null || v < 0 || v > kMaxDeliveryFee) return null;
    out['p_delivery_fee'] = v;
  }
  if (minOrder.trim().isNotEmpty) {
    final v = double.tryParse(minOrder.trim());
    if (v == null || v < 0 || v > kMaxMinOrder) return null;
    out['p_min_order'] = v;
  }
  if (minutes.trim().isNotEmpty) {
    final v = int.tryParse(minutes.trim());
    if (v == null || v < kMinDeliveryMinutes || v > kMaxDeliveryMinutes) {
      return null;
    }
    out['p_delivery_time_min'] = v;
  }
  return out.isEmpty ? null : out;
}

/// Which of the three fields hold a value that the RPC would refuse. Blank is
/// fine (unchanged). At least one field must be filled: that is checked by the
/// caller through [parseDeliveryPolicy].
({bool fee, bool minOrder, bool minutes}) deliveryPolicyBadFields({
  required String fee,
  required String minOrder,
  required String minutes,
}) {
  bool bad(String v, double lo, double hi, {bool whole = false}) {
    if (v.trim().isEmpty) return false;
    final n = whole ? int.tryParse(v.trim()) : double.tryParse(v.trim());
    return n == null || n < lo || n > hi;
  }

  return (
    fee: bad(fee, 0, kMaxDeliveryFee),
    minOrder: bad(minOrder, 0, kMaxMinOrder),
    minutes: bad(
      minutes,
      kMinDeliveryMinutes.toDouble(),
      kMaxDeliveryMinutes.toDouble(),
      whole: true,
    ),
  );
}

String _initial(Object? v) {
  if (v is num) {
    return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  }
  return '';
}

class _PolicyDialog extends StatefulWidget {
  const _PolicyDialog({required this.merchant});
  final Map<String, dynamic> merchant;

  @override
  State<_PolicyDialog> createState() => _PolicyDialogState();
}

class _PolicyDialogState extends State<_PolicyDialog> {
  late final fee = TextEditingController(
    text: _initial(widget.merchant['delivery_fee']),
  );
  late final minOrder = TextEditingController(
    text: _initial(widget.merchant['min_order']),
  );
  late final minutes = TextEditingController(
    text: _initial(widget.merchant['delivery_time_min']),
  );
  final reason = TextEditingController();
  ({bool fee, bool minOrder, bool minutes})? bad;

  @override
  void dispose() {
    fee.dispose();
    minOrder.dispose();
    minutes.dispose();
    reason.dispose();
    super.dispose();
  }

  Widget _field(
    TextEditingController c,
    String label, {
    String? suffix,
    String? error,
    String? helper,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: TextField(
      controller: c,
      keyboardType: keyboard,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        errorText: error,
        helperText: helper,
        errorMaxLines: 3,
        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 22, 16, 14),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const money = TextInputType.numberWithOptions(decimal: true);
    return AlertDialog(
      title: Text(l10n.merchantDeliveryPolicyTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _field(
            fee,
            l10n.deliveryFee,
            suffix: l10n.currencySymbol,
            keyboard: money,
            error: bad?.fee == true
                ? l10n.merchantDeliveryPolicyRange('0', '500')
                : null,
          ),
          _field(
            minOrder,
            l10n.minimumOrder,
            suffix: l10n.currencySymbol,
            keyboard: money,
            error: bad?.minOrder == true
                ? l10n.merchantDeliveryPolicyRange('0', '10000')
                : null,
          ),
          _field(
            minutes,
            l10n.deliveryTime,
            suffix: l10n.merchantDeliveryPolicyMinutes,
            keyboard: TextInputType.number,
            error: bad?.minutes == true
                ? l10n.merchantDeliveryPolicyRange(
                    '$kMinDeliveryMinutes',
                    '$kMaxDeliveryMinutes',
                  )
                : null,
          ),
          _field(
            reason,
            l10n.reason,
            helper: l10n.merchantDeliveryPolicyReasonOptional,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            final b = deliveryPolicyBadFields(
              fee: fee.text,
              minOrder: minOrder.text,
              minutes: minutes.text,
            );
            final p = parseDeliveryPolicy(
              fee: fee.text,
              minOrder: minOrder.text,
              minutes: minutes.text,
            );
            if (b.fee || b.minOrder || b.minutes || p == null) {
              setState(() => bad = b);
              return;
            }
            final note = reason.text.trim();
            Navigator.pop(context, <String, Object>{
              ...p,
              if (note.isNotEmpty) 'p_reason': note,
            });
          },
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

Future<void> showMerchantDeliveryPolicyDialog(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> merchant,
) async {
  final l10n = AppLocalizations.of(context);
  final params = await showDialog<Map<String, Object>>(
    context: context,
    builder: (_) => _PolicyDialog(merchant: merchant),
  );
  if (params == null || !context.mounted) return;
  try {
    await ref
        .read(supabaseClientProvider)
        .rpc(
          'admin_update_merchant_delivery_policy',
          params: {'p_merchant_id': merchant['id'], ...params},
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.merchantDeliveryPolicySaved)),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.merchantDeliveryPolicyFailed)),
      );
    }
  }
}
