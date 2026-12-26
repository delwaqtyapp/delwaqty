import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/provider/merchant/data/pos_customers_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/pos_customer_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The shop's customers and what each of them owes (آجل).
///
/// Reads `pos_customers_list` (929), which is the only place the balance is
/// computed: charges add, payments and reversals subtract. Nothing on this
/// screen recomputes a balance, so a repayment recorded on another device can
/// never make this list disagree with the server.
class MerchantCustomersPage extends ConsumerStatefulWidget {
  const MerchantCustomersPage({super.key});

  @override
  ConsumerState<MerchantCustomersPage> createState() =>
      _MerchantCustomersPageState();
}

class _MerchantCustomersPageState extends ConsumerState<MerchantCustomersPage> {
  List<PosCustomer> _customers = const [];
  bool _loading = true;
  bool _saving = false;
  Object? _error;
  String _query = '';

  // Owned by the state, not by the field: `_loading` takes the TextField out of
  // the tree and puts a fresh one back, and without this the text the shop typed
  // would vanish while `_query` kept filtering by it.
  final _search = TextEditingController();

  PosCustomersApi get _api => ref.read(posCustomersApiProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final merchantId = await ref.read(providerMerchantIdProvider.future);
      if (merchantId.isEmpty) throw const PosCustomerException('NO_MERCHANT');
      final rows = await _api.list(merchantId);
      if (mounted) setState(() => _customers = rows);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<PosCustomer> get _visible {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _customers;
    return _customers
        .where(
          (c) =>
              c.name.toLowerCase().contains(q) ||
              (c.phone ?? '').toLowerCase().contains(q),
        )
        .toList();
  }

  num get _totalOwed => _customers.fold<num>(
    0,
    (sum, c) => c.balance > 0 ? sum + c.balance : sum,
  );

  Future<void> _addCustomer() async {
    if (_saving) return;
    final draft = await showDialog<_NewCustomerDraft>(
      context: context,
      builder: (_) => const _NewCustomerDialog(),
    );
    if (draft == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final merchantId = await ref.read(providerMerchantIdProvider.future);
      await _api.create(
        merchantId: merchantId,
        name: draft.name,
        phone: draft.phone,
        notes: draft.notes,
      );
      if (!mounted) return;
      context.showAppSnackBar(AppLocalizations.of(context).posCustomerSaved);
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          posCustomerErrorText(AppLocalizations.of(context), e, saving: true),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.posCustomersTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saving ? null : _addCustomer,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text(l10n.posCustomerNew),
      ),
      body: _body(l10n),
    );
  }

  Widget _body(AppLocalizations l10n) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      // The merchant surface draws one failure one way: the genie, the
      // heading, the mapped sentence and a retry. This page had the sentence
      // and the retry but not the other two, which is what made it read as a
      // different kind of screen for the same failure.
      return ErrorState(
        art: GenieKind.error,
        title: l10n.error,
        message: posCustomerErrorText(l10n, _error!),
        onRetry: _load,
        retryLabel: l10n.retry,
      );
    }
    if (_customers.isEmpty) {
      return AppEmptyState(
        icon: Icons.people_alt_rounded,
        title: l10n.posCustomersTitle,
        message: l10n.posCustomersEmpty,
      );
    }
    final visible = _visible;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.d16,
          AppSpacing.d16,
          AppSpacing.d16,
          AppSpacing.d96,
        ),
        children: [
          _TotalCard(total: _totalOwed, count: _customers.length),
          const SizedBox(height: AppSpacing.d12),
          TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: l10n.posCustomersSearchHint,
            ),
          ),
          const SizedBox(height: AppSpacing.d12),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.d24),
              child: Text(
                l10n.noData,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          else
            ...visible.map(
              (c) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.d8),
                child: _CustomerTile(
                  customer: c,
                  onTap: () => context.push(
                    '/merchant-dashboard/customers/${c.id}',
                    extra: c,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TotalCard extends StatelessWidget {
  const _TotalCard({required this.total, required this.count});

  final num total;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.d16),
      decoration: BoxDecoration(
        color: AppColors.brandCyan.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppSpacing.d16),
      ),
      child: Row(
        children: [
          const Icon(Icons.account_balance_wallet_rounded),
          const SizedBox(width: AppSpacing.d12),
          Expanded(child: Text(l10n.posCustomerTotalOutstanding)),
          Text(
            '${_money(total)} ${l10n.egp}',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({required this.customer, required this.onTap});

  final PosCustomer customer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final owes = customer.owes;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: onTap,
        title: Text(customer.name),
        subtitle: (customer.phone ?? '').isEmpty ? null : Text(customer.phone!),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${_money(customer.balance)} ${l10n.egp}',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: owes ? theme.colorScheme.error : null,
              ),
            ),
            if (owes)
              Text(
                l10n.posCustomerOwes,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NewCustomerDraft {
  const _NewCustomerDraft({required this.name, this.phone, this.notes});
  final String name;
  final String? phone;
  final String? notes;
}

class _NewCustomerDialog extends StatefulWidget {
  const _NewCustomerDialog();

  @override
  State<_NewCustomerDialog> createState() => _NewCustomerDialogState();
}

class _NewCustomerDialogState extends State<_NewCustomerDialog> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _notes = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final canSave = _name.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(l10n.posCustomerNew),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l10n.name),
          ),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: l10n.phone),
          ),
          TextField(
            controller: _notes,
            decoration: InputDecoration(labelText: l10n.notes),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: canSave
              ? () => Navigator.of(context).pop(
                  _NewCustomerDraft(
                    name: _name.text.trim(),
                    phone: _phone.text.trim().isEmpty
                        ? null
                        : _phone.text.trim(),
                    notes: _notes.text.trim().isEmpty
                        ? null
                        : _notes.text.trim(),
                  ),
                )
              : null,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// Two decimals, no currency symbol: the label next to it carries the unit.
String _money(num value) => value.toStringAsFixed(2);
