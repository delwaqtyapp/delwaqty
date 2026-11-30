import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class MerchantDirectDuesPage extends ConsumerStatefulWidget {
  const MerchantDirectDuesPage({super.key, this.merchantId});
  final String? merchantId;
  @override
  ConsumerState<MerchantDirectDuesPage> createState() =>
      _MerchantDirectDuesPageState();
}

class _MerchantDirectDuesPageState
    extends ConsumerState<MerchantDirectDuesPage> {
  List<DirectFeeDue> _dues = [];
  bool _loading = true, _busy = false;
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
      if (_merchantId == null || _merchantId!.isEmpty)
        throw const DirectPaymentException('NO_MERCHANT');
      final dues = await ref
          .read(directPaymentsApiProvider)
          .dues(merchantId: _merchantId);
      if (mounted) setState(() => _dues = dues);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _mark(DirectFeeDue due) async {
    final l = AppLocalizations.of(context);
    if (_busy ||
        !await directConfirm(
          context,
          l.directMarkDue,
          l.directMarkDueConfirm,
        ) ||
        !mounted)
      return;
    setState(() => _busy = true);
    try {
      await ref.read(directPaymentsApiProvider).markDuePaid(due.orderId);
      if (mounted) await _load();
    } catch (e) {
      if (mounted)
        context.showAppSnackBar(directErrorText(l, e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          l.directDuesShort,
          style: TextStyle(
            fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _busy || _loading ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: l.refresh,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? ErrorState(message: directErrorText(l, _error), onRetry: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                children: [
                  Text(l.directDuesHelp),
                  const SizedBox(height: AppSpacing.lg),
                  if (_dues.isEmpty)
                    AppEmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: l.directDuesEmpty,
                      message: l.directDuesHelp,
                    ),
                  for (final due in _dues)
                    Card(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              isolateLtr(due.orderRef),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              isolateLtr(
                                l.amountWithCurrency(
                                  due.amount.toStringAsFixed(2),
                                  l.currencySymbol,
                                ),
                              ),
                              style: AppTextStyles.price,
                            ),
                            Text(switch (due.status) {
                              'open' => l.directDueOpen,
                              'merchant_marked_paid' => l.directDueMarked,
                              'settled' => l.directDueSettled,
                              'waived' => l.directDueWaived,
                              _ => l.directDisputed,
                            }),
                            Text(
                              '${l.directDueDate}: ${DateFormat('dd/MM/yyyy', 'en').format(tz.TZDateTime.from(due.dueAt, tz.getLocation('Africa/Cairo')))}',
                            ),
                            if (due.status == 'open')
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, AppSpacing.d48),
                                ),
                                onPressed: _busy ? null : () => _mark(due),
                                child: Text(
                                  l.directMarkDue,
                                  style: TextStyle(
                                    fontFamily: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.fontFamily,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
