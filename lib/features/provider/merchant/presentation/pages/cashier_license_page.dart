import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/domain/cashier_pricing.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Why `cashier_license_issue` refused. The server owns every rule (trial once
/// per shop, paid plans platform-owner only, owner of the shop); the client
/// only turns the RPC's error code into a sentence.
enum CashierLicenseError {
  trialUsed,
  ownerOnly,
  notAllowed,
  invalidDays,
  other,
}

CashierLicenseError cashierLicenseErrorOf(Object error) {
  final text = error is PostgrestException
      ? '${error.message} ${error.details ?? ''}'
      : error.toString();
  if (text.contains('TRIAL_ALREADY_USED')) return CashierLicenseError.trialUsed;
  // PAID_PLANS_REQUIRE_OWNER is the current server refusal (1353);
  // PAID_PLANS_REQUIRE_ADMIN is the pre-1353 name, kept so an older server
  // still answers with the same sentence instead of a generic failure.
  if (text.contains('PAID_PLANS_REQUIRE_OWNER') ||
      text.contains('PAID_PLANS_REQUIRE_ADMIN')) {
    return CashierLicenseError.ownerOnly;
  }
  if (text.contains('INVALID_DAYS')) return CashierLicenseError.invalidDays;
  if (text.contains('Not authorized')) return CashierLicenseError.notAllowed;
  return CashierLicenseError.other;
}

/// 12 digits grouped 4-4-4 for reading aloud; anything else is shown as is.
String formatCashierCode(String code) {
  final digits = code.replaceAll(RegExp(r'\D'), '');
  if (digits.length != 12) return code;
  return '${digits.substring(0, 4)}-${digits.substring(4, 8)}-'
      '${digits.substring(8)}';
}

/// A lifetime plan never expires, so a day count is meaningless for it and is
/// never sent (the server would otherwise accept 1..400 and make it expire).
bool planTakesDays(String plan) => plan != 'core_lifetime';

final cashierLicensesProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, merchantId) async {
      final data = await Supabase.instance.client
          .from('cashier_licenses')
          .select('id, short_code, plan, status, pro, expires_at, created_at')
          .eq('merchant_id', merchantId)
          .order('created_at', ascending: false);
      return List<Map<String, dynamic>>.from(data as List);
    });

Future<Map<String, dynamic>> issueCashierLicense({
  required String merchantId,
  required String plan,
  int? days,
}) async {
  final res = await Supabase.instance.client.rpc(
    'cashier_license_issue',
    params: {
      'p_merchant_id': merchantId,
      'p_plan': plan,
      'p_days': days,
      'p_pro': null,
    },
  );
  return Map<String, dynamic>.from(res as Map);
}

/// Merchant route: resolves the signed-in owner's shop, then shows the page.
class MerchantCashierLicensePage extends ConsumerWidget {
  const MerchantCashierLicensePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(providerMerchantIdProvider);
    return id.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(
          title: Text(AppLocalizations.of(context).cashierLicenseTitle),
        ),
        body: Center(
          child: Text(AppLocalizations.of(context).cashierLicenseIssueFailed),
        ),
      ),
      data: (merchantId) => CashierLicensePage(merchantId: merchantId),
    );
  }
}

/// The paid-issue door is open only in admin mode for a caller the owner
/// check has positively confirmed. Anything else — merchant view, a
/// non-owner admin, an owner check still loading or failed — stays shut.
bool canIssuePaidPlan({
  required bool adminMode,
  required bool paidIssueAllowed,
}) => adminMode && paidIssueAllowed;

/// Shows a shop's cashier licenses and issues new ones. The merchant owner can
/// start the one free trial; paid plans are issued by the platform owner
/// alone, so the paid door needs [paidIssueAllowed] on top of [adminMode].
/// It defaults to false: a caller that does not pass it gets no paid door.
class CashierLicensePage extends ConsumerStatefulWidget {
  const CashierLicensePage({
    super.key,
    required this.merchantId,
    this.adminMode = false,
    this.paidIssueAllowed = false,
  });

  final String merchantId;
  final bool adminMode;
  final bool paidIssueAllowed;

  @override
  ConsumerState<CashierLicensePage> createState() => _CashierLicensePageState();
}

class _CashierLicensePageState extends ConsumerState<CashierLicensePage> {
  bool _busy = false;

  String _errorText(AppLocalizations l10n, Object e) {
    return switch (cashierLicenseErrorOf(e)) {
      CashierLicenseError.trialUsed => l10n.cashierLicenseTrialUsed,
      CashierLicenseError.ownerOnly => l10n.cashierLicenseAdminOnly,
      CashierLicenseError.notAllowed => l10n.cashierLicenseNotAllowed,
      CashierLicenseError.invalidDays => l10n.cashierLicenseInvalidDays,
      CashierLicenseError.other => l10n.cashierLicenseIssueFailed,
    };
  }

  String _statusLabel(AppLocalizations l10n, String status) => switch (status) {
    'issued' => l10n.cashierLicenseStatusIssued,
    'active' => l10n.cashierLicenseStatusActive,
    'expired' => l10n.cashierLicenseStatusExpired,
    'suspended' => l10n.cashierLicenseStatusSuspended,
    _ => status,
  };

  String _planLabel(AppLocalizations l10n, String plan) => switch (plan) {
    'trial' => l10n.cashierLicensePlanTrial,
    'core_monthly' => l10n.cashierLicensePlanMonthly,
    'core_bimonthly' => l10n.cashierLicensePlanBimonthly,
    'core_quarterly' => l10n.cashierLicensePlanQuarterly,
    'core_semiannual' => l10n.cashierLicensePlanSemiannual,
    'core_annual' => l10n.cashierLicensePlanAnnual,
    'core_lifetime' => l10n.cashierLicensePlanLifetime,
    _ => plan,
  };

  /// Plan name with the price the server publishes for it.
  ///
  /// The catalog is the only source of a number: before it loads the row shows
  /// the plan alone, a priced plan shows its price, and a plan the platform has
  /// not priced yet says the price is coming instead of guessing one.
  String _planWithPrice(
    AppLocalizations l10n,
    CashierPlanCatalog catalog,
    String plan,
  ) {
    final label = _planLabel(l10n, plan);
    if (catalog.plans.isEmpty) return label;
    final price = catalog.priceEgpFor(plan);
    return price == null
        ? l10n.cashierLicensePlanPriceSoon(label)
        : l10n.cashierLicensePlanWithPrice(label, price);
  }

  Future<void> _issue(String plan, {int? days}) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final res = await issueCashierLicense(
        merchantId: widget.merchantId,
        plan: plan,
        days: days,
      );
      ref.invalidate(cashierLicensesProvider(widget.merchantId));
      if (!mounted) return;
      await _showKey(l10n, res['license_key'] as String? ?? '');
    } catch (e) {
      if (mounted) context.showAppSnackBar(_errorText(l10n, e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showKey(AppLocalizations l10n, String code) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.cashierLicenseYourKey),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              formatCashierCode(code),
              style: Theme.of(ctx).textTheme.headlineSmall,
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(height: 12),
            Text(l10n.cashierLicenseKeyHint),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => _copy(l10n, code),
            child: Text(l10n.cashierLicenseCopy),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
          ),
        ],
      ),
    );
  }

  Future<void> _copy(AppLocalizations l10n, String code) async {
    await Clipboard.setData(
      ClipboardData(text: code.replaceAll(RegExp(r'\D'), '')),
    );
    if (mounted) context.showAppSnackBar(l10n.cashierLicenseCopied);
  }

  Future<void> _askPaidPlan() async {
    final l10n = AppLocalizations.of(context);
    // Wait for the catalog rather than reading whatever happens to be cached:
    // opening the dialog during the first fetch used to see an empty list.
    CashierPlanCatalog catalog;
    try {
      catalog = await ref.read(cashierPlanCatalogProvider.future);
    } catch (_) {
      catalog = CashierPlanCatalog.empty;
    }
    if (!mounted) return;
    final plans = catalog.issuablePlans;
    if (plans.isEmpty) {
      // Without the catalog there is no price to show and no plan list the
      // server is known to accept: refuse rather than guess.
      context.showAppSnackBar(
        l10n.cashierLicensePricesUnavailable,
        isError: true,
      );
      return;
    }
    var plan = plans.first;
    final daysController = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(l10n.cashierLicenseIssuePaid),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: plan,
                items: [
                  for (final p in plans)
                    DropdownMenuItem(
                      value: p,
                      child: Text(_planWithPrice(l10n, catalog, p)),
                    ),
                ],
                onChanged: (v) => setLocal(() => plan = v ?? plan),
              ),
              if (!planTakesDays(plan)) ...[
                const SizedBox(height: 12),
                Text(l10n.cashierLicenseNeverExpires),
              ],
              if (planTakesDays(plan)) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: daysController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: l10n.cashierLicenseDaysOptional,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.cashierLicenseIssue),
            ),
          ],
        ),
      ),
    );
    final days = planTakesDays(plan)
        ? int.tryParse(daysController.text.trim())
        : null;
    daysController.dispose();
    if (go == true && mounted) await _issue(plan, days: days);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final licenses = ref.watch(cashierLicensesProvider(widget.merchantId));
    final catalogAsync = ref.watch(cashierPlanCatalogProvider);
    final theme = Theme.of(context);
    final hasTrial = licenses.asData?.value.any((r) => r['plan'] == 'trial');
    return Scaffold(
      appBar: AppBar(title: Text(l10n.cashierLicenseTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!widget.adminMode)
            FilledButton.icon(
              onPressed: _busy || hasTrial != false
                  ? null
                  : () => _issue('trial'),
              icon: const Icon(Icons.key_rounded),
              label: Text(l10n.cashierLicenseStartTrial),
            ),
          if (canIssuePaidPlan(
            adminMode: widget.adminMode,
            paidIssueAllowed: widget.paidIssueAllowed,
          ))
            FilledButton.icon(
              onPressed: _busy ? null : _askPaidPlan,
              icon: const Icon(Icons.key_rounded),
              label: Text(l10n.cashierLicenseIssuePaid),
            ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.cashierLicensePrices,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  // Loading is not a failure: the catalog is fetched, so show a
                  // quiet loader until it answers and only say the prices are
                  // unavailable when the fetch failed or came back empty.
                  catalogAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                    error: (_, __) =>
                        Text(l10n.cashierLicensePricesUnavailable),
                    data: (loaded) => loaded.issuablePlans.isEmpty
                        ? Text(l10n.cashierLicensePricesUnavailable)
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final p in loaded.issuablePlans)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Text(_planWithPrice(l10n, loaded, p)),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          licenses.when(
            loading: () =>
                const Center(child: GenieLoader(kind: GenieKind.loaderSpin)),
            error: (e, _) => Text(l10n.cashierLicenseIssueFailed),
            data: (rows) {
              if (rows.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: Text(l10n.cashierLicenseNone)),
                );
              }
              return Column(
                children: [
                  for (final r in rows)
                    Card(
                      child: ListTile(
                        title: Text(
                          formatCashierCode(r['short_code'] as String? ?? ''),
                          style: theme.textTheme.titleMedium,
                          textDirection: TextDirection.ltr,
                        ),
                        subtitle: Text(
                          '${_planLabel(l10n, r['plan'] as String? ?? '')}'
                          ' - ${_statusLabel(l10n, r['status'] as String? ?? '')}'
                          ' - ${_expiry(l10n, r['expires_at'] as String?)}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.copy_rounded),
                          tooltip: l10n.cashierLicenseCopy,
                          onPressed: () =>
                              _copy(l10n, r['short_code'] as String? ?? ''),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  String _expiry(AppLocalizations l10n, String? iso) {
    final d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    if (d == null) return l10n.cashierLicenseNeverExpires;
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return l10n.cashierLicenseExpiresOn('${d.year}-$m-$day');
  }
}
