import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class AdminGraceManagementPage extends ConsumerStatefulWidget {
  const AdminGraceManagementPage({super.key});

  @override
  ConsumerState<AdminGraceManagementPage> createState() =>
      _AdminGraceManagementPageState();
}

class _AdminGraceManagementPageState
    extends ConsumerState<AdminGraceManagementPage> {
  final _targetController = TextEditingController();
  final _limitController = TextEditingController();
  final _reasonController = TextEditingController();
  bool _busy = false;

  Future<void> _set() async {
    final l10n = AppLocalizations.of(context);
    final target = ref.read(graceTargetProvider).trim();
    final limit = int.tryParse(_limitController.text.trim());
    if (target.isEmpty || limit == null || limit < 0) return;
    setState(() => _busy = true);
    try {
      final res = await ref
          .read(adminFinancialRepositoryProvider)
          .setGrace(
            userId: target,
            newLimit: limit,
            reason: _reasonController.text.trim(),
          );
      final code = res['code'] as String?;
      if (code == 'OK') {
        if (mounted) {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(content: Text(l10n.graceLimitUpdated)),
          );
        }
        ref.invalidate(graceAccountProvider);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(content: Text(l10n.failedWithError(code ?? 'unknown'))),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final accountAsync = ref.watch(graceAccountProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.graceManagement)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.lookupAccount,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _targetController,
                        decoration: InputDecoration(
                          labelText: l10n.accountId,
                          hintText: l10n.regionIdLabel,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: () =>
                          ref.read(graceTargetProvider.notifier).state =
                              _targetController.text.trim(),
                      child: Text(l10n.fetch),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          accountAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: AppLoaderCircular(),
              ),
            ),
            error: (e, _) => PremiumEmptyState(
              art: GenieKind.error,
              icon: Icons.error_outline_rounded,
              title: l10n.error,
              message: appErrorText(context, e),
            ),
            data: (account) {
              if (account == null) {
                return PremiumEmptyState(
                  art: GenieKind.emptyWallet,
                  icon: Icons.search_rounded,
                  title: l10n.noGraceAccount,
                  message: l10n.graceAccountHint,
                );
              }
              return PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.currentGrace,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _Stat(
                          label: l10n.graceLimitLabel,
                          value: account.graceLimit.toString(),
                        ),
                        _Stat(
                          label: l10n.graceUsedLabel,
                          value: account.graceUsed.toString(),
                        ),
                        _Stat(
                          label: l10n.graceRemainingLabel,
                          value: account.remaining.toString(),
                          color: cs.primary,
                        ),
                      ],
                    ),
                    const Divider(),
                    TextField(
                      controller: _limitController,
                      decoration: InputDecoration(
                        labelText: l10n.settlementsGraceLimit,
                        hintText: l10n.settlementsGraceLimitHint,
                      ),
                      keyboardType: TextInputType.number,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _reasonController,
                      decoration: InputDecoration(labelText: l10n.reason),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _busy ? null : _set,
                        child: _busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(l10n.updateGraceLimit),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
