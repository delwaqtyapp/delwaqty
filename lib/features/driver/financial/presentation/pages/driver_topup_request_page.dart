import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/provider/financial/presentation/providers/financial_providers.dart';
import 'package:delwaqty/core/utils/money_input.dart';
import 'package:delwaqty/core/utils/money_parse.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class DriverTopupRequestPage extends ConsumerStatefulWidget {
  const DriverTopupRequestPage({super.key});

  @override
  ConsumerState<DriverTopupRequestPage> createState() =>
      _DriverTopupRequestPageState();
}

class _DriverTopupRequestPageState
    extends ConsumerState<DriverTopupRequestPage> {
  final _amountController = TextEditingController();
  late final _amountFocusNode = FocusNode()..addListener(_onAmountFocusChange);
  String? _amountError;
  final _referenceController = TextEditingController();
  final _messageController = TextEditingController();
  String _method = 'bank_transfer';
  XFile? _proof;
  Uint8List? _proofBytes;
  bool _submitting = false;

  static const _methods = [
    'bank_transfer',
    'instapay',
    'vodafone_cash',
    'cash',
  ];

  String _methodLabel(AppLocalizations l10n, String method) {
    switch (method) {
      case 'bank_transfer':
        return l10n.paymentBankTransfer;
      case 'instapay':
        return l10n.paymentInstapay;
      case 'vodafone_cash':
        return l10n.paymentVodafoneCash;
      case 'cash':
        return l10n.paymentCash;
      default:
        return method;
    }
  }

  @override
  void dispose() {
    _amountFocusNode.removeListener(_onAmountFocusChange);
    _amountFocusNode.dispose();
    _amountController.dispose();
    _referenceController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  /// On blur, flag a non-empty amount that cannot be sent under the
  /// field itself; an empty field flags nothing yet (see
  /// [moneyInputBlurProblem]).
  void _onAmountFocusChange() {
    if (_amountFocusNode.hasFocus || !mounted) return;
    final problem = moneyInputBlurProblem(_amountController.text);
    setState(() {
      _amountError = problem == null
          ? null
          : moneyInputProblemText(AppLocalizations.of(context), problem);
    });
  }

  Future<void> _pickProof() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    setState(() {
      _proof = picked;
      _proofBytes = bytes;
    });
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    final problem = moneyInputProblem(_amountController.text);
    if (problem != null) {
      setState(() => _amountError = moneyInputProblemText(l10n, problem));
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.enterValidAmount)));
      return;
    }
    final amount = parseMoneyAmount(_amountController.text)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.confirmTopUp),
        content: Text(
          '${formatGroupedMoney(amount)} ${l10n.currencySymbol} · ${_methodLabel(l10n, _method)}',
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

    setState(() => _submitting = true);
    try {
      final repo = ref.read(providerFinancialRepositoryProvider);
      String? proofPath;
      if (_proof != null && _proofBytes != null) {
        proofPath = await repo.uploadTopupProof(
          fileName: _proof!.name,
          bytes: _proofBytes!,
          contentType: _proof!.mimeType ?? 'image/jpeg',
        );
      }
      final result = await repo.createTopupRequest(
        amount: amount,
        paymentMethod: _method,
        transferReference: _referenceController.text.isEmpty
            ? null
            : _referenceController.text,
        proofPath: proofPath,
        message: _messageController.text.isEmpty
            ? null
            : _messageController.text,
      );
      if (!mounted) return;
      final ok = result['ok'] == true;
      final code = result['code'] ?? (ok ? 'OK' : 'ERROR');
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.topUpRequestCreated(code))),
      );
      if (ok) {
        ref.invalidate(topupRequestsProvider);
        if (mounted) context.pop();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(appErrorText(context, e))));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.requestTopUp)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _amountController,
            focusNode: _amountFocusNode,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) {
              if (_amountError != null) {
                setState(() => _amountError = null);
              }
            },
            decoration: InputDecoration(
              labelText: l10n.amount,
              errorText: _amountError,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _method,
            items: _methods
                .map(
                  (m) => DropdownMenuItem(
                    value: m,
                    child: Text(_methodLabel(l10n, m)),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _method = v ?? _method),
            decoration: InputDecoration(
              labelText: l10n.paymentMethod,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _referenceController,
            decoration: InputDecoration(
              labelText: l10n.transferReference,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _messageController,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: l10n.messageOptional,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.receipt_long_rounded),
              title: Text(l10n.proofOfPayment),
              subtitle: _proof == null
                  ? Text(l10n.tapToAddProof)
                  : Text(_proof!.name),
              trailing: _proof == null
                  ? const Icon(Icons.add_a_photo_rounded)
                  : TextButton(
                      onPressed: _pickProof,
                      child: Text(l10n.changeProof),
                    ),
              onTap: _proof == null ? _pickProof : null,
            ),
          ),
          if (_proofBytes != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  _proofBytes!,
                  height: 180,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.submitRequest),
          ),
        ],
      ),
    );
  }
}
