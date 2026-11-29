import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../providers/provider_verification_providers.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';

class ProviderVerificationPage extends ConsumerStatefulWidget {
  const ProviderVerificationPage({super.key});

  @override
  ConsumerState<ProviderVerificationPage> createState() =>
      _ProviderVerificationPageState();
}

class _ProviderVerificationPageState
    extends ConsumerState<ProviderVerificationPage> {
  PlatformFile? _idCardFile;
  PlatformFile? _photoFile;
  bool _busy = false;
  String? _error;
  bool _submitted = false;

  Future<void> _pick(bool isIdCard) async {
    final result = await FilePicker.pickFiles(type: FileType.image);
    if (result.isEmpty) return;
    final file = result.first;
    setState(() {
      if (isIdCard) {
        _idCardFile = file;
      } else {
        _photoFile = file;
      }
    });
  }

  Future<String> _upload(PlatformFile? file, String field) async {
    if (file == null) {
      throw Exception('$field is required');
    }
    final bytes = await file.readAsBytes();
    return ref
        .read(providerVerificationRepositoryProvider)
        .uploadDoc('${field}_${file.name}', bytes);
  }

  Future<void> _submit(bool reapply) async {
    final l10n = AppLocalizations.of(context);
    if (_busy || _submitted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final idCardUrl = await _upload(_idCardFile, 'id_card');
      final photoUrl = await _upload(_photoFile, 'profile_photo');
      final repo = ref.read(providerVerificationRepositoryProvider);
      if (reapply) {
        await repo.reapplyVerification(idCardUrl, photoUrl);
      } else {
        final res = await repo.submitVerification(idCardUrl, photoUrl);
        if (res['ok'] == false && res['code'] == 'USE_REAPPLY') {
          await repo.reapplyVerification(idCardUrl, photoUrl);
        }
      }
      if (mounted) {
        setState(() => _submitted = true);
        ref.invalidate(providerVerificationProvider);
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.documentsSubmittedForReview)),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = appErrorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(providerVerificationProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.verification)),
      body: state.when(
        loading: () =>
            const Center(child: GenieLoader(kind: GenieKind.loaderSpin)),
        error: (e, _) => ErrorState(
          art: GenieKind.error,
          message: l10n.failedToLoad,
          retryLabel: l10n.errorRetryCta,
          onRetry: () => ref.invalidate(providerVerificationProvider),
        ),
        data: (data) {
          final status = data['verification_status'] as String?;
          final reason = data['rejection_reason'] as String?;
          final idCard = data['id_card_url'] as String?;
          final photo = data['profile_photo_url'] as String?;
          final submitted = status == 'pending' || _submitted;
          final rejected = status == 'rejected';
          final approved = status == 'approved';

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (approved)
                Card(
                  color: Colors.green,
                  child: ListTile(
                    leading: const Icon(Icons.verified, color: Colors.white),
                    title: Text(
                      l10n.verified,
                      style: const TextStyle(color: Colors.white),
                    ),
                    trailing: const GenieArt(
                      kind: GenieKind.verifyApproved,
                      size: 40,
                      artSize: 56,
                    ),
                  ),
                )
              else if (submitted)
                Card(
                  color: Colors.orange,
                  child: ListTile(
                    leading: const Icon(
                      Icons.hourglass_top,
                      color: Colors.white,
                    ),
                    title: Text(
                      l10n.pendingReview,
                      style: const TextStyle(color: Colors.white),
                    ),
                    trailing: const GenieArt(
                      kind: GenieKind.verifyPending,
                      size: 40,
                      artSize: 56,
                    ),
                  ),
                )
              else if (rejected)
                // Rejected is a single state: one card that carries the
                // reason, with the reapply action in the form below.
                Card(
                  color: Colors.red.shade50,
                  child: ListTile(
                    leading: const Icon(Icons.error_outline, color: Colors.red),
                    title: Text(l10n.rejected),
                    subtitle: (reason != null && reason.isNotEmpty)
                        ? Text(reason)
                        : null,
                  ),
                )
              else
                Card(
                  color: Colors.grey,
                  child: ListTile(title: Text(l10n.notSubmitted)),
                ),
              if (!approved) ...[
                const SizedBox(height: 16),
                ListTile(
                  title: Text(l10n.idCard),
                  subtitle: Text(
                    _idCardFile?.name ??
                        (idCard != null && idCard.isNotEmpty
                            ? l10n.done
                            : l10n.notUploaded),
                  ),
                  trailing: TextButton(
                    onPressed: _busy ? null : () => _pick(true),
                    child: Text(l10n.choose),
                  ),
                ),
                ListTile(
                  title: Text(l10n.profilePhoto),
                  subtitle: Text(
                    _photoFile?.name ??
                        (photo != null && photo.isNotEmpty
                            ? l10n.done
                            : l10n.notUploaded),
                  ),
                  trailing: TextButton(
                    onPressed: _busy ? null : () => _pick(false),
                    child: Text(l10n.choose),
                  ),
                ),
                const SizedBox(height: 16),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                ElevatedButton(
                  onPressed: _busy || submitted || approved
                      ? null
                      : () => _submit(rejected),
                  child: _busy
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(rejected ? l10n.reapply : l10n.submit),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
