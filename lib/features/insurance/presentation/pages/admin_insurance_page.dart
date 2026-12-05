import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/insurance/data/insurance_api.dart';

final adminInsuranceQueueProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>(
      (ref) => ref.watch(insuranceApiProvider).adminQueue(),
    );

List<Map<String, dynamic>> _list(Object? v) => ((v as List?) ?? const [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList(growable: false);

String _party(Object? p) => p == 'driver' ? 'كابتن' : 'تاجر';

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
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (required && c.text.trim().isEmpty) return;
              Navigator.of(ctx).pop(c.text.trim());
            },
            child: const Text('تأكيد'),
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
        context.showAppSnackBar(insuranceErrorText(e), isError: true);
      }
    }
  }

  Future<void> _proof(BuildContext context, WidgetRef ref, String path) async {
    try {
      final url = await ref.read(insuranceApiProvider).proofUrl(path);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (context.mounted) {
        context.showAppSnackBar(insuranceErrorText(e), isError: true);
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
      appBar: AppBar(title: const Text('إدارة التأمين')),
      body: q.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(insuranceErrorText(e)),
              TextButton(
                onPressed: () => ref.invalidate(adminInsuranceQueueProvider),
                child: const Text('حاول تاني'),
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
                          ? 'التأمين شغال'
                          : 'التأمين واقف (الأرصدة لسه بتتسحب بالتسوية)',
                    ),
                    subtitle: Text(
                      'فلوس الكباتن: ${h['captains_total'] ?? 0} جنيه · '
                      'فلوس التجار: ${h['merchants_total'] ?? 0} جنيه',
                    ),
                  ),
                ),
                _title(context, 'طلبات الشحن', topups.length),
                if (!isOwner && topups.isNotEmpty)
                  const Text('الموافقة على الشحن للمالك بس.'),
                for (final t in topups)
                  Card(
                    child: ListTile(
                      title: Text(
                        '${_party(t['party'])}: ${t['name'] ?? ''} · ${t['amount']} جنيه',
                      ),
                      subtitle: Text('رقم العملية: ${t['reference'] ?? '-'}'),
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
                                'اتقبل الشحن.',
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.cancel_outlined),
                              onPressed: () async {
                                final r = await _ask(
                                  context,
                                  'رفض الشحن',
                                  'السبب',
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
                                  'اترفض الشحن.',
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                _title(context, 'طلبات التسوية', sets.length),
                for (final s in sets)
                  Card(
                    child: ListTile(
                      title: Text(
                        '${_party(s['party'])}: ${s['name'] ?? ''} · ${s['amount']} جنيه',
                      ),
                      subtitle: Text(
                        'الحساب: ${s['payout_account_number'] ?? '-'}\n'
                        'الميعاد المطلوب: ${s['requested_time'] ?? s['requested_at'] ?? '-'}',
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
                                      'موافقة على التسوية',
                                      'ميعاد التحويل (مثال: النهاردة بعد العصر)',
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
                                      'اتقبلت التسوية.',
                                    );
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.schedule),
                                  onPressed: () async {
                                    final r = await _ask(
                                      context,
                                      'تأجيل التسوية',
                                      'سبب التأجيل',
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
                                      'اتأجلت التسوية.',
                                    );
                                  },
                                ),
                              ],
                            )
                          : null,
                    ),
                  ),
                _title(context, 'تحويلات مستنية', wds.length),
                for (final w in wds)
                  Card(
                    child: ListTile(
                      title: Text(
                        '${_party(w['party'])}: ${w['name'] ?? ''} · ${w['amount']} جنيه',
                      ),
                      subtitle: Text(
                        'الحساب: ${w['payout_account_number'] ?? '-'}\n'
                        'الميعاد: ${w['promised'] ?? '-'}',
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
                              'اتسجل التحويل.',
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.cancel_outlined),
                            onPressed: () async {
                              final r = await _ask(
                                context,
                                'رفض التحويل',
                                'السبب',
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
                                'اترفض التحويل.',
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                _title(
                  context,
                  'طلبات من غير تغطية كاملة (14 يوم)',
                  daily.length,
                ),
                for (final x in daily)
                  ListTile(
                    dense: true,
                    title: Text('${x['day']}'.split('T').first),
                    subtitle: Text(
                      '${x['assignments']} طلب · الناقص ${x['uncovered_amount']} جنيه',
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
