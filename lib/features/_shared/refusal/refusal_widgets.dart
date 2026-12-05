import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_api.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Door refusal, goods return and redelivery (migration 806): the three small
/// panels for the captain, the merchant and the customer. Every number shown
/// comes from the server (get_refusal_status); nothing is computed here.
///
/// Strings are Arabic constants on purpose so the panels do not depend on ARB
/// keys that do not exist yet; moving them into l10n is a follow-up.

/// A human sentence for a server code. Unknown codes fall back to a generic
/// sentence, never the raw code.
String refusalErrorText(Object error) {
  final text = error.toString();
  const map = <String, String>{
    'BUCKET_NOT_DECIDED':
        'الخاصية دي لسه مش جاهزة. بلّغ الإدارة وكمّل التوصيل بالطريقة العادية.',
    'WINDOW_NOT_DECIDED':
        'الخاصية دي لسه مش جاهزة. بلّغ الإدارة وكمّل التوصيل بالطريقة العادية.',
    'ARRIVAL_NOT_RECORDED': 'سجّل وصولك للعميل الأول، وبعدها بلّغ بالرفض.',
    'DOOR_PHOTO_REQUIRED': 'صورة الباب مطلوبة قبل تسجيل الرفض.',
    'ABSENT_TOO_EARLY':
        'لسه بدري على "مش موجود". استنى المدة المحددة بعد وصولك وبعدها سجّل.',
    'CALL_ATTEMPT_NOT_LOGGED': 'سجّل إنك حاولت تكلم العميل الأول، وبعدها بلّغ.',
    'ORDER_RETURNING': 'الطلب مرتجع ومش بينفع يتقفل كتسليم.',
    'UNAUTHENTICATED': 'لازم تدخل تاني.',
    'TOO_FAR': 'لسه بعيد عن مكان التسليم. قرّب من العنوان وجرّب تاني.',
    'LOCATION_STALE': 'موقعك قديم. افتح الـ GPS واستنى ثواني وجرّب تاني.',
    'NO_DELIVERY_POINT': 'الطلب ملوش نقطة تسليم على الخريطة. كلّم الدعم.',
    'NOT_OUT_FOR_DELIVERY': 'الطلب مش في مرحلة التوصيل.',
    'FORBIDDEN': 'مش مسموح لك بالإجراء ده.',
    'NOT_RETURNING': 'الطلب مش في حالة مرتجع.',
    'B_NOT_ELIGIBLE': 'الطلب ده مينفعش يتربط. اختار طلب تاني.',
    'ITEMS_NOT_COVERED_BY_A':
        'أصناف الطلب الجديد مش كلها موجودة في المرتجع. اختار طلب تاني.',
    'DIFFERENT_MERCHANT': 'الطلب ده تابع لمحل تاني.',
    'INSUFFICIENT_WALLET_BALANCE': 'رصيد المحفظة مش كفاية. اشحن المحفظة وجرّب تاني.',
  };
  for (final e in map.entries) {
    if (text.contains(e.key)) return e.value;
  }
  return 'حصلت مشكلة. جرّب تاني بعد شوية.';
}

Map<String, dynamic> _checked(dynamic data) {
  final map = Map<String, dynamic>.from(data as Map);
  if (map['ok'] == false || map['success'] == false) {
    throw Exception((map['code'] ?? map['reason'] ?? 'unknown').toString());
  }
  return map;
}

Future<Map<String, dynamic>?> _status(SupabaseClient c, String orderId) async {
  final r = await c.rpc('get_refusal_status', params: {'p_order_id': orderId});
  if (r == null) return null;
  return Map<String, dynamic>.from(r as Map);
}

void _toast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// Captain: the three door decisions, then the return panel.
///
/// The arrival fact is 792's (rides.driver_at_dropoff_at, set by the delivery
/// page's own arrival action). This panel never records arrival; it only reads
/// it, so there is exactly one arrival fact in the system.
class CaptainDoorSection extends ConsumerStatefulWidget {
  const CaptainDoorSection({
    super.key,
    required this.rideId,
    this.onScanCode,
    this.onCodeFailed,
    this.onChanged,
  });
  final String rideId;

  /// Scan the customer's QR: the normal completion.
  final VoidCallback? onScanCode;

  /// The code does not work: the photo completion page (stays a completion).
  final VoidCallback? onCodeFailed;

  final VoidCallback? onChanged;

  @override
  ConsumerState<CaptainDoorSection> createState() => _CaptainDoorSectionState();
}

class _CaptainDoorSectionState extends ConsumerState<CaptainDoorSection> {
  bool _busy = false;
  String? _orderId;
  Map<String, dynamic>? _door;
  Map<String, dynamic>? _refusal;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = ref.read(supabaseClientProvider);
    try {
      final row = await c.rpc('get_door_state', params: {'p_ride_id': widget.rideId});
      final oid = row == null ? null : (row as Map)['order_id'] as String?;
      Map<String, dynamic>? st;
      if (oid != null) st = await _status(c, oid);
      if (!mounted) return;
      setState(() {
        _orderId = oid;
        _door = row == null ? null : Map<String, dynamic>.from(row as Map);
        _refusal = st;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _guard(Future<void> Function() fn) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await fn();
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      _toast(context, refusalErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _arrived => _door?['arrived'] == true;
  bool get _absentReady => _door?['absent_ready'] == true;
  int get _minWait => (_door?['min_wait_min'] as num?)?.toInt() ?? 5;

  /// The captain called and nobody answered: logged before "مش موجود" is
  /// allowed, so the 10 cannot be claimed from the pavement.
  Future<void> _callAttempt() => _guard(() async {
        _checked(await ref
            .read(supabaseClientProvider)
            .rpc('captain_log_call_attempt', params: {'p_order_id': _orderId}));
      });

  Future<void> _refuse() async {
    final input = await showModalBottomSheet<_RefusalInput>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _RefusalSheet(absentReady: _absentReady, minWait: _minWait),
    );
    if (input == null) return;
    await _guard(() async {
      final c = ref.read(supabaseClientProvider);
      final api = ref.read(deliveryProofApiProvider);
      final path = await api.upload(widget.rideId, input.photo);
      _checked(await c.rpc('captain_attach_refusal_photo', params: {
        'p_order_id': _orderId,
        'p_photo_path': path,
        'p_note': input.note,
      }));
      _checked(await c.rpc('report_delivery_refusal', params: {
        'p_order_id': _orderId,
        'p_reason': input.absent ? 'customer_absent' : 'customer_refused',
      }));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _orderId == null) return const SizedBox.shrink();
    final rs = _refusal?['return_status'] as String?;
    final comp = _refusal?['compensation'] as Map?;
    if (rs != null) {
      final status = comp?['status'] as String?;
      final amount = comp?['amount'];
      final text = switch (rs) {
        'returning' =>
          'رجّع البضاعة للمحل أو سلّمها لعميل تاني بالتنسيق مع التاجر في الشات. تعويضك $amount ج معلّق لحد ما الطلب يتقفل.',
        'returned' => status == 'paid'
            ? 'الطلب رجع للمحل. اتضاف لك $amount ج.'
            : 'الطلب رجع للمحل.',
        _ => 'البضاعة اتسلمت لعميل تاني. بتتحاسب على التوصيلة الجديدة بدل التعويض.',
      };
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(padding: const EdgeInsets.all(12), child: Text(text)),
      );
    }
    if (!_arrived) {
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text('سجّل وصولك للعميل الأول من زر "وصلت"، وبعدها تقدر تسجّل '
              'الرفض أو إن العميل مش موجود.'),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      OutlinedButton.icon(
        onPressed: _busy ? null : widget.onScanCode,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('مسح كود العميل'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _busy ? null : widget.onCodeFailed,
        icon: const Icon(Icons.pin_outlined),
        label: const Text('الكود مش شغال'),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        style: OutlinedButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error),
        onPressed: _busy ? null : _refuse,
        child: const Text('العميل رفض أو مش موجود'),
      ),
      if (!_absentReady) ...[
        const SizedBox(height: 8),
        Text(
          'قبل ما تسجّل "مش موجود": استنى $_minWait دقايق بعد وصولك وسجّل محاولة '
          'اتصال بالعميل.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        TextButton.icon(
          onPressed: _busy ? null : _callAttempt,
          icon: const Icon(Icons.phone_in_talk_outlined),
          label: const Text('اتصلت بالعميل ومحدش رد'),
        ),
      ],
    ]);
  }
}

class _RefusalInput {
  const _RefusalInput({required this.photo, required this.absent, this.note});
  final Uint8List photo;
  final bool absent;
  final String? note;
}

/// One sheet: refused or absent, an optional note, and the mandatory door
/// photo. Confirm stays disabled until the photo exists.
class _RefusalSheet extends StatefulWidget {
  const _RefusalSheet({required this.absentReady, required this.minWait});
  final bool absentReady;
  final int minWait;

  @override
  State<_RefusalSheet> createState() => _RefusalSheetState();
}

class _RefusalSheetState extends State<_RefusalSheet> {
  final _note = TextEditingController();
  Uint8List? _bytes;
  bool _absent = false;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _camera() async {
    setState(() => _busy = true);
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (image == null) return;
      if (await image.length() > 10485760) {
        _toast(context, 'الصورة كبيرة. صوّر تاني.');
        return;
      }
      final bytes = await image.readAsBytes();
      if (mounted) setState(() => _bytes = bytes);
    } catch (_) {
      if (mounted) _toast(context, 'مش قادر أفتح الكاميرا. جرّب تاني.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final note = _note.text.trim();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('العميل رفض الاستلام أو مش موجود؟',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('الطلب هيرجع للمحل. العميل مش هيتحسب عليه أي رسوم غير رسوم '
              'التوصيل اللي بيدفعها عند الباب، واللي بيتأثر هو نقاط الجدارة. '
              'صورة الباب مطلوبة.'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            ChoiceChip(
              label: const Text('رفض الاستلام'),
              selected: !_absent,
              onSelected: (_) => setState(() => _absent = false),
            ),
            ChoiceChip(
              label: const Text('مش موجود'),
              selected: _absent,
              onSelected: widget.absentReady ? (_) => setState(() => _absent = true) : null,
            ),
          ]),
          if (!widget.absentReady)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '"مش موجود" بتتفتح بعد ${widget.minWait} دقايق من وصولك ومع '
                'محاولة اتصال مسجلة.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _camera,
            icon: const Icon(Icons.camera_alt_outlined),
            label: Text(_bytes == null ? 'صوّر الباب' : 'صورة اتاخدت، صوّر تاني'),
          ),
          if (_bytes != null) ...[
            const SizedBox(height: 8),
            Image.memory(_bytes!, height: 140, fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Text('الصورة مش واضحة. صوّر تاني.')),
          ],
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            maxLength: 200,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: (_busy || _bytes == null)
                ? null
                : () => Navigator.of(context).pop(_RefusalInput(
                      photo: _bytes!,
                      absent: _absent,
                      note: note.isEmpty ? null : note,
                    )),
            child: const Text('تأكيد وتسجيل الرفض'),
          ),
        ]),
      ),
    );
  }
}

/// Merchant: a refused order is coming back. Confirm the goods, or link the
/// new order for another customer.
class MerchantReturnCard extends ConsumerStatefulWidget {
  const MerchantReturnCard({super.key, required this.orderId, this.onChanged});
  final String orderId;
  final VoidCallback? onChanged;

  @override
  ConsumerState<MerchantReturnCard> createState() => _MerchantReturnCardState();
}

class _MerchantReturnCardState extends ConsumerState<MerchantReturnCard> {
  Map<String, dynamic>? _st;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final st = await _status(ref.read(supabaseClientProvider), widget.orderId);
      if (mounted) setState(() => _st = st);
    } catch (_) {}
  }

  Future<void> _guard(Future<void> Function() fn) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await fn();
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      _toast(context, refusalErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() => _guard(() async {
        _checked(await ref
            .read(supabaseClientProvider)
            .rpc('merchant_confirm_return', params: {'p_order_id': widget.orderId}));
      });

  Future<void> _link() async {
    final c = ref.read(supabaseClientProvider);
    final rows = await c.rpc('list_redelivery_candidates', params: {'p_order_a': widget.orderId});
    if (!mounted) return;
    final list = List<Map<String, dynamic>>.from((rows as List).map((e) => Map<String, dynamic>.from(e as Map)));
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: list.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                    'مفيش طلب جديد تربطه. افتح الطلب الجديد الأول بنفس الأصناف، وبعدين ارجع هنا.'))
            : ListView(shrinkWrap: true, children: [
                const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('اختار الطلب الجديد اللي هيتسلم له',
                        style: TextStyle(fontWeight: FontWeight.bold))),
                for (final o in list)
                  ListTile(
                    title: Text('طلب رقم ${(o['id'] as String).substring((o['id'] as String).length - 6)}'),
                    subtitle: Text('${o['total_amount']} ج'),
                    onTap: () => Navigator.of(ctx).pop(o['id'] as String),
                  ),
              ]),
      ),
    );
    if (picked == null) return;
    await _guard(() async {
      _checked(await c.rpc('link_redelivery',
          params: {'p_order_a': widget.orderId, 'p_order_b': picked}));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_st?['return_status'] != 'returning') return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('العميل رفض الاستلام والكابتن راجع بالبضاعة',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text(
              'لما توصلك البضاعة أكد الاستلام. لو فيه عميل تاني قريب عايزها، اربط الطلب الجديد بدل ما ترجّعها. لو ما أكدتش خلال المهلة بيتقفل الطلب تلقائي كمرتجع.'),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
                onPressed: _busy ? null : _confirm,
                child: const Text('استلمت البضاعة')),
            OutlinedButton(
                onPressed: _busy ? null : _link,
                child: const Text('اربط طلب جديد بنفس الأصناف')),
          ]),
        ]),
      ),
    );
  }
}
