import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/core/utils/cairo_calendar.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The range the merchant picked. The server reads the range; the app never
/// filters a day's receipts itself.
enum SupplyReceiptsRange { today, month, all }

/// The tile that opens a receipt row: the method's colour and the first letter
/// of its own label, so a shopkeeper scanning the list sees how the money came
/// before reading a word. 'unknown' gets a neutral tile and its own letter -
/// it must not look like cash at a glance any more than it reads like it.
({Color bg, Color fg, String letter}) supplyReceiptsTile(
  MerchantReceipt r,
  AppLocalizations l,
) {
  final label = supplyReceiptsMethodLabel(r, l);
  final letter = label.isEmpty ? '؟' : label.characters.first;
  return switch (r.method) {
    'cash' => (
      bg: const Color(0xFFDCF5E4),
      fg: const Color(0xFF1B7F45),
      letter: letter,
    ),
    'vodafone_cash' => (
      bg: const Color(0xFFFDE2E4),
      fg: const Color(0xFFC8102E),
      letter: letter,
    ),
    'instapay' => (
      bg: const Color(0xFFEDE4FB),
      fg: const Color(0xFF6A3FC8),
      letter: letter,
    ),
    _ => (
      bg: const Color(0xFFEDEDED),
      fg: const Color(0xFF5F5F5F),
      letter: letter,
    ),
  };
}

/// A receipt's time as the mockup writes it: 24-hour, no am/pm marker. The
/// mockup reads 05:40, and a suffix on a 24-hour clock is how eleven at night
/// gets read as eleven in the morning.
/// Both instants are read on the Cairo clock rather than the device's: 1057
/// filters on Cairo days, so a receipt the server counted as today must not be
/// dated yesterday because the phone is set to another timezone. `.toLocal()`
/// did exactly that, and on a phone in Cairo it hid the bug.
String supplyReceiptsClock(DateTime at, {DateTime? now}) {
  final local = cairoTime(at);
  final ref = cairoTime(now);
  // No locale argument, on purpose. Inside a MaterialApp Flutter's own
  // localization delegates initialize intl's date data, so a qualified
  // DateFormat works there - but this function is also called from plain unit
  // tests, where that data is not loaded and a locale-qualified DateFormat
  // throws LocaleDataException. The default locale's HH is 24-hour with no
  // day-period marker, which is what the mockup writes.
  final hm = DateFormat('HH:mm').format(local);
  final sameDay =
      local.year == ref.year &&
      local.month == ref.month &&
      local.day == ref.day;
  return sameDay ? hm : '${DateFormat('dd/MM').format(local)} $hm';
}

/// A figure as a shopkeeper reads it: grouped, always two decimals.
///
/// Two decimals on every figure on this card, because money on one card must be
/// written one way. `#,##0.##` painted 12.50 as "12.5" beside a total of
/// "13,608.75", and twelve pounds fifty is not written 12.5. When the shared
/// app-wide money formatter lands this becomes a one-line swap to it; until
/// then this stays deliberately dumb and identical everywhere on the card.
String supplyReceiptsMoney(num v) => NumberFormat('#,##0.00', 'en').format(v);

/// The currency a figure is written in: the row's own when the server named
/// one, the app's symbol for the app's own currency, and the bare code
/// otherwise. A USD row printed with ج.م is a wrong number wearing the right
/// amount, and inventing a symbol for a code we do not know would be worse than
/// showing the code.
String supplyReceiptsCurrency(String? code, AppLocalizations l) {
  final c = (code ?? '').trim().toUpperCase();
  if (c.isEmpty || c == 'EGP') return l.currencySymbol;
  return c;
}

/// The method as the receipt proves it. 'unknown' is its own word and never
/// becomes cash: a counter sale's method is what the cashier chose, not what
/// cleared, and the till cannot assert a fact about money it never saw.
String supplyReceiptsMethodLabel(MerchantReceipt r, AppLocalizations l) =>
    switch (r.method) {
      'cash' => l.cash,
      'instapay' => l.instapay,
      'vodafone_cash' => l.supplyReceiptsMethodVodafoneCash,
      _ => l.unknown,
    };

/// The receipts read of 1057: money that actually reached the shop in the
/// chosen range, every figure the server's.
///
/// Three rules are enforced here rather than left to the caller, because a
/// screen that breaks one of them tells a merchant something untrue about his
/// own money:
///  * a null total renders as a dash, never as 0 - the server withholds a total
///    when the range mixes currencies or holds nothing, and 0 would say "you
///    were paid nothing";
///  * a null amount on a row renders as a dash for the same reason;
///  * 'unknown' method keeps its own label and never borrows the cash one;
///  * rows read for one range are never printed under another range's label -
///    after a failed read for اليوم, the rows still in hand answer الشهر, and
///    showing them here would be a wrong figure rather than a stale one.
class SupplyReceiptsCard extends StatelessWidget {
  const SupplyReceiptsCard({
    super.key,
    required this.receipts,
    required this.range,
    required this.onRange,
    required this.rowsRange,
    this.loading = false,
    this.error,
    this.onRetry,
  });

  final MerchantReceipts? receipts;
  final SupplyReceiptsRange range;

  /// The range [receipts] was read for; null when nothing has been read yet.
  /// Required, and nullable on purpose: a caller has to say which range its rows
  /// answer, because the card cannot tell, and the default that guesses wrong is
  /// the defect this parameter exists to prevent.
  final SupplyReceiptsRange? rowsRange;
  final ValueChanged<SupplyReceiptsRange> onRange;
  final bool loading;

  /// The failure of the last read for [range], when it failed. The rows stay on
  /// screen and this says the refresh did not happen; it never turns into the
  /// empty state, which would claim the shop was paid nothing.
  final Object? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // Only the rows that answer the range on screen.
    final r = receipts != null && rowsRange == range ? receipts : null;
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium;
    final font = body?.fontFamily;

    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l.supplyReceiptsTotalLabel,
              textAlign: TextAlign.start,
              style: theme.textTheme.titleMedium?.copyWith(fontFamily: font),
            ),
            const SizedBox(height: AppSpacing.xs),
            // The total is one figure and one currency: at 2x it used to wrap
            // the currency onto its own line and read as two things. Scale it
            // down rather than wrap it - clipping would hide the number, and
            // wrapping splits it.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                _total(l, r),
                textAlign: TextAlign.start,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontFamily: font,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              l.supplyReceiptsTotalNote,
              textAlign: TextAlign.start,
              style: body?.copyWith(
                fontFamily: font,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _RangeToggle(range: range, onRange: onRange),
            // Money a captain collected and has not handed in. Its own block,
            // below the total and outside it: a different quantity from the
            // receipts total, and one the merchant would otherwise never see.
            //
            // Absent when nothing is held. The server coalesces an empty set to
            // a zero total, so "no rows and a 0" has to draw nothing: a 0.00
            // block reads as "we checked and it is zero", which is a different
            // sentence from "there is nothing here", and only the second one is
            // true. A figure with no rows behind it is still drawn, because a
            // positive total is money the merchant can go and ask about.
            if (r != null &&
                (r.pending.isNotEmpty || (r.pendingTotal ?? 0) > 0)) ...[
              const SizedBox(height: AppSpacing.md),
              _HeldBlock(
                receipts: r,
                l: l,
                rangeLabel: supplyReceiptsRangeLabel(range, l),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.supplyReceiptsSection,
                    textAlign: TextAlign.start,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontFamily: font,
                    ),
                  ),
                ),
                if (!loading && (r?.count ?? 0) > 0)
                  Container(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(AppSpacing.md),
                    ),
                    child: Text(
                      l.supplyReceiptsCount(r!.count),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: font,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (loading)
              const Padding(
                padding: EdgeInsetsDirectional.all(AppSpacing.lg),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (r == null)
              _ReceiptsUnavailable(l: l, onRetry: onRetry)
            else if (r.isEmpty)
              _EmptyReceipts(l: l)
            else
              ...r.rows.map((row) => _ReceiptRow(receipt: row, l: l)),
            if (error != null && r != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: AppSpacing.sm),
                child: Text(
                  l.supplyReceiptsRefreshFailed,
                  textAlign: TextAlign.start,
                  style: body?.copyWith(
                    fontFamily: font,
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            if (r != null && r.mixedCurrency)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: AppSpacing.sm),
                child: Text(
                  l.supplyReceiptsTotalMixed,
                  textAlign: TextAlign.start,
                  style: body?.copyWith(
                    fontFamily: font,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            if (r?.asOf != null)
              Text(
                l.supplyReceiptsLastSync(isolateLtr(_stamp(r!.asOf!))),
                textAlign: TextAlign.start,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontFamily: font,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The server's total, or a dash. Never 0, never a sum of the rows above.
  ///
  /// While a new range is being read the figure is a dash even if the previous
  /// range's total is still in hand: 1,250 under اليوم when the merchant has
  /// just tapped الشهر is a wrong number, not a slow one.
  String _total(AppLocalizations l, MerchantReceipts? r) {
    if (loading || r == null || r.total == null) return '—';
    return l.amountWithCurrency(
      supplyReceiptsMoney(r.total!),
      supplyReceiptsCurrency(r.currency, l),
    );
  }

  String _stamp(DateTime at) => supplyReceiptsClock(at);
}

/// The words the range toggle already uses for a range. The held block names
/// its own range with those words rather than a second vocabulary: a held
/// figure that is true for today must not read like everything the captain
/// still holds.
String supplyReceiptsRangeLabel(SupplyReceiptsRange range, AppLocalizations l) {
  switch (range) {
    case SupplyReceiptsRange.today:
      return l.supplyReceiptsRangeToday;
    case SupplyReceiptsRange.month:
      return l.supplyReceiptsRangeMonth;
    case SupplyReceiptsRange.all:
      return l.supplyReceiptsRangeAll;
  }
}

class _RangeToggle extends StatelessWidget {
  const _RangeToggle({required this.range, required this.onRange});
  final SupplyReceiptsRange range;
  final ValueChanged<SupplyReceiptsRange> onRange;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final entries = <SupplyReceiptsRange, String>{
      for (final r in SupplyReceiptsRange.values)
        r: supplyReceiptsRangeLabel(r, l),
    };
    // Wrap, not Row: three chips overflow a 320 dp phone at a large text
    // scale, and a clipped choice is a range the merchant cannot pick.
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        for (final e in entries.entries)
          ChoiceChip(
            // The label carries the app font explicitly: a chip that inherits
            // the framework default renders Arabic as empty boxes.
            label: Text(
              e.value,
              style: TextStyle(
                fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
              ),
            ),
            selected: range == e.key,
            onSelected: (_) => onRange(e.key),
          ),
      ],
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({required this.receipt, required this.l});
  final MerchantReceipt receipt;
  final AppLocalizations l;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final font = theme.textTheme.bodyMedium?.fontFamily;
    // "نقدي — كابتن أحمد" and "إنستا باي — كاشير": the method, then whose hands
    // the money came out of. A counter sale names the role rather than a person,
    // because the sale row carries no name and inventing one would be a lie.
    final name = receipt.payerName?.trim();
    final payer = name != null && name.isNotEmpty
        ? l.supplyReceiptsCaptainName(name)
        : receipt.isPos
        ? l.supplyReceiptsPayerCounter
        : '';
    final title = [
      supplyReceiptsMethodLabel(receipt, l),
      payer,
    ].where((s) => s.isNotEmpty).join(' — ');

    // A counter sale is a فاتورة, an order is a طلب. The model refuses to let
    // the screen print an order number for a sale the platform never ran.
    //
    // The reference and the stamp are isolated, because both are Latin runs
    // inside an Arabic line and the bidi algorithm is free to move the
    // neutrals between them. Without the isolate "طلب #ABCD1024 • 05/03 07:40"
    // draws as "طلب #05/03": the "#" resolves towards the date, so the merchant
    // reads a date where his order number belongs, and the time can come out
    // ahead of the day. An isolate per run keeps each one whole and in the
    // order it was written.
    final ref = receipt.orderRef?.trim() ?? '';
    final refLine = ref.isEmpty
        ? l.supplyReceiptsNoReference
        : receipt.refIsOrder
        ? l.supplyReceiptsOrderRef(isolateLtr(ref))
        : l.supplyReceiptsInvoiceRef(isolateLtr(ref));

    final meta = [
      refLine,
      if (receipt.occurredAt != null) isolateLtr(_stamp(receipt.occurredAt!)),
    ].join(' • ');

    final amountText = receipt.amount == null
        ? '—'
        : l.amountWithCurrency(
            supplyReceiptsMoney(receipt.amount!),
            supplyReceiptsCurrency(receipt.currency, l),
          );
    final amountStyle = theme.textTheme.titleMedium?.copyWith(
      fontFamily: font,
      fontWeight: FontWeight.w600,
    );
    // At large text the amount stops competing with the title for the same
    // line and moves under it. A row that keeps them side by side at 2x on a
    // 320dp screen leaves the title a handful of points and paints "InstaPay"
    // as a column of letters; the number is the one thing on the row that has
    // to stay legible, so the layout gives way, not the figure.
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;

    if (stacked) {
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _MethodTile(receipt: receipt, l: l),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.start,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontFamily: font,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    textAlign: TextAlign.start,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: font,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(amountText, style: amountStyle),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _MethodTile(receipt: receipt, l: l),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.start,
                  style: theme.textTheme.titleSmall?.copyWith(fontFamily: font),
                ),
                const SizedBox(height: 2),
                Text(
                  meta,
                  textAlign: TextAlign.start,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontFamily: font,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          // Bounded even on the normal path: a five-figure amount must never
          // take the whole line away from the title beside it.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Text(amountText, style: amountStyle),
            ),
          ),
        ],
      ),
    );
  }

  String _stamp(DateTime at) => supplyReceiptsClock(at);
}

/// What the captain is still holding: money a customer paid him that has not
/// reached the shop yet.
///
/// The figure is the server's `pending_total`, never a sum computed here, and a
/// dash when the server refuses one because the held rows are in more than one
/// currency. The sentence is load-bearing: the same figure under a different
/// label would be a true number about the wrong quantity - the shop's debt to
/// the captain is the opposite direction, and the delivery-fee block on the
/// page says "still owed to you", which this is not.
class _HeldBlock extends StatelessWidget {
  const _HeldBlock({
    required this.receipts,
    required this.l,
    required this.rangeLabel,
  });

  final MerchantReceipts receipts;
  final AppLocalizations l;

  /// The range this figure is true for, in the toggle's own words. Without it
  /// the heading is silent about the range, and a total that is right for today
  /// reads like everything the captain still holds.
  final String rangeLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final font = theme.textTheme.bodyMedium?.fontFamily;
    final held = receipts.pendingTotal;
    final code = receipts.pending.isNotEmpty
        ? receipts.pending.first.currency
        : receipts.currency;

    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppSpacing.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${l.supplyReceiptsHeldHeading} · $rangeLabel',
            textAlign: TextAlign.start,
            style: theme.textTheme.titleSmall?.copyWith(fontFamily: font),
          ),
          const SizedBox(height: AppSpacing.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              held == null
                  ? '—'
                  : l.amountWithCurrency(
                      supplyReceiptsMoney(held),
                      supplyReceiptsCurrency(code, l),
                    ),
              textAlign: TextAlign.start,
              style: theme.textTheme.titleLarge?.copyWith(
                fontFamily: font,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            l.supplyReceiptsHeldNote,
            textAlign: TextAlign.start,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: font,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (held == null && receipts.pending.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: AppSpacing.xs),
              child: Text(
                l.supplyReceiptsHeldMixed,
                textAlign: TextAlign.start,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: font,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          // A held row with no collection date is counted in every range on
          // purpose, so the figure can be right and undatable at once. This says
          // which one it is rather than leaving the merchant to wonder why the
          // range did not shrink it.
          if (receipts.pending.any((p) => p.collectedAt == null))
            Padding(
              padding: const EdgeInsetsDirectional.only(top: AppSpacing.xs),
              child: Text(
                l.supplyReceiptsHeldUndated,
                textAlign: TextAlign.start,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: font,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyReceipts extends StatelessWidget {
  const _EmptyReceipts({required this.l});
  final AppLocalizations l;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final font = theme.textTheme.bodyMedium?.fontFamily;
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(AppSpacing.md),
      ),
      child: Column(
        children: [
          Text(
            l.supplyReceiptsEmptyTitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(fontFamily: font),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            l.supplyReceiptsEmptyBody,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: font,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// What the card says when it holds no rows it can trust for the range on
/// screen. It must not borrow the empty state: "no receipts" is a claim about
/// the shop's money, and this is a claim about the read.
class _ReceiptsUnavailable extends StatelessWidget {
  const _ReceiptsUnavailable({required this.l, this.onRetry});
  final AppLocalizations l;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final font = theme.textTheme.bodyMedium?.fontFamily;
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.error),
        borderRadius: BorderRadius.circular(AppSpacing.md),
      ),
      child: Column(
        children: [
          Text(
            l.supplyReceiptsRangeFailed,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(fontFamily: font),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: AppSpacing.xs),
            TextButton(
              onPressed: onRetry,
              child: Text(l.retry, style: TextStyle(fontFamily: font)),
            ),
          ],
        ],
      ),
    );
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({required this.receipt, required this.l});
  final MerchantReceipt receipt;
  final AppLocalizations l;

  @override
  Widget build(BuildContext context) {
    final tile = supplyReceiptsTile(receipt, l);
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tile.bg,
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Text(
        tile.letter,
        style: TextStyle(
          color: tile.fg,
          fontWeight: FontWeight.w700,
          fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
        ),
      ),
    );
  }
}
