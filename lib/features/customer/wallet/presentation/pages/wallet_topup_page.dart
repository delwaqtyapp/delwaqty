import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/shared/widgets/app_button.dart';
import 'package:delwaqty/shared/widgets/app_snackbar.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class WalletTopUpPage extends ConsumerStatefulWidget {
  const WalletTopUpPage({super.key});

  @override
  ConsumerState<WalletTopUpPage> createState() => _WalletTopUpPageState();
}

class _WalletTopUpPageState extends ConsumerState<WalletTopUpPage> {
  final _amountController = TextEditingController();
  final _referenceController = TextEditingController();
  XFile? _proof;
  Uint8List? _proofBytes;
  String _selectedMethod = 'instapay';
  bool _loading = false;
  String? _pendingIdempotencyKey;

  final _presetAmounts = [50.0, 100.0, 200.0, 500.0];

  @override
  void dispose() {
    _amountController.dispose();
    _referenceController.dispose();
    super.dispose();
  }

  Future<void> _pickProof() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    setState(() {
      _proof = picked;
      _proofBytes = bytes;
      _pendingIdempotencyKey = null;
    });
  }

  Widget _receiverCard(AppLocalizations l10n) {
    if (_selectedMethod == 'cash') return const SizedBox.shrink();
    final theme = Theme.of(context);
    final async = ref.watch(topupReceiversProvider);
    return async.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (all) {
        final list = all
            .where((r) => r['method_type'] == _selectedMethod)
            .toList();
        if (list.isEmpty) {
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              l10n.topupNoReceiver,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        return Column(
          children: [for (final r in list) _ReceiverCard(data: r, l10n: l10n)],
        );
      },
    );
  }

  Future<void> _handleTopUp() async {
    final l10n = AppLocalizations.of(context);
    final authState = ref.read(authStateProvider);
    if (authState is! AuthAuthenticated) {
      AppSnackbar.error(context, message: l10n.loginRequired);
      unawaited(context.push('/login'));
      return;
    }

    final amount = double.tryParse(_amountController.text);
    if (amount == null || amount <= 0) {
      AppSnackbar.info(context, message: l10n.enterValidAmount);
      return;
    }

    final amountStr = amount.toStringAsFixed(0);
    final canSpend = ref.read(walletSpendEnabledProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: kGlassBarrierColor,
      builder: (ctx) => GlassDialog(
        // With the gate closed this records a transfer already sent, so the
        // dialog must not read as an invitation to send one now.
        title: Text(canSpend ? l10n.confirmTopUp : l10n.claimTransfer),
        content: Text(
          canSpend
              ? l10n.confirmTopUpMessage(amountStr, l10n.currencySymbol)
              : l10n.claimTransferMessage(amountStr, l10n.currencySymbol),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    _pendingIdempotencyKey ??=
        'topup_${authState.user.id}_${DateTime.now().microsecondsSinceEpoch}';

    setState(() => _loading = true);
    try {
      final repo = ref.read(walletRepositoryProvider);
      await repo.topUp(
        authState.user.id,
        amount,
        _selectedMethod,
        idempotencyKey: _pendingIdempotencyKey,
        transferReference: _referenceController.text,
        proofBytes: _proofBytes,
        proofFileName: _proof?.name,
      );
      _pendingIdempotencyKey = null;

      ref.invalidate(walletBalanceProvider(authState.user.id));
      ref.invalidate(walletTransactionsProvider(authState.user.id));

      if (mounted) {
        AppSnackbar.success(context, message: l10n.topUpRequestSubmitted);
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        AppSnackbar.error(context, message: appErrorText(context, e));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    // A top-up takes real money: the customer transfers it to the platform's
    // receiving account and then asks for it to be credited. While nothing in
    // the app can spend the balance (walletSpendEnabledProvider) this page
    // must not invite a new transfer, whichever route or notification brought
    // the customer here - so where to send the money is not built at all.
    //
    // The claim stays open. A customer who transferred before the switch
    // closed still has to be able to record that transfer, or the money sits
    // with the platform and the app offers no way to say so.
    final canSpend = ref.watch(walletSpendEnabledProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          ref.watch(walletSpendEnabledProvider)
              ? l10n.topUp
              : l10n.walletRecordTransfer,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            l10n.selectAmount,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          if (!canSpend) ...[
            Text(
              l10n.walletTopupHelpNoDestination,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
          ],
          // Claim-only mode: the amount is free entry. A customer recording a
          // transfer sent last week sent whatever they sent, and a chip row
          // invites them to pick the nearest one instead.
          if (canSpend)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _presetAmounts.map((amount) {
                final isSelected =
                    _amountController.text == amount.toStringAsFixed(0);
                return ChoiceChip(
                  label: Text(
                    l10n.amountWithCurrency(
                      amount.toStringAsFixed(0),
                      l10n.currencySymbol,
                    ),
                  ),
                  selected: isSelected,
                  onSelected: (_) {
                    setState(() {
                      _amountController.text = amount.toStringAsFixed(0);
                      _pendingIdempotencyKey = null;
                    });
                  },
                );
              }).toList(),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _amountController,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() => _pendingIdempotencyKey = null),
            decoration: InputDecoration(
              labelText: l10n.selectAmount,
              prefixText: '${l10n.currencySymbol} ',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            // "Payment method" describes an intent to pay; this screen is a
            // record of something already sent.
            canSpend ? l10n.paymentMethod : l10n.claimHowSent,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          _PaymentMethodTile(
            icon: Icons.account_balance_wallet_outlined,
            title: l10n.paymentInstapay,
            isSelected: _selectedMethod == 'instapay',
            onTap: () => setState(() => _selectedMethod = 'instapay'),
          ),
          const SizedBox(height: 8),
          _PaymentMethodTile(
            icon: Icons.phone_iphone_rounded,
            title: l10n.paymentVodafoneCash,
            isSelected: _selectedMethod == 'vodafone_cash',
            onTap: () => setState(() => _selectedMethod = 'vodafone_cash'),
          ),
          const SizedBox(height: 8),
          _PaymentMethodTile(
            icon: Icons.payments_outlined,
            // The value stays 'cash'; the label says what happens on this
            // screen. "Cash on Delivery" is a checkout phrase and reads as
            // nonsense on a wallet.
            title: l10n.walletMethodCashHandedOver,
            isSelected: _selectedMethod == 'cash',
            onTap: () => setState(() => _selectedMethod = 'cash'),
          ),
          if (canSpend) _receiverCard(l10n),
          if (_selectedMethod != 'cash') ...[
            const SizedBox(height: 16),
            TextField(
              controller: _referenceController,
              onChanged: (_) => _pendingIdempotencyKey = null,
              decoration: InputDecoration(
                labelText: l10n.transferReference,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.attach_file_rounded),
              title: Text(l10n.proofOfPayment),
              subtitle: Text(
                _proof == null ? l10n.tapToAddProof : _proof!.name,
              ),
              trailing: _proof == null
                  ? null
                  : TextButton(
                      onPressed: _pickProof,
                      child: Text(l10n.changeProof),
                    ),
              onTap: _proof == null ? _pickProof : null,
            ),
            if (_proofBytes != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  _proofBytes!,
                  height: 160,
                  fit: BoxFit.cover,
                ),
              ),
          ],
          const SizedBox(height: 32),
          AppButton(
            onPressed: _handleTopUp,
            isLoading: _loading,
            isExpanded: true,
            child: Text(canSpend ? l10n.confirmTopUp : l10n.claimTransfer),
          ),
        ],
      ),
    );
  }
}

class _ReceiverCard extends StatelessWidget {
  const _ReceiverCard({required this.data, required this.l10n});

  final Map<String, dynamic> data;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String v(String k) => (data[k] ?? '').toString().trim();
    final number = v('wallet_number').isNotEmpty
        ? v('wallet_number')
        : v('account_number');
    final name = v('account_name').isNotEmpty
        ? v('account_name')
        : v('display_name');
    final instructions = v('instructions');
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.topupSendToTitle,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (name.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              name,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (number.isNotEmpty)
            Row(
              children: [
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(
                      number,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.copyAccountNumber,
                  icon: const Icon(Icons.copy_rounded, size: 20),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: number));
                    ScaffoldMessenger.of(context).showTrackedSnackBar(
                      SnackBar(content: Text(l10n.copyAccountNumber)),
                    );
                  },
                ),
              ],
            ),
          if (instructions.isNotEmpty)
            Text(instructions, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _PaymentMethodTile extends StatelessWidget {
  const _PaymentMethodTile({
    required this.icon,
    required this.title,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
              : theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.3,
                ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSelected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Text(
              title,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            if (isSelected)
              Icon(
                Icons.check_circle_rounded,
                color: theme.colorScheme.primary,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }
}
