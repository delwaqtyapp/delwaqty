import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/barcode_scanner_page.dart';

typedef PullCamera = Future<Uint8List?> Function();

/// The captain pulls the customer's delivery code at the door.
///
/// 896 shipped the server side of the six-digit code and the QR with no screen
/// to pull it from, which made the code unreachable from the app. This is that
/// screen. It exists because a refusal claim has to be able to prove the
/// captain pulled the code while the order was still with the customer: a
/// claim with no pull is a claim with nothing behind it.
///
/// What it records, in order:
///   1. every submitted code goes to captain_confirm_delivery_code, which
///      answers with the outcome and the attempts left (896);
///   2. the pull itself is sent to captain_record_qr_pull, best effort, so a
///      captain whose camera fails, or whose customer will not open the code,
///      still leaves a timestamped record that he tried. That function and its
///      table ship with the capture migration; until it exists the call is
///      ignored and nothing else breaks;
///   3. the photo of the customer's QR on his own phone goes into the private
///      delivery-proofs bucket through the same upload the no-code path uses,
///      and its path is offered to captain_attach_qr_photo, also best effort.
///
/// Nothing here decides money. The code settles the order the way it always
/// did; the records are what a later refusal claim is judged on.
class DeliveryCodePullPage extends StatefulWidget {
  const DeliveryCodePullPage({
    super.key,
    required this.orderId,
    required this.driverId,
    this.camera,
  });

  final String orderId;
  final String driverId;

  /// Injectable so the screen can be tested without a camera.
  final PullCamera? camera;

  @override
  State<DeliveryCodePullPage> createState() => _DeliveryCodePullPageState();
}

class _DeliveryCodePullPageState extends State<DeliveryCodePullPage> {
  final TextEditingController _code = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _note;
  int? _attemptsLeft;
  int? _lockedMinutes;
  String? _photoPath;
  bool _showPhotoStep = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  SupabaseClient get _client => Supabase.instance.client;

  Future<void> _submit() async {
    final entered = _code.text.trim();
    if (entered.length != 6) {
      setState(() => _error = 'الكود ٦ أرقام. اكتبه زي ما هو عند العميل.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      final raw = await _client.rpc(
        'captain_confirm_delivery_code',
        params: {'p_order_id': widget.orderId, 'p_code': entered},
      );
      final result = Map<String, dynamic>.from(raw as Map);
      if (!mounted) return;
      if (result['ok'] == true) {
        setState(() {
          _busy = false;
          _note = 'تم تأكيد الاستلام بالكود.';
        });
        Navigator.of(context).pop(true);
        return;
      }
      final code = result['code'] as String? ?? 'UNKNOWN';
      setState(() {
        _busy = false;
        _attemptsLeft = (result['attempts_left'] as num?)?.toInt();
        _lockedMinutes = (result['minutes_left'] as num?)?.toInt();
        _error = switch (code) {
          'INVALID_CODE' =>
            'الكود غلط. فاضل ${(result['attempts_left'] as num?)?.toInt() ?? 0} محاولات قبل ما الطلب يتقفل مؤقتًا.',
          'LOCKED' =>
            result['message_ar'] as String? ??
                'الطلب مقفول مؤقتًا بعد محاولات كتير. جرّب بعد شوية.',
          'CODE_ALREADY_USED' => 'الكود ده اتستخدم قبل كده. متسجلش عندك حاجة.',
          'NO_CODE' => 'الطلب ده مفيهوش كود. استخدم زرار تأكيد الاستلام العادي.',
          'NOT_A_DRIVER' => 'الطلب ده مش معاك.',
          'NOT_FOUND' => 'مش لاقيين الطلب ده.',
          'UNAUTHENTICATED' => 'سجّل الدخول تاني وجرّب.',
          _ => 'مش عارفين نقبل الكود دلوقتي. جرّب تاني.',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'مش عارفين نوصّل للسيرفر دلوقتي. جرّب تاني.';
      });
    }
  }

  Future<void> _scan() async {
    final scanned = await BarcodeScannerPage.show(context);
    if (scanned == null || !mounted) return;
    // A QR here carries the same six digits the customer reads out. Keep only
    // digits so a URL-shaped QR payload still lands on the code.
    final digits = scanned.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      setState(() => _error = 'الكود اللي اتقرا مفيهوش أرقام. جرّب تقرا تاني.');
      return;
    }
    _code.text = digits.length >= 6 ? digits.substring(0, 6) : digits;
    setState(() {});
  }

  /// The customer will not open the code, or the camera itself failed. Either
  /// way the captain tried, and that attempt has to leave a record or a later
  /// refusal claim has nothing to stand on.
  Future<void> _codeUnavailable() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    await _tryRpc('captain_record_qr_pull', {
      'p_order_id': widget.orderId,
      'p_outcome': 'customer_refused_to_show',
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _showPhotoStep = true;
      _note = 'اتسجل إنك حاولت تسحب الكود. صوّر شاشة الكود عند العميل عشان البلاغ يبقى كامل.';
    });
  }

  Future<void> _takeQrPhoto() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Uint8List? bytes;
      if (widget.camera != null) {
        bytes = await widget.camera!();
      } else {
        final image = await ImagePicker().pickImage(
          source: ImageSource.camera,
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 85,
        );
        if (image != null) {
          if (await image.length() > 10485760)
            throw const DeliveryProofException('INVALID_PHOTO');
          bytes = await image.readAsBytes();
        }
      }
      if (bytes == null) {
        if (!mounted) return;
        setState(() => _busy = false);
        return;
      }
      final path = await DeliveryProofApi().upload(widget.orderId, bytes);
      await _tryRpc('captain_attach_qr_photo', {
        'p_order_id': widget.orderId,
        'p_path': path,
      });
      if (!mounted) return;
      setState(() {
        _busy = false;
        _photoPath = path;
        _note = 'الصورة اتسجلت. كمّل البلاغ من شاشة الطلب.';
      });
    } on DeliveryProofException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.code == 'INVALID_PHOTO'
            ? 'الصورة كبيرة أو مش صورة. جرّب صورة تانية.'
            : 'مش عارفين نرفع الصورة دلوقتي. جرّب تاني.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'مش عارفين نرفع الصورة دلوقتي. جرّب تاني.';
      });
    }
  }

  /// Best effort on purpose: the recorders ship with the capture migration and
  /// a missing function must not block the captain at the door. A failure here
  /// costs the record, never the delivery.
  Future<void> _tryRpc(String name, Map<String, dynamic> params) async {
    try {
      await _client.rpc(name, params: params);
    } catch (_) {
      // ignored: see above.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('كود العميل')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'اسحب كود العميل قبل ما تسلّم الطلب. الكود ٦ أرقام، ولو معندوش QR اكتبه بإيدك.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'كود العميل',
                  counterText: '',
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: const Text('تأكيد الكود'),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: _busy ? null : _scan,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('امسح الـ QR'),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_note != null)
                Text(
                  _note!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _error!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
              if (_lockedMinutes != null && _lockedMinutes! > 0) ...[
                const SizedBox(height: AppSpacing.sm),
                Text('فاضل ${_lockedMinutes!} دقيقة على ما الطلب يتفتح تاني.'),
              ],
              const Divider(height: AppSpacing.xl),
              Text(
                'العميل مش راضي يفتح الكود؟',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'سجّل إنك حاولت، وصوّر شاشة الكود عند العميل، وبعدها بلّغ من شاشة الطلب إن العميل رفض الاستلام.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton(
                onPressed: _busy || _showPhotoStep ? null : _codeUnavailable,
                child: const Text('العميل رفض يفتح الكود'),
              ),
              if (_showPhotoStep) ...[
                const SizedBox(height: AppSpacing.sm),
                FilledButton.tonalIcon(
                  onPressed: _busy || _photoPath != null ? null : _takeQrPhoto,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(
                    _photoPath == null
                        ? 'صوّر شاشة الكود عند العميل'
                        : 'الصورة اتسجلت',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
