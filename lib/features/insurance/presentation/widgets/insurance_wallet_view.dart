import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/insurance/data/insurance_api.dart';

String _money(num v) => '${v.toStringAsFixed(2)} جنيه';

String _date(Object? iso) {
  final d = DateTime.tryParse(iso as String? ?? '')?.toLocal();
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

String _ledgerKind(String k) => switch (k) {
  'topup' => 'شحن',
  'withdraw' => 'سحب',
  'reserve' => 'حجز لطلب',
  'release' => 'فك حجز',
  'guarantee_payout' => 'ضمان اتدفع للتاجر',
  'refund_payout' => 'استرداد لعميل',
  _ => 'تسوية',
};

String _status(String s) => switch (s) {
  'pending' => 'قيد المراجعة',
  'approved' => 'اتقبل',
  'rejected' => 'اترفض',
  'paid' => 'اتحوّل',
  'postponed' => 'اتأجل',
  _ => s,
};

/// The insurance wallet: one view for both sides (captain and merchant).
/// Everything the numbers say comes from the server overview.
///
/// While the platform switch is off and the holder still has a balance, it
/// shows only the balance, the history and the settlement request: nothing
/// that adds money.
class InsuranceWalletView extends ConsumerStatefulWidget {
  const InsuranceWalletView({super.key, required this.captain});

  /// true for the captain wallet, false for the merchant wallet.
  final bool captain;

  @override
  ConsumerState<InsuranceWalletView> createState() =>
      _InsuranceWalletViewState();
}

class _InsuranceWalletViewState extends ConsumerState<InsuranceWalletView> {
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  XFile? _proof;
  bool _busy = false;
  List<Map<String, dynamic>> _accounts = const [];
  bool _amountSeeded = false;

  AutoDisposeFutureProvider<InsuranceOverview> get _provider => widget.captain
      ? driverInsuranceOverviewProvider
      : merchantInsuranceOverviewProvider;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    try {
      final a = await ref.read(insuranceApiProvider).receivingAccounts();
      if (mounted) setState(() => _accounts = a);
    } catch (_) {}
  }

  num? _parse(String raw) {
    final b = StringBuffer();
    for (final r in raw.trim().runes) {
      if (r >= 0x660 && r <= 0x669) {
        b.write(r - 0x660);
      } else if (r >= 0x6F0 && r <= 0x6F9) {
        b.write(r - 0x6F0);
      } else if (r == 0x66B || r == 0x2C || r == 0x60C) {
        b.write('.');
      } else {
        b.writeCharCode(r);
      }
    }
    final t = b.toString();
    if (!RegExp(r'^\d{1,7}(\.\d{1,2})?$').hasMatch(t)) return null;
    final v = num.parse(t);
    return v > 0 ? v : null;
  }

  Future<void> _pickProof() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked != null && mounted) setState(() => _proof = picked);
  }

  Future<void> _refresh() async {
    ref.invalidate(_provider);
    await ref.read(_provider.future);
  }

  Future<void> _topup() async {
    final amount = _parse(_amount.text);
    if (amount == null) {
      context.showAppSnackBar('اكتب مبلغ صح.', isError: true);
      return;
    }
    final proof = _proof;
    if (proof == null) {
      context.showAppSnackBar('ضيف صورة التحويل الأول.', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final name = proof.name;
      final dot = name.lastIndexOf('.');
      await ref
          .read(insuranceApiProvider)
          .requestTopup(
            captain: widget.captain,
            amount: amount,
            proofBytes: await proof.readAsBytes(),
            proofExtension: dot >= 0
                ? name.substring(dot + 1).toLowerCase()
                : 'jpg',
            reference: _reference.text.trim(),
          );
      _amount.clear();
      _reference.clear();
      setState(() => _proof = null);
      if (mounted) {
        context.showAppSnackBar('طلب الشحن اتبعت. هيتراجع وبعدها الرصيد يزيد.');
      }
      await _refresh();
    } catch (e) {
      if (mounted)
        context.showAppSnackBar(insuranceErrorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Two confirmations before the request is sent (the owner's rule for any
  /// money leaving the wallet): the account number, then the amount.
  Future<void> _settle(InsuranceOverview o) async {
    final account = TextEditingController();
    var when = 'now';
    DateTime? picked;
    final at = await showDialog<DateTime>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('طلب تسوية'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'المبلغ: ${_money(widget.captain ? o.available : o.balance)}',
              ),
              const SizedBox(height: 8),
              TextField(
                controller: account,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'رقم الحساب اللي هيتحول عليه',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: when,
                onChanged: (v) async {
                  if (v == 'date') {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: DateTime.now().add(const Duration(days: 2)),
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 60)),
                    );
                    if (d == null) return;
                    picked = DateTime(d.year, d.month, d.day, 12);
                  }
                  setLocal(() => when = v ?? 'now');
                },
                child: const Column(
                  children: [
                    RadioListTile<String>(value: 'now', title: Text('دلوقتي')),
                    RadioListTile<String>(
                      value: 'tomorrow',
                      title: Text('بكرة'),
                    ),
                    RadioListTile<String>(
                      value: 'date',
                      title: Text('يوم تاني'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (account.text.trim().length < 5) return;
                final now = DateTime.now();
                Navigator.of(ctx).pop(switch (when) {
                  'tomorrow' => now.add(const Duration(days: 1)),
                  'date' => picked ?? now.add(const Duration(days: 2)),
                  _ => now.add(const Duration(minutes: 1)),
                });
              },
              child: const Text('كمّل'),
            ),
          ],
        ),
      ),
    );
    final number = account.text.trim();
    account.dispose();
    if (at == null || !mounted) return;
    final first = await _confirm(
      'تأكيد الرقم',
      'الفلوس هتتحول على الرقم ده بالظبط:\n$number\nمتأكد إنه صح؟',
    );
    if (!first || !mounted) return;
    final second = await _confirm(
      'تأكيد أخير',
      'هتطلب تسوية ${_money(widget.captain ? o.available : o.balance)}. '
          'بعد التحويل عندك مهلة تشحن فيها تاني، وإلا الحساب يوقف.',
    );
    if (!second || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(insuranceApiProvider)
          .requestSettlement(at: at, account: number);
      if (mounted) {
        context.showAppSnackBar(
          'طلب التسوية اتبعت. تقدر تعدّل الرقم خلال نص ساعة.',
        );
      }
      await _refresh();
    } catch (e) {
      if (mounted)
        context.showAppSnackBar(insuranceErrorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('لا'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('أيوه'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _editNumber(Map<String, dynamic> s) async {
    final c = TextEditingController(
      text: s['payout_account_number'] as String? ?? '',
    );
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل رقم الحساب'),
        content: TextField(
          controller: c,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(c.text.trim()),
            child: const Text('احفظ'),
          ),
        ],
      ),
    );
    c.dispose();
    if (v == null || v.length < 5 || !mounted) return;
    try {
      await ref
          .read(insuranceApiProvider)
          .editSettlementNumber(s['id'] as String, v);
      if (mounted) context.showAppSnackBar('الرقم اتعدّل.');
      await _refresh();
    } catch (e) {
      if (mounted)
        context.showAppSnackBar(insuranceErrorText(e), isError: true);
    }
  }

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        ...children,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_provider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(insuranceErrorText(e)),
            TextButton(
              onPressed: () => ref.invalidate(_provider),
              child: const Text('حاول تاني'),
            ),
          ],
        ),
      ),
      data: (o) {
        if (!o.visible) {
          return const Center(child: Text('الخدمة دي مش متاحة دلوقتي.'));
        }
        if (!_amountSeeded && o.enabled) {
          _amountSeeded = true;
          final seed = widget.captain
              ? (o.minimum - o.balance).clamp(0, double.infinity)
              : (o.suggested ?? o.minimum);
          if (seed > 0) _amount.text = seed.toStringAsFixed(0);
        }
        final pending = o.settlements.where((s) => s['status'] == 'pending');
        final canSettle =
            pending.isEmpty && (widget.captain ? o.available : o.balance) > 0;
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!o.enabled)
                Card(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'التأمين واقف دلوقتي. فلوسك محفوظة وتقدر تطلب '
                      'تسوية وتسحبها. مفيش شحن ولا تغطية جديدة لحد ما '
                      'يرجع يشتغل.',
                    ),
                  ),
                ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('رصيد التأمين'),
                      Text(
                        _money(o.balance),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      if (widget.captain) ...[
                        const SizedBox(height: 8),
                        Text('محجوز لطلبات شغالة: ${_money(o.reserved ?? 0)}'),
                        Text('فاضي للطلبات الجديدة: ${_money(o.available)}'),
                      ],
                      if (o.enabled) ...[
                        const SizedBox(height: 8),
                        Text('الحد الأدنى: ${_money(o.minimum)}'),
                        if (o.belowMinimum)
                          Text(
                            widget.captain
                                ? 'رصيدك تحت الحد الأدنى. اشحن عشان تستلم طلبات كاش.'
                                : 'رصيدك تحت الحد الأدنى. اشحن عشان التأمين يفضل شغال.',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                      ],
                      if (o.withdrawalSuspended)
                        Text(
                          'بعد آخر تسوية فاتت مهلة الشحن. اشحن للحد الأدنى.',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (o.enabled)
                _section('اشحن التأمين', [
                  if (_accounts.isNotEmpty)
                    for (final a in _accounts)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          (a['method'] == 'instapay')
                              ? 'إنستاباي'
                              : 'فودافون كاش',
                        ),
                        subtitle: SelectableText(
                          a['account_identifier'] as String? ?? '',
                        ),
                      ),
                  const Text(
                    'حوّل المبلغ على أحد الحسابات دي، وارفع صورة التحويل. '
                    'الرصيد بيزيد بعد ما المالك يراجع.',
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'المبلغ (جنيه)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _reference,
                    decoration: const InputDecoration(
                      labelText: 'رقم العملية (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _pickProof,
                    icon: const Icon(Icons.image_outlined),
                    label: Text(
                      _proof == null
                          ? 'ضيف صورة التحويل'
                          : 'الصورة اتضافت: ${_proof!.name}',
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _busy ? null : _topup,
                    child: const Text('ابعت طلب الشحن'),
                  ),
                ]),
              if (canSettle)
                _section('سحب الرصيد', [
                  const Text(
                    'تقدر تطلب تسوية الرصيد الفاضي. المالك بيراجع ويحدد ميعاد التحويل.',
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _settle(o),
                    child: const Text('اطلب تسوية'),
                  ),
                ]),
              for (final s in o.settlements.take(3))
                Card(
                  child: ListTile(
                    title: Text('طلب تسوية ${_money(s['amount'] as num)}'),
                    subtitle: Text(
                      '${_status(s['status'] as String)}'
                      '${s['promised_transfer_window'] != null ? '\nالتحويل: ${s['promised_transfer_window']}' : ''}'
                      '${s['postponement_reason'] != null ? '\nالسبب: ${s['postponement_reason']}' : ''}'
                      '\n${_date(s['created_at'])}',
                    ),
                    isThreeLine: true,
                    trailing:
                        s['status'] == 'pending' &&
                            (DateTime.tryParse(
                                  s['edit_deadline'] as String? ?? '',
                                )?.isAfter(DateTime.now()) ??
                                false)
                        ? TextButton(
                            onPressed: () => _editNumber(s),
                            child: const Text('عدّل الرقم'),
                          )
                        : null,
                  ),
                ),
              if (o.topups.isNotEmpty)
                _section('طلبات الشحن', [
                  for (final t in o.topups)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(_money(t['amount'] as num)),
                      subtitle: Text(
                        '${_status(t['status'] as String)} · ${_date(t['created_at'])}'
                        '${t['review_reason'] != null ? '\n${t['review_reason']}' : ''}',
                      ),
                    ),
                ]),
              if (o.withdrawals.isNotEmpty)
                _section('التحويلات', [
                  for (final w in o.withdrawals)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(_money(w['amount'] as num)),
                      subtitle: Text(
                        '${_status(w['status'] as String)} · ${_date(w['created_at'])}'
                        '${w['recharge_grace_ends_at'] != null ? '\nمهلة الشحن لحد ${_date(w['recharge_grace_ends_at'])}' : ''}',
                      ),
                    ),
                ]),
              if (widget.captain && o.uncovered.isNotEmpty)
                _section('طلبات اتسلمت لك من غير تغطية كاملة', [
                  for (final u in o.uncovered)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('الناقص ${_money(u['shortfall'] as num)}'),
                      subtitle: Text(
                        'من ${_money(u['goods_value'] as num)} · ${_date(u['created_at'])}',
                      ),
                    ),
                ]),
              _section('الحركة', [
                if (o.ledger.isEmpty) const Text('مفيش حركة لسه.'),
                for (final l in o.ledger)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(_ledgerKind(l['kind'] as String)),
                    subtitle: Text(_date(l['created_at'])),
                    trailing: Text(
                      '${(l['amount'] as num) > 0 ? '+' : ''}'
                      '${(l['amount'] as num).toStringAsFixed(2)}',
                    ),
                  ),
              ]),
            ],
          ),
        );
      },
    );
  }
}
