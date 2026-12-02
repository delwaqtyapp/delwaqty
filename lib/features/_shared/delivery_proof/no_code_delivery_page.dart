import 'package:flutter/services.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:delwaqty/core/errors/commission_rate_reporting.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import 'delivery_proof_api.dart';

typedef ProofCamera = Future<Uint8List?> Function();

class NoCodeDeliveryPage extends ConsumerStatefulWidget {
  const NoCodeDeliveryPage({
    super.key,
    required this.rideId,
    required this.driverId,
    this.camera,
  });
  final String rideId, driverId;
  final ProofCamera? camera;
  @override
  ConsumerState<NoCodeDeliveryPage> createState() => _NoCodeDeliveryPageState();
}

class _NoCodeDeliveryPageState extends ConsumerState<NoCodeDeliveryPage> {
  final _reason = TextEditingController();
  Uint8List? _bytes;
  String? _path, _choice, _error;
  bool _busy = false;
  @override
  void dispose() {
    _reason.dispose();
    _bytes = null;
    super.dispose();
  }

  Future<void> _camera() async {
    setState(() => _busy = true);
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
      if (bytes != null) {
        proofImageExtension(bytes);
        if (mounted)
          setState(() {
            _bytes = bytes;
            _path = null;
            _error = null;
          });
      }
    } catch (e) {
      if (mounted)
        setState(
          () => _error =
              e is PlatformException && e.code.toLowerCase().contains('denied')
              ? AppLocalizations.of(context).podCameraDenied
              : AppLocalizations.of(context).podInvalidPhoto,
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final l = AppLocalizations.of(context);
    final reason = switch (_choice) {
      'absent' => 'customer_absent',
      'code' => 'code_failed',
      _ => _reason.text.trim(),
    };
    if (reason.length < 3 || reason.length > 300) {
      setState(() => _error = l.podReasonRequired);
      return;
    }
    if (_busy || _bytes == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(deliveryProofApiProvider);
      _path ??= await api.upload(widget.rideId, _bytes!);
      await api.completeNoCode(
        rideId: widget.rideId,
        driverId: widget.driverId,
        path: _path!,
        reason: reason,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      // A lost response can follow a committed completion. Reconcile before
      // telling the captain it failed; do not create another upload on retry.
      try {
        final proof = await ref
            .read(deliveryProofApiProvider)
            .read(widget.rideId);
        if (proof.status == 'completed' &&
            proof.method == 'photo_no_code' &&
            proof.photoPath == _path) {
          if (mounted) Navigator.pop(context, true);
          return;
        }
      } catch (_) {
        /* A failed read cannot prove completion. */
      }
      if (mounted)
        setState(
          () => _error = switch (error) {
            DeliveryProofException(code: 'forbidden' || 'not_your_delivery') =>
              l.podNotAssigned,
            DeliveryProofException(code: 'invalid_transition') =>
              l.podWrongState,
            DeliveryProofException(code: 'driver_not_operational') =>
              l.driverNotOperational,
            // The server raise arrives two ways: as a {success:false,
            // reason} refusal (thrown above as DeliveryProofException) or
            // as the raw PostgREST error from the RPC throw. Either way
            // the driver gets the localized commission sentence, not the
            // generic proof error. Anything else keeps l.podError: it is
            // the proof-specific sentence ("your delivery has not been
            // confirmed"), which appErrorText's generic mapping would lose.
            DeliveryProofException(code: 'COMMISSION_RATE_MISSING') =>
              l.checkoutCommissionRateMissing,
            _ when isCommissionRateMissingError(error) =>
              l.checkoutCommissionRateMissing,
            _ => l.podError,
          },
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            l.podTitle,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        body: ListView(
          padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
          children: [
            Text(l.podPhotoHint),
            const SizedBox(height: AppSpacing.lg),
            if (_bytes != null) ...[
              Image.memory(
                _bytes!,
                height: AppSpacing.d96 * 2,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Text(l.podInvalidPhoto),
              ),
              Text(l.podReady),
              const SizedBox(height: AppSpacing.md),
            ],
            OutlinedButton.icon(
              onPressed: _busy ? null : _camera,
              icon: const Icon(Icons.camera_alt_outlined),
              label: Text(_bytes == null ? l.podPhoto : l.podRetryPhoto),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(l.podReason, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final c in ['absent', 'code', 'other'])
                  ChoiceChip(
                    label: Text(switch (c) {
                      'absent' => l.podAbsent,
                      'code' => l.podCodeFailed,
                      _ => l.podOther,
                    }),
                    labelStyle: TextStyle(
                      fontFamily: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.fontFamily,
                    ),
                    selected: _choice == c,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() => _choice = c),
                  ),
              ],
            ),
            if (_choice == 'other')
              TextField(
                controller: _reason,
                maxLength: 300,
                minLines: 2,
                maxLines: 4,
                enabled: !_busy,
                decoration: InputDecoration(labelText: l.podReasonText),
              ),
            const SizedBox(height: AppSpacing.lg),
            Text(l.podFlag),
            if (_bytes == null || _choice == null) Text(l.podDisabledHint),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: _busy || _bytes == null || _choice == null
                  ? null
                  : _submit,
              child: Text(
                l.podSubmit,
                style: TextStyle(
                  fontFamily: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.fontFamily,
                ),
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
