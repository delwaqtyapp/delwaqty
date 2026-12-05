import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/insurance/data/insurance_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

final adminInsuranceQueueProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>(
      (ref) => ref.watch(insuranceApiProvider).adminQueue(),
    );

List<Map<String, dynamic>> _list(Object? v) => ((v as List?) ?? const [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList(growable: false);

String _party(AppLocalizations l10n, Object? p) =>
    p == 'driver' ? l10n.insCaptain : l10n.insMerchant;

/// طابور التأمين للإدارة: الشحن، طلبات التسوية، التحويلات، والطلبات
/// اللي اتسلمت من غير تغطية كاملة. الموافقة على الشحن للمالك بس.
class AdminInsurancePage extends ConsumerWidget {
  const AdminInsurancePage({super.key});

  Future<String?> _ask(
    BuildContext context,
    String title,
    String label, {
    bool required = true,
  }) async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(AppLocalizations.of(context).insCancel),
          ),
          FilledButton(
            onPressed: () {
              if (required && c.text.trim().isEmpty) return;
              Navigator.of(ctx).pop(c.text.trim());
            },
            child: Text(AppLocalizations.of(context).insConfirm),
          ),
        ],
      ),
    );
    c.dispose();
    return v;
  }

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() action,
    String done,
  ) async {
    try {
      await action();
      if (context.mounted) context.showAppSnackBar(done);
      ref.invalidate(adminInsuranceQueueProvider);
    } catch (e) {
      if (context.mounted) {
        context.showAppSnackBar(
          insuranceErrorText(AppLocalizations.of(context), e),
          isError: true,
        );
      }
    }
  }

  Future<void> _proof(BuildContext context, WidgetRef ref, String path) async {
    try {
      final url = await ref.read(insuranceApiProvider).proofUrl(path);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (context.mounted) {
        context.showAppSnackBar(
          insuranceErrorText(AppLocalizations.of(context), e),
          isError: true,
        );
      }
    }
  }

  Widget _title(BuildContext context, String t, int n) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text('$t ($n)', style: Theme.of(context).textTheme.titleMedium),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(adminInsuranceQueueProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).insInsuranceManagement),
      ),
      body: q.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(insuranceErrorText(AppLocalizations.of(context), e)),
              TextButton(
                onPressed: () => ref.invalidate(adminInsuranceQueueProvider),
                child: Text(AppLocalizations.of(context).insTryAgain),
              ),
            ],
          ),
        ),
        data: (d) {
          final isOwner = d['is_owner'] == true;
          final topups = _list(d['topups']);
          final sets = _list(d['settlement_requests']);
          final wds = _list(d['withdrawals']);
          final daily = _list(d['uncovered_daily']);
          final h = d['holdings'] is Map
              ? Map<String, dynamic>.from(d['holdings'] as Map)
              : const <String, dynamic>{};
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(adminInsuranceQueueProvider);
              await ref.read(adminInsuranceQueueProvider.future);
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: ListTile(
                    title: Text(
                      d['enabled'] == true
                          ? AppLocalizations.of(context).insInsuranceIsOn
                          : AppLocalizations.of(context)
                                .insStoppedBalancesStillOut,
                    ),
                    subtitle: Text(
                      AppLocalizations.of(context)
                          .insCaptainsMoneyEgpMerchantsMoney(
                            (h['captains_total'] ?? 0).toString(),
                            (h['merchants_total'] ?? 0).toString(),
                          ),
                    ),
                  ),
                ),
                _title(
                  context,
                  AppLocalizations.of(context).insTopUpRequests,
                  topups.length,
                ),
                if (!isOwner && topups.isNotEmpty)
                  Text(AppLocalizations.of(context).insOnlyTheOwnerCanApprove),
                for (final t in topups)
                  Card(
                    child: ListTile(
                      title: Text(
                        AppLocalizations.of(context).insPartyLine(
                          (_party(
                            AppLocalizations.of(context),
                            t['party'],
                          )).toString(),
                          (t['name'] ?? '').toString(),
                          (t['amount']).toString(),
                        ),
                      ),
                      subtitle: Text(
                        AppLocalizations.of(context).insReferenceNumber(
                          (t['reference'] ?? '-').toString(),
                        ),
                      ),
                      trailing: Wrap(
                        children: [
                          if (t['proof_path'] != null)
                            IconButton(
                              icon: const Icon(Icons.image_outlined),
                              onPressed: () => _proof(
                                context,
                                ref,
                                t['proof_path'] as String,
                              ),
                            ),
                          if (isOwner) ...[
                            IconButton(
                              icon: const Icon(Icons.check_circle_outline),
                              onPressed: () => _run(
                                context,
                                ref,
                                () => ref
                                    .read(insuranceApiProvider)
                                    .reviewTopup(
                                      captain: t['party'] == 'driver',
                                      id: t['id'] as String,
                                      approve: true,
                                    ),
                                AppLocalizations.of(context).insTopUpApproved,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.cancel_outlined),
                              onPressed: () async {
                                final r = await _ask(
                                  context,
                                  AppLocalizations.of(context).insRejectTopUp,
                                  AppLocalizations.of(context).insReason,
                                );
                                if (r == null || !context.mounted) return;
                                await _run(
                                  context,
                                  ref,
                                  () => ref
                                      .read(insuranceApiProvider)
                                      .reviewTopup(
                                        captain: t['party'] == 'driver',
                                        id: t['id'] as String,
                                        approve: false,
                                        reason: r,
                                      ),
                                  AppLocalizations.of(context).insTopUpRejected,
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                _title(
                  context,
                  AppLocalizations.of(context).insSettlementRequests,
                  sets.length,
                ),
                for (final s in sets)
                  Card(
                    child: ListTile(
                      title: Text(
                        AppLocalizations.of(context).insPartyLine(
                          (_party(
                            AppLocalizations.of(context),
                            s['party'],
                          )).toString(),
                          (s['name'] ?? '').toString(),
                          (s['amount']).toString(),
                        ),
                      ),
                      subtitle: Text(
                        AppLocalizations.of(context).insAccountRequestedTime(
                          (s['payout_account_number'] ?? '-').toString(),
                          (s['requested_time'] ?? s['requested_at'] ?? '-')
                              .toString(),
                        ),
                      ),
                      isThreeLine: true,
                      trailing: isOwner
                          ? Wrap(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.check_circle_outline),
                                  onPressed: () async {
                                    final w = await _ask(
                                      context,
                                      AppLocalizations.of(context)
                                          .insApproveSettlement,
                                      AppLocalizations.of(context)
                                          .insTransferTimeForExampleToday,
                                    );
                                    if (w == null || !context.mounted) return;
                                    await _run(
                                      context,
                                      ref,
                                      () => ref
                                          .read(insuranceApiProvider)
                                          .decideSettlement(
                                            id: s['id'] as String,
                                            approve: true,
                                            transferWindow: w,
                                          ),
                                      AppLocalizations.of(context)
                                          .insSettlementApproved,
                                    );
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.schedule),
                                  onPressed: () async {
                                    final r = await _ask(
                                      context,
                                      AppLocalizations.of(context)
                                          .insPostponeSettlement,
                                      AppLocalizations.of(context)
                                          .insReasonForPostponing,
                                    );
                                    if (r == null || !context.mounted) return;
                                    await _run(
                                      context,
                                      ref,
                                      () => ref
                                          .read(insuranceApiProvider)
                                          .decideSettlement(
                                            id: s['id'] as String,
                                            approve: false,
                                            reason: r,
                                          ),
                                      AppLocalizations.of(context)
                                          .insSettlementPostponed,
                                    );
                                  },
                                ),
                              ],
                            )
                          : null,
                    ),
                  ),
                _title(
                  context,
                  AppLocalizations.of(context).insTransfersWaiting,
                  wds.length,
                ),
                for (final w in wds)
                  Card(
                    child: ListTile(
                      title: Text(
                        AppLocalizations.of(context).insPartyLine(
                          (_party(
                            AppLocalizations.of(context),
                            w['party'],
                          )).toString(),
                          (w['name'] ?? '').toString(),
                          (w['amount']).toString(),
                        ),
                      ),
                      subtitle: Text(
                        AppLocalizations.of(context).insAccountPromisedTime(
                          (w['payout_account_number'] ?? '-').toString(),
                          (w['promised'] ?? '-').toString(),
                        ),
                      ),
                      isThreeLine: true,
                      trailing: Wrap(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.check_circle_outline),
                            onPressed: () => _run(
                              context,
                              ref,
                              () => ref
                                  .read(insuranceApiProvider)
                                  .reviewWithdrawal(
                                    captain: w['party'] == 'driver',
                                    id: w['id'] as String,
                                    approve: true,
                                  ),
                              AppLocalizations.of(context).insTransferRecorded,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.cancel_outlined),
                            onPressed: () async {
                              final r = await _ask(
                                context,
                                AppLocalizations.of(context).insRejectTransfer,
                                AppLocalizations.of(context).insReason,
                              );
                              if (r == null || !context.mounted) return;
                              await _run(
                                context,
                                ref,
                                () => ref
                                    .read(insuranceApiProvider)
                                    .reviewWithdrawal(
                                      captain: w['party'] == 'driver',
                                      id: w['id'] as String,
                                      approve: false,
                                      reason: r,
                                    ),
                                AppLocalizations.of(context)
                                    .insTransferRejected,
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                _title(
                  context,
                  AppLocalizations.of(context).insOrdersWithoutFullCover14,
                  daily.length,
                ),
                for (final x in daily)
                  ListTile(
                    dense: true,
                    title: Text('${x['day']}'.split('T').first),
                    subtitle: Text(
                      AppLocalizations.of(context).insOrdersShortByEgp(
                        (x['assignments']).toString(),
                        (x['uncovered_amount']).toString(),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
