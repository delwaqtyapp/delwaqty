import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/platform/secure_screen.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/customer/id_verification/data/id_verification_repository.dart';
import 'package:delwaqty/features/customer/id_verification/presentation/id_verification_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The customer ID-verification submission sheet (578 client half).
///
/// One job: photograph the national ID, send the request. The photo goes to
/// the private identity-documents bucket (`<uid>/verification/...`), the
/// server validates the path and notifies the owner. The sheet is reachable
/// from the profile status item in the not-submitted and rejected states.
class IdVerificationSheet extends ConsumerStatefulWidget {
  const IdVerificationSheet({super.key, this.pickImage});

  /// Test seam: returns the picked photo, or null when cancelled.
  final Future<({Uint8List bytes, String name})?> Function()? pickImage;

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const IdVerificationSheet(),
    );
  }

  @override
  ConsumerState<IdVerificationSheet> createState() =>
      _IdVerificationSheetState();
}

class _IdVerificationSheetState extends ConsumerState<IdVerificationSheet> {
  ({Uint8List bytes, String name, String? tempPath})? _photo;
  bool _busy = false;
  bool _done = false;
  String? _error;

  // The sheet shows a national ID photo: block screenshots and the
  // recent-apps preview while it is open.
  @override
  void initState() {
    super.initState();
    unawaited(SecureScreen.set(true));
  }

  @override
  void dispose() {
    unawaited(SecureScreen.set(false));
    super.dispose();
  }

  Future<void> _pick() async {
    final custom = widget.pickImage;
    ({Uint8List bytes, String name, String? tempPath})? picked;
    if (custom != null) {
      final c = await custom();
      if (c != null) picked = (bytes: c.bytes, name: c.name, tempPath: null);
    } else {
      final f = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        imageQuality: 85,
      );
      if (f != null) {
        picked = (bytes: await f.readAsBytes(), name: f.name, tempPath: f.path);
      }
    }
    if (picked == null || !mounted) return;
    setState(() {
      _photo = picked;
      _error = null;
    });
  }

  /// The picker leaves a copy of the photo in the app cache; remove it once
  /// the upload has run so the ID photo does not linger on disk.
  Future<void> _deleteTempCopy(String? tempPath) async {
    if (tempPath == null) return;
    try {
      final f = File(tempPath);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> _submit() async {
    final photo = _photo;
    if (photo == null || _busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final repo = ref.read(idVerificationRepositoryProvider);
    String? path;
    try {
      try {
        path = await repo.uploadIdCard(
          bytes: photo.bytes,
          fileName: photo.name,
        );
      } finally {
        await _deleteTempCopy(photo.tempPath);
      }
      await repo.submit(path);
    } on IdVerificationException catch (e) {
      if (path != null) await repo.removeDocument(path);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (e.failure) {
          IdVerificationFailure.alreadyPending =>
            l10n.idVerificationAlreadyPending,
          IdVerificationFailure.alreadyVerified =>
            l10n.idVerificationAlreadyVerified,
          IdVerificationFailure.unsupportedType =>
            l10n.idVerificationUnsupportedType,
          IdVerificationFailure.tooLarge => l10n.idVerificationTooLarge,
          _ => l10n.idVerificationSubmitFailed,
        };
      });
      return;
    } catch (_) {
      if (path != null) await repo.removeDocument(path);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.idVerificationSubmitFailed;
      });
      return;
    }
    ref.invalidate(idVerificationStatusProvider);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = context.colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: _done ? _buildSuccess(l10n, cs) : _buildForm(l10n, cs),
    );
  }

  Widget _buildSuccess(AppLocalizations l10n, ColorScheme cs) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: AppSpacing.lg),
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: Colors.green.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check_rounded, color: Colors.green, size: 44),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          l10n.idVerificationSuccessTitle,
          style: context.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          l10n.idVerificationSuccessBody,
          textAlign: TextAlign.center,
          style: context.textTheme.bodyMedium?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }

  Widget _buildForm(AppLocalizations l10n, ColorScheme cs) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.idVerificationTitle,
          textAlign: TextAlign.center,
          style: context.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          l10n.idVerificationSheetIntro,
          textAlign: TextAlign.center,
          style: context.textTheme.bodyMedium?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        InkWell(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
          onTap: _busy ? null : _pick,
          child: Container(
            height: 180,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
              border: Border.all(
                color: cs.primary.withValues(alpha: 0.5),
                style: BorderStyle.solid,
                width: 1.5,
              ),
              color: cs.primary.withValues(alpha: 0.04),
            ),
            clipBehavior: Clip.antiAlias,
            child: _photo == null
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.photo_library_outlined,
                        size: 44,
                        color: cs.primaryForeground,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        l10n.idVerificationPickPhoto,
                        style: context.textTheme.titleMedium?.copyWith(
                          color: cs.primaryForeground,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(_photo!.bytes, fit: BoxFit.cover),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          decoration: const BoxDecoration(
                            color: Colors.green,
                            shape: BoxShape.circle,
                          ),
                          padding: const EdgeInsets.all(4),
                          child: const Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 8,
                        left: 8,
                        right: 8,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.d20,
                              ),
                            ),
                            child: Text(
                              l10n.idVerificationRetakePhoto,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 14,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                l10n.idVerificationPrivacy,
                style: context.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: context.textTheme.bodySmall?.copyWith(color: cs.error),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _photo == null || _busy ? null : _submit,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.idVerificationSubmit),
        ),
      ],
    );
  }
}

/// Status pill shown on the profile status item.
class IdVerificationStatusPill extends StatelessWidget {
  const IdVerificationStatusPill({super.key, required this.status});

  final IdVerificationStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = context.colorScheme;
    final (label, color) = switch (status) {
      IdVerificationStatus.pending => (l10n.idVerificationPending, cs.tertiary),
      IdVerificationStatus.verified => (
        l10n.idVerificationVerified,
        Colors.green,
      ),
      IdVerificationStatus.rejected => (l10n.idVerificationRejected, cs.error),
      _ => (l10n.idVerificationNone, cs.outline),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpacing.d20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status == IdVerificationStatus.verified) ...[
            Icon(Icons.check_circle_rounded, size: 14, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: context.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

/// The profile status item: title, per-state subtitle, status pill. Tapping
/// opens the submit sheet in the not-submitted and rejected states only.
class IdVerificationStatusTile extends ConsumerWidget {
  const IdVerificationStatusTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final cs = context.colorScheme;
    final record =
        ref.watch(idVerificationStatusProvider).asData?.value ??
        IdVerificationRecord.none;
    final status = record.status;
    final tappable =
        status == IdVerificationStatus.none ||
        status == IdVerificationStatus.rejected ||
        status == IdVerificationStatus.cancelled;
    final subtitle = switch (status) {
      IdVerificationStatus.pending => l10n.idVerificationPendingSubtitle,
      IdVerificationStatus.verified => l10n.idVerificationVerifiedSubtitle,
      IdVerificationStatus.rejected =>
        (record.rejectionReason ?? '').isNotEmpty
            ? l10n.idVerificationRejectedReason(record.rejectionReason!)
            : l10n.idVerificationRejected,
      _ => l10n.idVerificationNoneSubtitle,
    };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      minVerticalPadding: 10,
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: cs.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
          border: Border.all(color: cs.primary.withValues(alpha: 0.16)),
        ),
        child: Icon(
          Icons.badge_outlined,
          size: 20,
          color: cs.primaryForeground,
        ),
      ),
      title: Text(
        l10n.idVerificationTitle,
        style: context.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w700,
          color: cs.onSurface,
        ),
      ),
      // At 320 dp with text scale 2 the pill cannot share a row with the
      // title (#312), so it sits under the subtitle instead.
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            subtitle,
            style: context.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          // Scale down rather than overflow when the label outgrows the
          // tile at large text scale (75 px right overflow, profile test).
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: IdVerificationStatusPill(status: status),
          ),
        ],
      ),
      trailing: tappable
          ? Icon(
              // chevron_right mirrors in RTL (matchTextDirection), so
              // one icon points forward in both directions. Picking
              // chevron_left in RTL would render pointing right:
              // backwards.
              Icons.chevron_right_rounded,
              size: 20,
              color: cs.onSurfaceVariant.withValues(alpha: 0.7),
            )
          : null,
      onTap: tappable ? () => IdVerificationSheet.show(context) : null,
    );
  }
}
