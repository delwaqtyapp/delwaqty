import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Who is looking at the obligations: the shop that may grant the extra
/// hour, or the captain who may ask for it.
enum RemittanceActor { merchant, driver }

/// Every refusal code 749's two extension RPCs can return, as a sentence.
/// An unknown code gets the generic line - never a success message.
String remittanceExtensionErrorText(BuildContext context, Object? error) {
  final l = AppLocalizations.of(context);
  return switch (error) {
    DirectPaymentException(code: 'NO_PENDING_REQUEST') =>
      l.remittanceExtNoPendingRequest,
    DirectPaymentException(code: 'OBLIGATION_OVERDUE') =>
      l.remittanceExtOverdueRefusal,
    DirectPaymentException(code: 'EXTENSION_ALREADY_REQUESTED_TODAY') =>
      l.remittanceExtAlreadyRequestedToday,
    DirectPaymentException(code: 'NOT_FOUND') => l.remittanceExtNotFound,
    DirectPaymentException(code: 'INVALID_STATE') =>
      l.remittanceExtInvalidState,
    DirectPaymentException(code: 'NOT_A_MERCHANT') =>
      l.remittanceExtNotMerchant,
    DirectPaymentException(code: 'NOT_A_DRIVER') => l.remittanceExtNotDriver,
    DirectPaymentException(code: 'UNAUTHENTICATED') =>
      l.remittanceExtUnauthenticated,
    _ => l.remittanceExtFailed,
  };
}

/// Open cash obligations and the owner's one-hour extension: the captain
/// hands the shop's cash over within two hours, and may ask for one more
/// hour, which only the shop can grant (749). The captain's ask and the
/// shop's grant both live here, on 854's obligation lists, so each side
/// sees the same rows the server sees - amount, deadline, and whether a
/// request is already pending.
///
/// Shows nothing when there are no open obligations, and a retry line when
/// loading failed: a failed read is never drawn as "nothing owed".
class RemittanceObligationsSection extends ConsumerStatefulWidget {
  const RemittanceObligationsSection({
    super.key,
    required this.actor,
    this.merchantId,
  });
  final RemittanceActor actor;

  /// Shop scope on the wallet page. The server already scopes the list to
  /// the caller's shop; this only names which shop the page is showing.
  final String? merchantId;
  @override
  ConsumerState<RemittanceObligationsSection> createState() =>
      RemittanceObligationsSectionState();
}

class RemittanceObligationsSectionState
    extends ConsumerState<RemittanceObligationsSection> {
  List<OpenObligation> _items = const [];
  bool _busy = false, _failed = false, _loaded = false;

  /// Which account the visible rows belong to, and the latest load's
  /// generation - the same guard as the handoffs section: financial rows
  /// for one account must never be shown to another.
  String? _itemsUid;
  int _gen = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Public so a parent page refreshing its own data refreshes these too.
  Future<void> reload() => _load();

  Future<void> _load() async {
    final gen = ++_gen;
    final api = ref.read(directPaymentsApiProvider);
    final uid = api.currentUserId;
    if (uid != _itemsUid && _itemsUid != null && mounted) {
      setState(() {
        _items = const [];
        _itemsUid = null;
        _loaded = false;
      });
    }
    try {
      final items = widget.actor == RemittanceActor.merchant
          ? await api.merchantObligations(merchantId: widget.merchantId)
          : await api.captainObligations();
      if (!mounted || gen != _gen || uid != api.currentUserId) return;
      setState(() {
        _items = items;
        _itemsUid = uid;
        _failed = false;
        _loaded = true;
      });
    } catch (_) {
      if (mounted && gen == _gen) {
        setState(() {
          _failed = true;
          _loaded = true;
        });
      }
    }
  }

  String _dueText(BuildContext context, OpenObligation o) {
    final l = AppLocalizations.of(context);
    final due = DateFormat('dd/MM HH:mm').format(o.dueAt.toLocal());
    final minutes = o.minutesUntilDue;
    if (o.overdue) return l.remittanceDueOverdue(due);
    if (minutes == null) return l.remittanceDueBy(due);
    return l.remittanceDueByMinutes(due, minutes);
  }

  Future<void> _act(OpenObligation o) async {
    final l = AppLocalizations.of(context);
    final merchant = widget.actor == RemittanceActor.merchant;
    final detail =
        '${o.orderRef} · ${l.amountWithCurrency(o.amount.toStringAsFixed(2), l.currencySymbol)}';
    final confirmed = await directConfirm(
      context,
      merchant
          ? l.remittanceExtGrantConfirmTitle
          : l.remittanceExtRequestConfirmTitle,
      merchant
          ? l.remittanceExtGrantConfirmBody
          : l.remittanceExtRequestConfirmBody,
      detail: detail,
    );
    if (!confirmed || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      final api = ref.read(directPaymentsApiProvider);
      if (merchant) {
        await api.grantRemittanceExtension(o.id);
      } else {
        await api.requestRemittanceExtension(o.id);
      }
      if (mounted) {
        context.showAppSnackBar(
          merchant ? l.remittanceExtGranted : l.remittanceExtRequestSent,
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          remittanceExtensionErrorText(context, e),
          isError: true,
        );
        // The obligation may have changed on the other side: show the
        // real state, not the row that was just refused.
        await _load();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final uidNow = ref.read(directPaymentsApiProvider).currentUserId;
    if (_itemsUid != null && uidNow != _itemsUid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
      return const SizedBox.shrink();
    }
    if (_failed) {
      return Card(
        margin: const EdgeInsetsDirectional.only(bottom: AppSpacing.md),
        child: ListTile(
          title: Text(l.remittanceObligationsLoadFailed),
          trailing: TextButton(onPressed: _load, child: Text(l.retry)),
        ),
      );
    }
    if (!_loaded || _items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final merchant = widget.actor == RemittanceActor.merchant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          merchant ? l.remittanceCashWithCaptain : l.remittanceCashToHandShop,
          textAlign: TextAlign.start,
          style: theme.textTheme.titleSmall?.copyWith(
            fontFamily: theme.textTheme.bodyMedium?.fontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          merchant ? l.remittanceCashMerchantHint : l.remittanceCashDriverHint,
          textAlign: TextAlign.start,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: theme.textTheme.bodyMedium?.fontFamily,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        for (final o in _items)
          Card(
            margin: const EdgeInsetsDirectional.only(bottom: AppSpacing.md),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.md),
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (o.orderRef.isNotEmpty)
                    Text(
                      isolateLtr(o.orderRef),
                      style: theme.textTheme.titleMedium,
                    ),
                  if (o.counterpartName.isNotEmpty)
                    Text(
                      merchant
                          ? l.remittanceCaptainName(o.counterpartName)
                          : l.remittanceShopName(o.counterpartName),
                    ),
                  Text(
                    isolateLtr(
                      l.amountWithCurrency(
                        o.amount.toStringAsFixed(2),
                        l.currencySymbol,
                      ),
                    ),
                  ),
                  Text(
                    _dueText(context, o),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: o.overdue ? theme.colorScheme.error : null,
                      fontWeight: o.overdue ? FontWeight.w700 : null,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (o.overdue)
                    Text(
                      merchant
                          ? l.remittanceOverdueMerchant
                          : l.remittanceOverdueDriver,
                    )
                  else if (merchant && !o.extensionPending)
                    Text(l.remittanceExtNotRequested)
                  else if (!merchant && o.extensionPending)
                    Text(l.remittanceExtWaitingShop)
                  else ...[
                    if (merchant) Text(l.remittanceExtCaptainAsked),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(AppSpacing.d48),
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: AppSpacing.lg,
                          vertical: AppSpacing.md,
                        ),
                        textStyle: TextStyle(
                          fontFamily: theme.textTheme.bodyMedium?.fontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _busy ? null : () => _act(o),
                      child: Text(
                        merchant
                            ? l.remittanceExtGrantButton
                            : l.remittanceExtRequestButton,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }
}
