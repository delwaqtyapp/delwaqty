import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Limits enforced by admin_save_merchant_delivery_policy (969, same bounds as 592). Checked here
/// too so the admin sees the problem inside the dialog. The delivery fee is
/// not one of them any more: 1383 made it the fixed platform price, so the
/// dialog shows it read-only and never sends it.
const double kMaxMinOrder = 10000;
const int kMinDeliveryMinutes = 5;
const int kMaxDeliveryMinutes = 240;

/// Parses the two editable fields. Returns null when any filled field is out
/// of range or not a number. A blank field carries no value: on its own it
/// means "leave unchanged", and [clearedDeliveryPolicyFields] is what turns
/// a blank field that had a value into an explicit clear. The delivery fee
/// is the fixed platform price (1383) and is never parsed or sent.
Map<String, Object>? parseDeliveryPolicy({
  required String minOrder,
  required String minutes,
}) {
  final out = <String, Object>{};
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

/// The store's fulfillment type as the admin list row carries it.
/// admin_list_merchants returns SETOF public.merchants, so fulfillment_type
/// arrives with the row. Null when the row has no usable value (pre-673
/// server), which hides the selector.
///
/// Reading it from the row is deliberate: the dialog used to re-read it with
/// a direct select on public.merchants, which 556 refuses for authenticated
/// (only the id column is granted there), so that read always failed, the
/// catch swallowed it and no admin could flip a store's type.
String? fulfillmentTypeFromMerchant(Map<String, dynamic> merchant) {
  final v = merchant['fulfillment_type'];
  return v == 'delivery' || v == 'shipping' ? v as String : null;
}

/// The fields the admin blanked that had a value when the dialog opened.
///
/// A blank field cannot mean "clear" by itself: the RPC reads a NULL parameter
/// as "leave unchanged" (969), which is why clearing used to be silently
/// ignored and the screen still said the whole policy was saved. The explicit
/// list is how the dialog says "remove this", and the server refuses a name it
/// does not know instead of ignoring it.
List<String> clearedDeliveryPolicyFields({
  required String minOrder,
  required String minutes,
  required String initialMinOrder,
  required String initialMinutes,
}) {
  bool cleared(String now, String before) =>
      before.trim().isNotEmpty && now.trim().isEmpty;
  return [
    if (cleared(minOrder, initialMinOrder)) 'min_order',
    if (cleared(minutes, initialMinutes)) 'delivery_time_min',
  ];
}

/// Which of the two editable fields hold a value that the RPC would refuse.
/// Blank is fine (unchanged). At least one field must be filled: that is
/// checked by the caller through [parseDeliveryPolicy].
({bool minOrder, bool minutes}) deliveryPolicyBadFields({
  required String minOrder,
  required String minutes,
}) {
  bool bad(String v, double lo, double hi, {bool whole = false}) {
    if (v.trim().isEmpty) return false;
    final n = whole ? int.tryParse(v.trim()) : double.tryParse(v.trim());
    return n == null || n < lo || n > hi;
  }

  return (
    minOrder: bad(minOrder, 0, kMaxMinOrder),
    minutes: bad(
      minutes,
      kMinDeliveryMinutes.toDouble(),
      kMaxDeliveryMinutes.toDouble(),
      whole: true,
    ),
  );
}

/// What the save RPC's answer means.
///
/// THE DEFAULT IS REFUSAL. The first cut of this branched on "the blocked list is non-empty" and
/// fell through to the success snackbar for everything else, so every refusal shape except one -
/// `ok:false` with an empty list, another code, no code at all, names that are all blank - told
/// the admin the delivery terms had been saved. That is the defect this change exists to close,
/// reproduced one layer up: a check that reads as a check and does not look at the thing. So
/// anything that is not a clear `ok:true` is a refusal, and a payload that cannot be parsed is a
/// refusal too. Success has to be proven by the payload, never assumed by falling through.
class DeliveryPolicySaveOutcome {
  const DeliveryPolicySaveOutcome._(this.saved, this.blockedStoreNames);

  /// The server said ok, and said it with the only value that counts.
  const DeliveryPolicySaveOutcome.saved() : this._(true, const <String>[]);

  /// Anything else. The names may be empty - a refusal that does not say which stores is still a
  /// refusal, and it must not be shown as a save.
  const DeliveryPolicySaveOutcome.refused(List<String> blockedStoreNames)
      : this._(false, blockedStoreNames);

  final bool saved;
  final List<String> blockedStoreNames;
}

/// Reads the answer. `ok` is present in both branches of both server doors (1408), and only
/// `true` means saved.
DeliveryPolicySaveOutcome deliveryPolicySaveOutcome(Object? payload) {
  if (payload is! Map) {
    return const DeliveryPolicySaveOutcome.refused(<String>[]);
  }
  if (payload['ok'] != true) {
    return DeliveryPolicySaveOutcome.refused(blockedStoreNamesFrom(payload));
  }
  return const DeliveryPolicySaveOutcome.saved();
}

/// The store names in a refusal payload, in the order the server sent them.
///
/// Empty when the payload carries no list this can read - which is a refusal with no names, not
/// a success. The server answers
/// `{ok:false, code:FULFILLMENT_CHANGE_BLOCKED, blocked:[{checkout_group_id, started_at,
/// stores:[{merchant_id, merchant_name}]}]}` when an admin tries to switch a store to shipping
/// while a basket is mid-checkout; the names are what the admin has to see, because the point of
/// the refusal is that he can wait a few minutes rather than that he did something wrong.
/// `merchant_id` is parsed and dropped: the screen shows names, and an id on screen would be a
/// detail the admin cannot act on.
List<String> blockedStoreNamesFrom(Object? payload) {
  if (payload is! Map) return const <String>[];
  final blocked = payload['blocked'];
  if (blocked is! List) return const <String>[];
  final names = <String>[];
  for (final basket in blocked) {
    if (basket is! Map) continue;
    final stores = basket['stores'];
    if (stores is! List) continue;
    for (final store in stores) {
      if (store is! Map) continue;
      final name = store['merchant_name'];
      if (name is String && name.trim().isNotEmpty && !names.contains(name)) {
        names.add(name);
      }
    }
  }
  return names;
}

/// The refusal, shown with the store names rather than as a bare failure.
///
/// A separate widget so it can be tested without a Supabase client: the dialog this
/// file otherwise shows needs one, and the sentence that matters here - which stores
/// are mid-checkout - is the content, not the plumbing.
class FulfillmentBlockedDialog extends StatelessWidget {
  const FulfillmentBlockedDialog({
    super.key,
    required this.title,
    required this.storeNames,
  });

  final String title;
  final List<String> storeNames;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // scrollable: the list has no natural end - a basket can hold every store the customer
      // touched - and a plain Column overflowed by 38px at nine long names on a 320dp screen,
      // 182px at twelve, with the action sharing the last lines. scrollable wraps title and
      // content in a scroll view and keeps the actions reachable at any count. No cap and no
      // "and N more": the admin's job here is to see which stores are blocked, and a truncation
      // would hide exactly the names he needs.
      scrollable: true,
      title: Text(title),
      content: storeNames.isEmpty
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final name in storeNames)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(name),
                  ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).okButtonLabel),
        ),
      ],
    );
  }
}

String _initial(Object? v) {
  if (v is num) {
    return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  }
  return '';
}

class _PolicyDialog extends StatefulWidget {
  const _PolicyDialog({required this.merchant, this.fulfillmentType});
  final Map<String, dynamic> merchant;

  /// The store's current fulfillment type, taken from the merchant row the
  /// admin list already returned (admin_list_merchants is SETOF merchants).
  /// Null when the row carries no usable value, i.e. a pre-673 server: the
  /// selector stays hidden then, there is nothing to flip.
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
  ({bool minOrder, bool minutes})? bad;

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

  /// Vertical space between one field and the next, scaled with the text.
  ///
  /// A constant gap does not survive a large text scale: the keeper measured
  /// 18pt at scale 1 and 12pt at scale 2 while the line height went from 16 to
  /// 32, so the gap ended up smaller than the leading inside a paragraph and a
  /// field's helper read as the next field's label. Scaling the number with the
  /// text keeps it at about one line at every scale.
  double _blockGap() => MediaQuery.textScalerOf(context).scale(20);

  /// One labelled field. The label stays a floating label: it is the pattern
  /// every other field in the app uses, and a single screen that looks
  /// different is a worse defect than a long label. A floating label cannot
  /// wrap, so a label that does not fit at text scale 2 is too long and the fix
  /// is shorter words (see minimumOrder in app_ar.arb), not a different layout.
  Widget _field(
    TextEditingController c,
    String label, {
    String? suffix,
    String? error,
    String? helper,
    TextInputType? keyboard,
    bool enabled = true,
  }) => Padding(
    padding: EdgeInsets.only(top: _blockGap()),
    child: TextField(
      controller: c,
      enabled: enabled,
      keyboardType: keyboard,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        errorText: error,
        helperText: helper,
        errorMaxLines: 4,
        // A helper may legitimately run to several lines and the dialog
        // scrolls, so the three-line cap that cut the shipping sentence is
        // gone.
        helperMaxLines: 6,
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
          // 1383: the fee is the fixed platform price. The row value is the
          // server mirror of that price; the field only displays it.
          _field(
            fee,
            l10n.deliveryFee,
            suffix: l10n.currencySymbol,
            keyboard: money,
            enabled: false,
            helper: l10n.deliveryFeeFixedPlatformHelper,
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
          if (_fulfillmentType != null) ...[
            SizedBox(height: _blockGap()),
            DropdownButtonFormField<String>(
              initialValue: _fulfillmentType,
              decoration: InputDecoration(
                labelText: l10n.fulfillmentTypeLabel,
                helperText: l10n.fulfillmentTypeHelper,
                helperMaxLines: 6,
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
              minOrder: minOrder.text,
              minutes: minutes.text,
            );
            final p = parseDeliveryPolicy(
              minOrder: minOrder.text,
              minutes: minutes.text,
            );
            final cleared = clearedDeliveryPolicyFields(
              minOrder: minOrder.text,
              minutes: minutes.text,
              initialMinOrder: _initial(widget.merchant['min_order']),
              initialMinutes: _initial(widget.merchant['delivery_time_min']),
            );
            final typeChanged =
                _fulfillmentType != null &&
                _fulfillmentType != _fulfillmentTypeInitial;
            if (b.minOrder ||
                b.minutes ||
                (p == null && cleared.isEmpty && !typeChanged)) {
              setState(() => bad = b);
              return;
            }
            final note = reason.text.trim();
            Navigator.pop(context, <String, Object>{
              ...?p,
              if (cleared.isNotEmpty) 'p_clear_fields': cleared,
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
  // 672/969: the store's fulfillment type comes from the row this dialog was
  // handed, not from a second read (see fulfillmentTypeFromMerchant).
  final fulfillmentType = fulfillmentTypeFromMerchant(merchant);
  final params = await showDialog<Map<String, Object>>(
    context: context,
    builder: (_) =>
        _PolicyDialog(merchant: merchant, fulfillmentType: fulfillmentType),
  );
  if (params == null || !context.mounted) return;
  try {
    // 969: one RPC applies the type and the numeric fields in a single
    // transaction, so a failure leaves nothing applied and the failure
    // message below is true. (A lone p_reason is not a change; the server
    // refuses it as 'Nothing to change'.) 1014: p_clear_fields carries the
    // fields the admin blanked, because a NULL parameter means unchanged.
    //
    // 1408: the fulfillment-type refusal is a RETURNED PAYLOAD, not a thrown
    // error, so the answer has to be read. Before this, the result was
    // discarded and every refusal the server could return was read as success -
    // the admin was told the delivery terms were saved when the type had not
    // changed. That is why the defect was invisible from the screen: the screen
    // never looked.
    final answer = await client.rpc(
      'admin_save_merchant_delivery_policy',
      params: {'p_merchant_id': merchant['id'], ...params},
    );
    final outcome = deliveryPolicySaveOutcome(answer);
    if (!outcome.saved) {
      if (context.mounted) {
        await showDialog<void>(
          context: context,
          builder: (_) => FulfillmentBlockedDialog(
            title: l10n.merchantDeliveryPolicyFailed,
            storeNames: outcome.blockedStoreNames,
          ),
        );
      }
      return;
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
