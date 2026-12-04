import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// What the merchant is owed, in one place (R4-M02, 730).
///
/// Before this screen the commission of a delivered cash order was recorded
/// in platform_commissions but visible nowhere: the prepaid wallet only
/// posts direct-transfer orders and the platform ledger only credits
/// platform-model merchants. This page reads the read-only aggregate RPC
/// my_merchant_entitlements and shows the net due, from whom, and what is
/// already credited or settled, order by order.
class MerchantEntitlementsPage extends ConsumerStatefulWidget {
  const MerchantEntitlementsPage({super.key, this.merchantId});
  final String? merchantId;
  @override
  ConsumerState<MerchantEntitlementsPage> createState() =>
      _MerchantEntitlementsPageState();
}

class _MerchantEntitlementsPageState
    extends ConsumerState<MerchantEntitlementsPage> {
  MerchantEntitlements? _data;
  bool _loading = true;
  Object? _error;
  String? _merchantId;

  @override
  void initState() {
    super.initState();
    tzdata.initializeTimeZones();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _merchantId =
          widget.merchantId ??
          await ref.read(providerMerchantIdProvider.future);
      if (_merchantId == null || _merchantId!.isEmpty) {
        throw const DirectPaymentException('NO_MERCHANT');
      }
      final data = await ref
          .read(directPaymentsApiProvider)
          .entitlements(merchantId: _merchantId);
      if (mounted) setState(() => _data = data);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _date(DateTime d) => DateFormat(
    'dd/MM/yyyy HH:mm',
    'en',
  ).format(tz.TZDateTime.from(d, tz.getLocation('Africa/Cairo')));

  String _money(AppLocalizations l, num v) => isolateLtr(
    l.amountWithCurrency(v.abs().toStringAsFixed(2), l.currencySymbol),
  );

  String _kind(AppLocalizations l, String k) => switch (k) {
    'topup' => l.walletKindTopup,
    'commission' => l.walletKindCommission,
    'delivery_commission' => l.walletKindDelivery,
    'commission_reversal' ||
    'delivery_commission_reversal' => l.walletKindReversal,
    _ => l.walletKindAdjust,
  };

  Widget _amountRow(AppLocalizations l, String label, num amount) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: AppSpacing.sm),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
          Text(
            _money(l, amount),
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final d = _data;
    final font = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.entitlementsTitle, style: TextStyle(fontFamily: font)),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: l.refresh,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || d == null
          ? ErrorState(message: directErrorText(l, _error), onRetry: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.entitlementsNetDue,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            _money(l, d.totals.netDue),
                            style: AppTextStyles.price,
                          ),
                          _amountRow(
                            l,
                            l.entitlementsDueFromDrivers,
                            d.totals.dueDrivers,
                          ),
                          _amountRow(
                            l,
                            l.entitlementsDueFromPlatform,
                            d.totals.duePlatform,
                          ),
                          _amountRow(
                            l,
                            l.entitlementsCredited,
                            d.totals.credited,
                          ),
                          _amountRow(
                            l,
                            l.entitlementsCommissionRecorded,
                            d.totals.commissionTotal,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Card(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.entitlementsPrepaidTitle,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            _money(l, d.prepaidBalance),
                            style: AppTextStyles.price,
                          ),
                          if (d.prepaidLedger.isEmpty)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                top: AppSpacing.sm,
                              ),
                              child: Text(l.walletLedgerEmpty),
                            ),
                          for (final e in d.prepaidLedger)
                            ListTile(
                              contentPadding: EdgeInsetsDirectional.zero,
                              title: Text(_kind(l, e.kind)),
                              subtitle: Text(
                                '${e.amount < 0 ? '-' : '+'}${_money(l, e.amount)}\n${e.orderRef.isEmpty ? '' : '${isolateLtr(e.orderRef)}  '}${isolateLtr(_date(e.createdAt))}',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Card(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.entitlementsPlatformTitle,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            _money(l, d.platformBalance),
                            style: AppTextStyles.price,
                          ),
                          if (d.platformEntries.isEmpty)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                top: AppSpacing.sm,
                              ),
                              child: Text(l.walletLedgerEmpty),
                            ),
                          for (final e in d.platformEntries)
                            ListTile(
                              contentPadding: EdgeInsetsDirectional.zero,
                              title: Text(
                                (e.description?.trim().isNotEmpty ?? false)
                                    ? e.description!.trim()
                                    : e.isCredit
                                    ? l.entitlementsLedgerCredit
                                    : l.entitlementsLedgerDebit,
                              ),
                              subtitle: Text(
                                '${e.isCredit ? '+' : '-'}${_money(l, e.amount)}\n${e.orderRef.isEmpty ? '' : '${isolateLtr(e.orderRef)}  '}${isolateLtr(_date(e.createdAt))}',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        context.push('/merchant-dashboard/payouts'),
                    icon: const Icon(Icons.account_balance_outlined),
                    label: Text(l.entitlementsViewPayouts),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    l.entitlementsOrdersTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (d.orders.isEmpty) Text(l.entitlementsNoOrders),
                  for (final o in d.orders)
                    ListTile(
                      contentPadding: EdgeInsetsDirectional.zero,
                      title: Text(
                        '${l.entitlementsOrder} ${isolateLtr(o.orderRef)}',
                      ),
                      subtitle: Text(
                        '${l.entitlementsGross} ${_money(l, o.gross)} · '
                        '${l.entitlementsCommission} ${_money(l, o.commission)} · '
                        '${l.entitlementsNet} ${_money(l, o.net)}\n'
                        '${isolateLtr(_date(o.createdAt))}',
                      ),
                      trailing: Text(
                        o.isDue ? l.entitlementsDue : l.entitlementsSettled,
                        style: AppTextStyles.labelSmall.copyWith(
                          color: o.isDue
                              ? AppColors.warningLight
                              : AppColors.successLight,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
