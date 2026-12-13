import 'dart:typed_data';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/upload_content_type.dart';
import 'package:delwaqty/features/admin/presentation/widgets/private_document_preview.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Why the pharmacy-license doors refused. The server owns every rule
/// (owner of the shop, the proof under the shop's own storage prefix,
/// a license number worth reading); the client only turns the RPC's
/// answer into a sentence.
enum PharmacyLicenseError { invalidNumber, invalidDocument, forbidden, other }

PharmacyLicenseError pharmacyLicenseErrorOf(Object error) {
  final text = error is PostgrestException
      ? '${error.message} ${error.details ?? ''}'
      : error.toString();
  if (text.contains('INVALID_LICENSE_NUMBER')) {
    return PharmacyLicenseError.invalidNumber;
  }
  if (text.contains('INVALID_DOCUMENT_PATH')) {
    return PharmacyLicenseError.invalidDocument;
  }
  if (text.contains('FORBIDDEN')) return PharmacyLicenseError.forbidden;
  return PharmacyLicenseError.other;
}

/// The refusal code a jsonb door answered with, or null when it
/// succeeded. The 1355 doors answer {ok:false, code:...} instead of
/// raising for a refusal the merchant can fix, so the page reads the
/// code before it celebrates.
String? pharmacyLicenseRefusalCode(Map<String, dynamic> res) {
  if (res['ok'] == true) return null;
  final code = res['code'];
  return code is String && code.isNotEmpty ? code : 'UNKNOWN';
}

/// A license number the server will read: at least three non-space
/// characters, the same floor submit_pharmacy_license enforces.
bool pharmacyLicenseNumberValid(String value) => value.trim().length >= 3;

/// The storage path a proof for [merchantId] must live at: the shop's
/// own prefix in the private pharmacy-licenses bucket, the shape the
/// bucket policies and the submit door both enforce.
String pharmacyLicenseDocumentPath(String merchantId, String fileName) =>
    'pharmacy_licenses/$merchantId/$fileName';

/// The proof bucket's size cap (1356 sets it on the bucket itself):
/// the client check only turns the bucket's refusal into a sentence
/// before the upload starts.
const int pharmacyLicenseProofMaxBytes = 10 * 1024 * 1024;

enum PharmacyLicenseProofFileCheck { ok, badType, tooBig }

/// Whether [fileName] at [sizeBytes] is a proof the bucket accepts:
/// a PDF or an image (the types uploadContentType maps for document
/// buckets), at most [pharmacyLicenseProofMaxBytes]. Type is judged
/// first, so an oversized file of a refused type still reads as a
/// type refusal.
PharmacyLicenseProofFileCheck pharmacyLicenseProofFileCheck(
  String fileName,
  int sizeBytes,
) {
  if (uploadContentType(fileName, allowPdf: true) == null) {
    return PharmacyLicenseProofFileCheck.badType;
  }
  if (sizeBytes > pharmacyLicenseProofMaxBytes) {
    return PharmacyLicenseProofFileCheck.tooBig;
  }
  return PharmacyLicenseProofFileCheck.ok;
}

/// What the status card says: the server's effective state, never
/// the raw status alone. A rejection deletes the license row, so it
/// arrives as status none carrying its reason; an approval whose
/// expiry passed (or whose proof no longer matches) arrives as
/// status approved with the server's approved verdict false.
enum PharmacyLicenseDisplayStatus {
  none,
  rejected,
  submitted,
  approved,
  expired,
  inactive,
  revoked,
}

PharmacyLicenseDisplayStatus pharmacyLicenseDisplayStatusOf({
  required String status,
  required bool approved,
  String? decisionReason,
  String? expiresAt,
  DateTime? today,
}) {
  switch (status) {
    case 'submitted':
      return PharmacyLicenseDisplayStatus.submitted;
    case 'revoked':
      return PharmacyLicenseDisplayStatus.revoked;
    case 'approved':
      if (approved) return PharmacyLicenseDisplayStatus.approved;
      final expiry = expiresAt == null ? null : DateTime.tryParse(expiresAt);
      final now = today ?? DateTime.now();
      final day = DateTime(now.year, now.month, now.day);
      if (expiry != null && expiry.isBefore(day)) {
        return PharmacyLicenseDisplayStatus.expired;
      }
      return PharmacyLicenseDisplayStatus.inactive;
    default:
      if (decisionReason != null && decisionReason.trim().isNotEmpty) {
        return PharmacyLicenseDisplayStatus.rejected;
      }
      return PharmacyLicenseDisplayStatus.none;
  }
}

/// The review step before anything is sent: the merchant reads the
/// license number and the chosen file back, and only an explicit
/// confirm lets the upload and submit run.
Future<bool> showPharmacyLicenseSubmitConfirmation(
  BuildContext context, {
  required String licenseNumber,
  required String fileName,
}) async {
  final l10n = AppLocalizations.of(context);
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.pharmacyLicenseSubmitConfirmTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.pharmacyLicenseNumberValue(licenseNumber.trim())),
          const SizedBox(height: 8),
          Text(l10n.pharmacyLicenseSubmitConfirmFile(fileName)),
          const SizedBox(height: 8),
          Text(l10n.pharmacyLicenseSubmitConfirmBody),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l10n.pharmacyLicenseSubmit),
        ),
      ],
    ),
  );
  return go == true;
}

/// The shop's license state as the server reports it (1355
/// merchant_pharmacy_license_state): status none/submitted/approved/
/// revoked, the approved verdict, and the reason a rejection or a
/// revocation left for the merchant to read.
final pharmacyLicenseStateProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, merchantId) async {
      final res = await Supabase.instance.client.rpc(
        'merchant_pharmacy_license_state',
        params: {'p_merchant_id': merchantId},
      );
      return Map<String, dynamic>.from(res as Map);
    });

Future<String> uploadPharmacyLicenseProof({
  required String merchantId,
  required String fileName,
  required Uint8List bytes,
}) async {
  final path = pharmacyLicenseDocumentPath(merchantId, fileName);
  await Supabase.instance.client.storage
      .from('pharmacy-licenses')
      .uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(
          upsert: true,
          contentType: uploadContentType(fileName, allowPdf: true),
        ),
      );
  return path;
}

Future<Map<String, dynamic>> submitPharmacyLicense({
  required String merchantId,
  required String licenseNumber,
  required String documentPath,
}) async {
  final res = await Supabase.instance.client.rpc(
    'submit_pharmacy_license',
    params: {
      'p_merchant_id': merchantId,
      'p_license_number': licenseNumber.trim(),
      'p_document_path': documentPath,
    },
  );
  return Map<String, dynamic>.from(res as Map);
}

/// The proof bytes for the in-app viewer: the private bucket serves
/// them under the owner SELECT policy, and no signed URL ever
/// leaves the app as copyable text.
Future<Uint8List> pharmacyLicenseDocumentBytes(String path) =>
    Supabase.instance.client.storage.from('pharmacy-licenses').download(path);

/// Merchant route: resolves the signed-in owner's shop, then shows
/// the page.
class MerchantPharmacyLicensePage extends ConsumerWidget {
  const MerchantPharmacyLicensePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final id = ref.watch(providerMerchantIdProvider);
    return id.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: Text(l10n.pharmacyLicenseTitle)),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.pharmacyLicenseFailed),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => ref.invalidate(providerMerchantIdProvider),
                icon: const Icon(Icons.refresh_rounded),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      ),
      data: (merchantId) => PharmacyLicensePage(merchantId: merchantId),
    );
  }
}

/// Shows the shop's pharmacy-license state and submits proof for
/// review. Only a pharmacy with an approved proof may sell medicine
/// or use the cashier for it (founder decision 2026-12-12); this page
/// is where the proof goes in. Approval, rejection and revocation
/// belong to the admin door.
class PharmacyLicensePage extends ConsumerStatefulWidget {
  const PharmacyLicensePage({super.key, required this.merchantId});

  final String merchantId;

  @override
  ConsumerState<PharmacyLicensePage> createState() =>
      _PharmacyLicensePageState();
}

class _PharmacyLicensePageState extends ConsumerState<PharmacyLicensePage> {
  final _numberController = TextEditingController();
  bool _busy = false;
  String? _pickedName;
  Uint8List? _pickedBytes;

  @override
  void dispose() {
    _numberController.dispose();
    super.dispose();
  }

  String _errorText(AppLocalizations l10n, Object e) {
    return switch (pharmacyLicenseErrorOf(e)) {
      PharmacyLicenseError.invalidNumber => l10n.pharmacyLicenseInvalidNumber,
      PharmacyLicenseError.invalidDocument =>
        l10n.pharmacyLicenseInvalidDocument,
      PharmacyLicenseError.forbidden => l10n.pharmacyLicenseNotAllowed,
      PharmacyLicenseError.other => l10n.pharmacyLicenseFailed,
    };
  }

  String _refusalText(AppLocalizations l10n, String code) {
    return switch (code) {
      'INVALID_LICENSE_NUMBER' => l10n.pharmacyLicenseInvalidNumber,
      'INVALID_DOCUMENT_PATH' => l10n.pharmacyLicenseInvalidDocument,
      _ => l10n.pharmacyLicenseFailed,
    };
  }

  String _statusLabel(AppLocalizations l10n, Map<String, dynamic> s) {
    final display = pharmacyLicenseDisplayStatusOf(
      status: s['status'] as String? ?? 'none',
      approved: s['approved'] == true,
      decisionReason: s['decision_reason'] as String?,
      expiresAt: s['expires_at'] as String?,
    );
    return switch (display) {
      PharmacyLicenseDisplayStatus.none => l10n.pharmacyLicenseStatusNone,
      PharmacyLicenseDisplayStatus.rejected =>
        l10n.pharmacyLicenseStatusRejected,
      PharmacyLicenseDisplayStatus.submitted =>
        l10n.pharmacyLicenseStatusSubmitted,
      PharmacyLicenseDisplayStatus.approved =>
        l10n.pharmacyLicenseStatusApproved,
      PharmacyLicenseDisplayStatus.expired => l10n.pharmacyLicenseStatusExpired,
      PharmacyLicenseDisplayStatus.inactive =>
        l10n.pharmacyLicenseStatusInactive,
      PharmacyLicenseDisplayStatus.revoked => l10n.pharmacyLicenseStatusRevoked,
    };
  }

  void _retryState() =>
      ref.invalidate(pharmacyLicenseStateProvider(widget.merchantId));

  Future<void> _pick() async {
    final l10n = AppLocalizations.of(context);
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
    );
    if (result.isEmpty) return;
    final file = result.first;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    switch (pharmacyLicenseProofFileCheck(file.name, bytes.length)) {
      case PharmacyLicenseProofFileCheck.badType:
        context.showAppSnackBar(
          l10n.pharmacyLicenseProofTypeNotAllowed,
          isError: true,
        );
        return;
      case PharmacyLicenseProofFileCheck.tooBig:
        context.showAppSnackBar(l10n.pharmacyLicenseProofTooBig, isError: true);
        return;
      case PharmacyLicenseProofFileCheck.ok:
        break;
    }
    setState(() {
      _pickedName = file.name;
      _pickedBytes = bytes;
    });
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    final number = _numberController.text;
    final bytes = _pickedBytes;
    final name = _pickedName;
    if (!pharmacyLicenseNumberValid(number) || bytes == null || name == null) {
      context.showAppSnackBar(
        l10n.pharmacyLicensePickProofFirst,
        isError: true,
      );
      return;
    }
    final confirmed = await showPharmacyLicenseSubmitConfirmation(
      context,
      licenseNumber: number,
      fileName: name,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final path = await uploadPharmacyLicenseProof(
        merchantId: widget.merchantId,
        fileName: name,
        bytes: bytes,
      );
      final res = await submitPharmacyLicense(
        merchantId: widget.merchantId,
        licenseNumber: number,
        documentPath: path,
      );
      if (!mounted) return;
      final refusal = pharmacyLicenseRefusalCode(res);
      if (refusal != null) {
        context.showAppSnackBar(_refusalText(l10n, refusal), isError: true);
        return;
      }
      ref.invalidate(pharmacyLicenseStateProvider(widget.merchantId));
      context.showAppSnackBar(l10n.pharmacyLicenseSubmitted);
    } catch (e) {
      if (mounted) context.showAppSnackBar(_errorText(l10n, e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _view(String path) async {
    final l10n = AppLocalizations.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.pharmacyLicenseViewProof,
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.close,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              SizedBox(
                height: MediaQuery.sizeOf(ctx).height * 0.6,
                child: PrivateDocumentPreview(
                  key: ValueKey('pharmacy-licenses/$path'),
                  path: path,
                  load: pharmacyLicenseDocumentBytes,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final state = ref.watch(pharmacyLicenseStateProvider(widget.merchantId));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.pharmacyLicenseTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l10n.pharmacyLicenseIntro, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          state.when(
            loading: () =>
                const Center(child: GenieLoader(kind: GenieKind.loaderSpin)),
            error: (e, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.pharmacyLicenseFailed),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _retryState,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(l10n.retry),
                ),
              ],
            ),
            data: (s) {
              final reason = s['decision_reason'] as String?;
              final expires = s['expires_at'] as String?;
              final docPath = s['document_path'] as String?;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _statusLabel(l10n, s),
                        style: theme.textTheme.titleMedium,
                      ),
                      if (s['license_number'] != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          l10n.pharmacyLicenseNumberValue(
                            s['license_number'] as String,
                          ),
                        ),
                      ],
                      if (expires != null) ...[
                        const SizedBox(height: 8),
                        Text(l10n.pharmacyLicenseExpiresOn(expires)),
                      ],
                      if (reason != null && reason.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(l10n.pharmacyLicenseReason(reason)),
                      ],
                      if (docPath != null) ...[
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: _busy ? null : () => _view(docPath),
                          icon: const Icon(Icons.visibility_rounded),
                          label: Text(l10n.pharmacyLicenseViewProof),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _numberController,
            decoration: InputDecoration(labelText: l10n.pharmacyLicenseNumber),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _pick,
            icon: const Icon(Icons.attach_file_rounded),
            label: Text(_pickedName ?? l10n.pharmacyLicensePickProof),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _submit,
            icon: const Icon(Icons.send_rounded),
            label: Text(l10n.pharmacyLicenseSubmit),
          ),
        ],
      ),
    );
  }
}
