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

/// The store's fulfillment type (672) as the admin merchants list already
/// carries it, or null when the row does not say.
///
/// This used to be a direct select on public.merchants with an empty catch,
/// which returned nothing (authenticated has no SELECT there) and then fell
/// back to 'delivery' - a confident wrong answer for a store that ships.
/// Absence now stays absent, so the dialog can say the setting is unavailable
/// instead of showing a value nobody read.
String? merchantFulfillmentType(Map<String, dynamic> merchant) {
  final raw = merchant['fulfillment_type'];
  if (raw is! String) return null;
  final value = raw.trim();
  if (value != 'delivery' && value != 'shipping') return null;
  return value;
}

/// The numeric policy fields this admin actually changed, as the parameters the
/// 592 RPC takes, or an empty map when nothing numeric changed.
///
/// The dialog prefills all three from the row, and the 592 RPC writes every
/// non-null field it is handed, so sending the prefilled values back would
/// overwrite a fee, a minimum or a delivery time somebody else edited in
/// between. A null means "leave it" to that RPC, so the safe parameter set is
/// the changed one and only the changed one.
Map<String, Object> changedDeliveryPolicyFields({
  required Map<String, Object>? parsed,
  required Map<String, dynamic> merchant,
  required String feeText,
  required String minOrderText,
  required String minutesText,
}) {
  if (parsed == null) return const {};
  final typed = <String, String>{
    'p_delivery_fee': feeText.trim(),
    'p_min_order': minOrderText.trim(),
    'p_delivery_time_min': minutesText.trim(),
  };
  final before = <String, String>{
    'p_delivery_fee': _initial(merchant['delivery_fee']),
    'p_min_order': _initial(merchant['min_order']),
    'p_delivery_time_min': _initial(merchant['delivery_time_min']),
  };
  return <String, Object>{
    for (final entry in parsed.entries)
      if (typed[entry.key] != before[entry.key]) entry.key: entry.value,
  };
}

class _PolicyDialog extends StatefulWidget {
  const _PolicyDialog({required this.merchant, this.fulfillmentType});
  final Map<String, dynamic> merchant;

  /// The store's current fulfillment type (672), or null when the row does not
  /// say. Null renders an explicit unavailable line: the selector is hidden
  /// because there is nothing to flip, and the dialog must not imply a value.
  final String? fulfillmentType;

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

  // 672: the owner flips the store between delivery and shipping himself.
  late String? _fulfillmentType = widget.fulfillmentType;
  late final String? _fulfillmentTypeInitial = widget.fulfillmentType;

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
    padding: const EdgeInsets.only(top: 24),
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
          if (_fulfillmentType == null) ...[
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.fulfillmentTypeLabel,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                Text(
                  l10n.unavailable,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
          if (_fulfillmentType != null) ...[
            const SizedBox(height: 24),
            DropdownButtonFormField<String>(
              initialValue: _fulfillmentType,
              decoration: InputDecoration(
                labelText: l10n.fulfillmentTypeLabel,
                helperText: l10n.fulfillmentTypeHelper,
                helperMaxLines: 3,
                contentPadding: const EdgeInsetsDirectional.fromSTEB(
                  16,
                  22,
                  16,
                  14,
                ),
              ),
              items: [
                DropdownMenuItem(
                  value: 'delivery',
                  child: Text(l10n.fulfillmentTypeDelivery),
                ),
                DropdownMenuItem(
                  value: 'shipping',
                  child: Text(l10n.fulfillmentTypeShipping),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _fulfillmentType = v);
              },
            ),
          ],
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
            final typeChanged =
                _fulfillmentType != null &&
                _fulfillmentType != _fulfillmentTypeInitial;
            if (b.fee ||
                b.minOrder ||
                b.minutes ||
                (p == null && !typeChanged)) {
              setState(() => bad = b);
              return;
            }
            // Send only what this admin actually changed: re-sending the
            // prefilled values would overwrite a concurrent edit, and a
            // type-only edit then makes exactly one call, the type one.
            final changed = changedDeliveryPolicyFields(
              parsed: p,
              merchant: widget.merchant,
              feeText: fee.text,
              minOrderText: minOrder.text,
              minutesText: minutes.text,
            );
            final note = reason.text.trim();
            Navigator.pop(context, <String, Object>{
              ...changed,
              if (typeChanged) 'p_fulfillment_type': _fulfillmentType!,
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
  final client = ref.read(supabaseClientProvider);
  // 672: the store's fulfillment type feeds the dialog's selector, and the row
  // this dialog was opened from already carries it: the admin merchants list
  // comes from admin_list_merchants, which is admin-gated and returns SETOF
  // public.merchants. Nothing here reads the table directly.
  final fulfillmentType = merchantFulfillmentType(merchant);
  if (!context.mounted) return;
  final params = await showDialog<Map<String, Object>>(
    context: context,
    builder: (_) =>
        _PolicyDialog(merchant: merchant, fulfillmentType: fulfillmentType),
  );
  if (params == null || !context.mounted) return;
  // Nothing changed is its own answer: not a save, not a failure. A reason on
  // its own is not a change - the 592 RPC refuses it - so claiming a save here
  // would report a write that did not happen.
  final typeChanged = params['p_fulfillment_type'] != null;
  final policyChanged = params.keys.any(
    (k) => k != 'p_reason' && k != 'p_fulfillment_type',
  );
  if (!typeChanged && !policyChanged) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.merchantDeliveryPolicyNoChanges)),
      );
    }
    return;
  }
  try {
    // The type flips through its own gated RPC (672); the numeric policy
    // fields keep the 592 one.
    final newType = params.remove('p_fulfillment_type');
    if (newType != null) {
      await client.rpc(
        'admin_set_merchant_fulfillment_type',
        params: {
          'p_merchant_id': merchant['id'],
          'p_fulfillment_type': newType,
          if (params['p_reason'] != null) 'p_reason': params['p_reason'],
        },
      );
    }
    // A lone p_reason is not a policy change (the 592 RPC refuses it).
    final policyParams = {...params};
    final hasPolicyField = policyParams.keys.any((k) => k != 'p_reason');
    if (hasPolicyField) {
      await client.rpc(
        'admin_update_merchant_delivery_policy',
        params: {'p_merchant_id': merchant['id'], ...policyParams},
      );
    }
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
