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
  String? error;

  @override
  void dispose() {
    fee.dispose();
    minOrder.dispose();
    minutes.dispose();
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.merchantDeliveryPolicyTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: fee,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: l10n.deliveryFee),
            ),
            TextField(
              controller: minOrder,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: l10n.minimumOrder),
            ),
            TextField(
              controller: minutes,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: l10n.deliveryTime),
            ),
            TextField(
              controller: reason,
              decoration: InputDecoration(labelText: l10n.reason),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            final p = parseDeliveryPolicy(
              fee: fee.text,
              minOrder: minOrder.text,
              minutes: minutes.text,
            );
            if (p == null) {
              setState(() => error = l10n.merchantDeliveryPolicyInvalid);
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
