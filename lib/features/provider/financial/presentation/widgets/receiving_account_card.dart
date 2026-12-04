import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/provider/financial/presentation/providers/financial_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The platform account a merchant or captain sends a top-up to.
///
/// Reads [receiverProvider] (`resolve_receiver_for_account`): a regional
/// admin wallet under `receiver`, or the platform list under `receivers`.
/// Shows the receiver for [method] when one matches, else the first
/// receiver. R4-02: the top-up pages used to read the numbers off the top
/// level of that result, where they never are, so the card stayed hidden
/// and the methods showed no account to send the money to.
class ReceivingAccountCard extends ConsumerWidget {
  const ReceivingAccountCard({super.key, this.method});

  /// The selected payment method (e.g. `instapay`, `vodafone_cash`).
  /// When a receiver with this `method_type` exists it is shown, otherwise
  /// the first receiver is shown.
  final String? method;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final receiverAsync = ref.watch(receiverProvider);
    return receiverAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (data) {
        final receiver = _pickReceiver(data, method);
        if (receiver == null) return const SizedBox.shrink();
        final accountNumber =
            (receiver['wallet_number'] ?? receiver['account_number'] ?? '')
                .toString()
                .trim();
        final accountName =
            (receiver['account_name'] ?? receiver['display_name'] ?? '')
                .toString()
                .trim();
        final providerLabel = (receiver['provider'] ?? '').toString().trim();
        final instructions = (receiver['instructions'] ?? '').toString().trim();
        if (accountNumber.isEmpty && accountName.isEmpty) {
          return const SizedBox.shrink();
        }
        return Card(
          margin: const EdgeInsets.only(bottom: 16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.account_balance_rounded, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.receivingAccountTitle,
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (accountName.isNotEmpty) Text(accountName),
                if (providerLabel.isNotEmpty)
                  Text(
                    providerLabel,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (accountNumber.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          accountNumber,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.copyAccountNumber,
                        icon: const Icon(Icons.copy_rounded, size: 20),
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: accountNumber),
                          );
                          ScaffoldMessenger.of(context).showTrackedSnackBar(
                            SnackBar(content: Text(l10n.copyAccountNumber)),
                          );
                        },
                      ),
                    ],
                  ),
                ],
                if (instructions.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    instructions,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  static Map<String, dynamic>? _pickReceiver(
    Map<String, dynamic> data,
    String? method,
  ) {
    final single = data['receiver'];
    if (single is Map<String, dynamic>) return single;
    final list = data['receivers'];
    if (list is List && list.isNotEmpty) {
      if (method != null) {
        for (final entry in list) {
          if (entry is Map<String, dynamic> &&
              entry['method_type']?.toString() == method) {
            return entry;
          }
        }
      }
      final first = list.first;
      if (first is Map<String, dynamic>) return first;
    }
    // Flat shape (backward compatibility): the numbers sit on the map itself.
    return data;
  }
}
