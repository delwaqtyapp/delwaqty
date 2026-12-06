import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/barcode_scanner_page.dart';

typedef PullCamera = Future<Uint8List?> Function();

/// The captain pulls the customer's delivery code at the door.
///
/// 896 shipped the six-digit code and the QR on the server with no screen to
/// pull them from, which made the code unreachable from the app. This is that
/// screen, and it exists for one reason: a refusal claim has to be able to prove
/// the captain pulled the code while the order was still with the customer.
///
/// ONE IDENTITY. A delivery is addressed by its ride id - `DeliveryOrder.id` -
/// everywhere: the storage key, the pull record, the photo record and every call
/// this screen makes. The order id is a different identifier and the screen never
/// carries it; the migration derives it from the ride in the same transaction
/// (`rides.order_id`), because the money rules key off the order and the app does
/// not have it. Mixing the two is how evidence gets attached to the wrong
/// delivery, so there is exactly one of them here.
///
/// NOTHING IS CLAIMED THAT DID NOT HAPPEN. Every write reports its own answer:
/// the screen says a pull was recorded only when the server returned ok, and it
/// says so plainly when it was not. A failure never disables the retry.
class DeliveryCodePullPage extends StatefulWidget {
  const DeliveryCodePullPage({
    super.key,
    required this.rideId,
    required this.driverId,
    this.canAttach = true,
    this.camera,
  });

  /// The delivery's ride id. The only identity this screen uses.
  final String rideId;
  final String driverId;

  /// False when the order is not assigned to this captain. The screen then
  /// offers no evidence path at all, instead of uploading a photo the server
  /// will refuse to attach.
  final bool canAttach;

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
  int? _lockedMinutes;

  /// The pull row the server actually wrote, when it wrote one.
  int? _pullId;
  bool _pullAttempted = false;

  /// Set only after the bytes are in the bucket, so a failed attach can be
  /// retried without uploading the photo a second time.
  String? _uploadedPath;

  /// True only when the server confirmed the attach.
  bool _attached = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  SupabaseClient get _client => Supabase.instance.client;

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    final entered = _code.text.trim();
    if (entered.length != 6) {
      setState(() => _error = l10n.deliveryCodePullSixDigitsHint);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      final raw = await _client.rpc(
        'captain_confirm_delivery_code_for_ride',
        params: {'p_ride_id': widget.rideId, 'p_code': entered},
      );
      final result = Map<String, dynamic>.from(raw as Map);
      if (!mounted) return;
      if (result['ok'] == true) {
        setState(() {
          _busy = false;
          _note = l10n.deliveryCodePullConfirmed;
        });
        Navigator.of(context).pop(true);
        return;
      }
      final code = result['code'] as String? ?? 'UNKNOWN';
      setState(() {
        _busy = false;
        _lockedMinutes = (result['minutes_left'] as num?)?.toInt();
        _error = switch (code) {
          'INVALID_CODE' => l10n.deliveryCodePullWrongCode(
            (result['attempts_left'] as num?)?.toInt() ?? 0,
          ),
          'LOCKED' =>
            result['message_ar'] as String? ?? l10n.deliveryCodePullLocked,
          'CODE_ALREADY_USED' => l10n.deliveryCodePullAlreadyUsed,
          'NO_CODE' => l10n.deliveryCodePullNoCode,
          'NOT_A_DRIVER' => l10n.deliveryCodePullNotYourOrder,
          'NOT_FOUND' => l10n.deliveryCodePullNotFound,
          'UNAUTHENTICATED' => l10n.deliveryCodePullSignInAgain,
          _ => l10n.deliveryCodePullCannotAccept,
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.deliveryCodePullOffline;
      });
    }
  }

  Future<void> _scan() async {
    final l10n = AppLocalizations.of(context);
    final scanned = await BarcodeScannerPage.show(context);
    if (scanned == null || !mounted) return;
    final digits = scanned.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      setState(() => _error = l10n.deliveryCodePullScanNoDigits);
      return;
    }
    _code.text = digits.length >= 6 ? digits.substring(0, 6) : digits;
    setState(() {});
  }

  /// The customer will not open the code, or the camera itself failed. The
  /// record of the attempt is the whole point of this path, so the answer is
  /// read and reported, not assumed: a failure here says so and leaves the
  /// button live.
  Future<void> _codeUnavailable() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
      _pullAttempted = true;
    });
    final result = await _tryRpc('captain_record_qr_pull', {
      'p_ride_id': widget.rideId,
      'p_outcome': 'customer_refused_to_show',
    });
    if (!mounted) return;
    final ok = result != null && result['ok'] == true;
    setState(() {
      _busy = false;
      _pullId = ok ? (result['pull_id'] as num?)?.toInt() : null;
      _note = ok ? l10n.deliveryCodePullAttemptRecorded : null;
      _error = ok ? null : l10n.deliveryCodePullAttemptNotRecorded;
    });
  }

  Future<void> _attachPhoto() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    String? path = _uploadedPath;
    if (path == null) {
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
        // The bucket path is the ride id, which is also the identity every call
        // on this screen uses.
        path = await DeliveryProofApi().upload(widget.rideId, bytes);
      } on DeliveryProofException catch (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = e.code == 'INVALID_PHOTO'
              ? l10n.deliveryCodePullPhotoInvalid
              : l10n.deliveryCodePullPhotoUploadFailed;
        });
        return;
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = l10n.deliveryCodePullPhotoUploadFailed;
        });
        return;
      }
      if (!mounted) return;
      setState(() => _uploadedPath = path);
    }

    final result = await _tryRpc('captain_attach_qr_photo', {
      'p_ride_id': widget.rideId,
      'p_path': path,
    });
    if (!mounted) return;
    final ok = result != null && result['ok'] == true;
    final paired = ok && result['paired'] == true;
    setState(() {
      _busy = false;
      _attached = ok;
      _note = ok
          ? (paired
                ? l10n.deliveryCodePullPhotoLinked
                : l10n.deliveryCodePullPhotoNotLinkedRecent)
          : null;
      _error = ok ? null : l10n.deliveryCodePullPhotoNotLinked;
    });
  }

  /// Returns the server's answer, or null when the call itself failed. Null and
  /// a refusal are different things and the screen says which happened.
  Future<Map<String, dynamic>?> _tryRpc(
    String name,
    Map<String, dynamic> params,
  ) async {
    try {
      final raw = await _client.rpc(name, params: params);
      return Map<String, dynamic>.from(raw as Map);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final canRetryPull = !_busy && _pullId == null;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.deliveryCodePullCustomerCode)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.deliveryCodePullIntro,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: l10n.deliveryCodePullCustomerCode,
                  counterText: '',
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(l10n.deliveryCodePullConfirmCode),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: _busy ? null : _scan,
                icon: const Icon(Icons.qr_code_scanner),
                label: Text(l10n.deliveryCodePullScanQr),
              ),
              if (_note != null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  _note!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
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
                Text(l10n.deliveryCodePullUnlockIn(_lockedMinutes!)),
              ],
              const Divider(height: AppSpacing.xl),
              Text(
                l10n.deliveryCodePullCustomerRefusesTitle,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                widget.canAttach
                    ? l10n.deliveryCodePullRefusalHowTo
                    : l10n.deliveryCodePullNotAssignedBody,
                style: theme.textTheme.bodySmall,
              ),
              if (widget.canAttach) ...[
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton(
                  onPressed: canRetryPull ? _codeUnavailable : null,
                  child: Text(
                    _pullId == null
                        ? (_pullAttempted
                              ? l10n.deliveryCodePullRetryAttempt
                              : l10n.deliveryCodePullCustomerRefused)
                        : l10n.deliveryCodePullAttemptIsRecorded,
                  ),
                ),
                if (_pullAttempted) ...[
                  const SizedBox(height: AppSpacing.sm),
                  FilledButton.tonalIcon(
                    onPressed: _busy || _attached ? null : _attachPhoto,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(
                      _attached
                          ? l10n.deliveryCodePullPhotoIsLinked
                          : (_uploadedPath == null
                                ? l10n.deliveryCodePullPhotographCode
                                : l10n.deliveryCodePullLinkPhoto),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
