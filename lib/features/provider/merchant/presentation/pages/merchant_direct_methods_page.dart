import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class MerchantDirectMethodsPage extends ConsumerStatefulWidget {
  const MerchantDirectMethodsPage({super.key, this.merchantId});
  final String? merchantId;
  @override
  ConsumerState<MerchantDirectMethodsPage> createState() =>
      _MerchantDirectMethodsPageState();
}

class _MerchantDirectMethodsPageState
    extends ConsumerState<MerchantDirectMethodsPage> {
  DirectMethods? _data;
  Object? _error;
  String? _merchantId;
  bool _loading = true, _busy = false;
  DirectPaymentsApi get _api => ref.read(directPaymentsApiProvider);
  @override
  void initState() {
    super.initState();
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
      final data = await _api.methods(merchantId: _merchantId);
      if (mounted) setState(() => _data = data);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) await _load();
    } catch (e) {
      if (mounted)
        context.showAppSnackBar(
          directErrorText(AppLocalizations.of(context), e),
          isError: true,
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final result =
        await showDialog<({String kind, String payee, String label})>(
          context: context,
          builder: (_) => const _AddMethodDialog(),
        );
    if (result == null || !mounted) return;
    await _act(
      () => _api.addMethod(
        result.kind,
        result.payee,
        result.label.isEmpty ? null : result.label,
        merchantId: _merchantId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context), data = _data;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          l.directTitle,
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
          : _error != null || data == null
          ? ErrorState(
              art: GenieKind.error,
              title: l.error,
              message: directErrorText(l, _error),
              onRetry: _load,
              retryLabel: l.retry,
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                children: [
                  Text(l.directExplain),
                  const SizedBox(height: AppSpacing.lg),
                  Card(
                    child: SwitchListTile(
                      title: Text(l.directEnable),

                      value: data.enabled,
                      onChanged: _busy
                          ? null
                          : (v) => _act(
                              () => _api.setEnabled(v, merchantId: _merchantId),
                            ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (data.methods.isEmpty)
                    AppEmptyState(
                      icon: Icons.account_balance_outlined,
                      title: l.directEmpty,
                      message: l.directEmptyHelp,
                    ),
                  for (final method in data.methods)
                    Card(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              directKind(l, method.kind),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (method.label != null) Text(method.label!),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(method.masked),
                            ),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, AppSpacing.d48),
                                ),
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        if (await directConfirm(
                                              context,
                                              l.directRemove,
                                              l.directRemoveHelp,
                                            ) &&
                                            mounted) {
                                          await _act(
                                            () => _api.removeMethod(method.id),
                                          );
                                        }
                                      },
                                icon: const Icon(Icons.delete_outline),
                                label: Text(
                                  l.delete,
                                  style: TextStyle(
                                    fontFamily: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.fontFamily,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton.icon(
                    onPressed: _busy || data.methods.length >= 3 ? null : _add,
                    icon: const Icon(Icons.add),
                    label: Text(
                      l.directAdd,
                      style: TextStyle(
                        fontFamily: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.fontFamily,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => context.push(
                            Uri(
                              path: '/merchant-dashboard/wallet',
                              queryParameters: _merchantId == null
                                  ? null
                                  : {'merchantId': _merchantId!},
                            ).toString(),
                          ),
                    child: Text(
                      l.walletTitle,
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
    );
  }
}

class _AddMethodDialog extends StatefulWidget {
  const _AddMethodDialog();
  @override
  State<_AddMethodDialog> createState() => _AddMethodDialogState();
}

class _AddMethodDialogState extends State<_AddMethodDialog> {
  final _key = GlobalKey<FormState>();
  final _payee = TextEditingController(), _label = TextEditingController();
  String _kind = 'instapay';
  @override
  void dispose() {
    _payee.clear();
    _payee.dispose();
    _label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.directAdd),
      content: SingleChildScrollView(
        child: Form(
          key: _key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _kind,
                isExpanded: true,
                items: ['instapay', 'wallet']
                    .map(
                      (k) => DropdownMenuItem(
                        value: k,
                        child: Text(directKind(l, k)),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _kind = v);
                },
              ),
              TextFormField(
                controller: _payee,
                autocorrect: false,
                enableSuggestions: false,
                textDirection: TextDirection.ltr,
                maxLength: 80,
                decoration: InputDecoration(labelText: l.directPayee),
                validator: (v) =>
                    RegExp(r'^[A-Za-z0-9@._+ -]{3,80}$')
                        .hasMatch((v ?? '').trim())
                    ? null
                    : l.directInvalid,
              ),
              TextFormField(
                controller: _label,
                maxLength: 60,
                decoration: InputDecoration(labelText: l.directLabel),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            l.cancel,
            style: TextStyle(
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            ),
          ),
        ),
        FilledButton(
          onPressed: () {
            if (_key.currentState!.validate())
              Navigator.pop(context, (
                kind: _kind,
                payee: _payee.text.trim(),
                label: _label.text.trim(),
              ));
          },
          child: Text(
            l.save,
            style: TextStyle(
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            ),
          ),
        ),
      ],
    );
  }
}
