import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Today's mobile-POS sales for one shop, newest first (G2-01 history).
///
/// Reads `pos_sales` directly: the owner-only SELECT policy
/// (`pos_sales_select_merchant`) is what makes this list visible to the
/// shop owner and nobody else. No new RPC and no migration.
///
/// Read-only for now: the void button (returns flow) arrives with the
/// receipt+void PR, after money fix 692 merges (PMO D2 sequences returns
/// after 692). Reopening the sheet re-reads the list.
class PosSalesHistorySheet extends StatefulWidget {
  const PosSalesHistorySheet({
    super.key,
    required this.merchantId,
    this.loadSales,
  });

  final String merchantId;

  /// Test seam: defaults to the live `pos_sales` read below.
  final Future<List<Map<String, dynamic>>> Function()? loadSales;

  @override
  State<PosSalesHistorySheet> createState() => _PosSalesHistorySheetState();
}

class _PosSalesHistorySheetState extends State<PosSalesHistorySheet> {
  late final Future<List<Map<String, dynamic>>> _salesFuture;

  @override
  void initState() {
    super.initState();
    _salesFuture = (widget.loadSales ?? _loadTodaySales)();
  }

  Future<List<Map<String, dynamic>>> _loadTodaySales() async {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final rows = await Supabase.instance.client
        .from('pos_sales')
        .select('id, total_amount, payment_method, status, created_at')
        .eq('merchant_id', widget.merchantId)
        .gte('created_at', startOfDay.toUtc().toIso8601String())
        .order('created_at', ascending: false);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.d16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.posSalesHistory,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.d12),
            Flexible(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _salesFuture,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.hasError || !snap.hasData) {
                    return Center(child: Text(l10n.somethingWentWrong));
                  }
                  final rows = snap.data!;
                  if (rows.isEmpty) {
                    return Center(child: Text(l10n.posNoSalesToday));
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      final voided = row['status'] == 'voided';
                      final createdAt = DateTime.tryParse(
                        (row['created_at'] ?? '').toString(),
                      );
                      return ListTile(
                        title: Text(
                          '${((row['total_amount'] as num?) ?? 0).toStringAsFixed(2)} '
                          '${l10n.currencySymbol}',
                        ),
                        subtitle: Text(
                          '${posSaleMethodLabel(l10n, (row['payment_method'] ?? 'cash').toString())} · '
                          '${voided ? l10n.posSaleVoided : l10n.posSaleComplete}'
                          '${createdAt == null ? '' : ' · ${posSaleHistoryTimeLabel(createdAt)}'}',
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Payment-method label for a `pos_sales` row, Arabic-first like the till.
String posSaleMethodLabel(AppLocalizations l10n, String method) {
  return switch (method) {
    'instapay' => l10n.instapay,
    'vodafone_cash' => l10n.posVodafoneCash,
    _ => l10n.cash,
  };
}

/// 'HH:mm' label for a sale time, e.g. 15:05.
String posSaleHistoryTimeLabel(DateTime when) {
  final t = when.toLocal();
  return '${t.hour}:${t.minute.toString().padLeft(2, '0')}';
}
