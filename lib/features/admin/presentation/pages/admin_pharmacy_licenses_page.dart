import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Why a pharmacy-license decision refused. The server owns every
/// rule (the decide predicate, a reason on rejection and revocation,
/// an expiry that is not already past); the client only turns the
/// RPC's answer into a sentence.
enum PharmacyLicenseDecisionError {
  forbidden,
  invalidReason,
  invalidExpiry,
  alreadyDecided,
  notSubmitted,
  notApproved,
  other,
}

PharmacyLicenseDecisionError pharmacyLicenseDecisionErrorOf(Object error) {
  final text = error is PostgrestException
      ? '${error.message} ${error.details ?? ''}'
      : error.toString();
  return pharmacyLicenseDecisionErrorForCode(text);
}

/// The same mapping for a {ok:false, code:...} answer: the 1355 doors
/// refuse by code, not by exception, for everything a decider can fix.
PharmacyLicenseDecisionError pharmacyLicenseDecisionErrorForCode(String code) {
  if (code.contains('FORBIDDEN')) {
    return PharmacyLicenseDecisionError.forbidden;
  }
  if (code.contains('INVALID_REASON')) {
    return PharmacyLicenseDecisionError.invalidReason;
  }
  if (code.contains('INVALID_EXPIRY')) {
    return PharmacyLicenseDecisionError.invalidExpiry;
  }
  if (code.contains('ALREADY_DECIDED')) {
    return PharmacyLicenseDecisionError.alreadyDecided;
  }
  if (code.contains('NOT_SUBMITTED')) {
    return PharmacyLicenseDecisionError.notSubmitted;
  }
  if (code.contains('NOT_APPROVED')) {
    return PharmacyLicenseDecisionError.notApproved;
  }
  return PharmacyLicenseDecisionError.other;
}

/// A decision reason the server will read: at least three non-space
/// characters, the floor decide (on rejection) and revoke enforce.
bool pharmacyLicenseReasonValid(String value) => value.trim().length >= 3;

/// The decision queue by status (1356 admin_list_pharmacy_licenses).
/// The server lists a row only when the caller may decide that shop,
/// so an empty list is also the answer for a caller with no grant.
final pharmacyLicenseQueueProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, status) async {
      final data = await Supabase.instance.client.rpc(
        'admin_list_pharmacy_licenses',
        params: {'p_status': status, 'p_limit': 50},
      );
      return List<Map<String, dynamic>>.from(data as List);
    });

Future<Map<String, dynamic>> decidePharmacyLicense({
  required String merchantId,
  required bool approve,
  String? reason,
  String? expiresAt,
}) async {
  final res = await Supabase.instance.client.rpc(
    'decide_pharmacy_license',
    params: {
      'p_merchant_id': merchantId,
      'p_approve': approve,
      'p_reason': reason,
      'p_expires_at': expiresAt,
    },
  );
  return Map<String, dynamic>.from(res as Map);
}

Future<Map<String, dynamic>> revokePharmacyLicense({
  required String merchantId,
  required String reason,
}) async {
  final res = await Supabase.instance.client.rpc(
    'revoke_pharmacy_license',
    params: {'p_merchant_id': merchantId, 'p_reason': reason},
  );
  return Map<String, dynamic>.from(res as Map);
}

Future<String> pharmacyLicenseProofUrl(String path) => Supabase
    .instance
    .client
    .storage
    .from('pharmacy-licenses')
    .createSignedUrl(path, 3600);

/// The deciders' queue for pharmacy license proofs: submitted proofs
/// waiting on a decision, approved licenses that can be revoked, and
/// the revoked record. Approval opens the medicine gate for the shop
/// at once; revocation closes it at once (1355).
class AdminPharmacyLicensesPage extends ConsumerStatefulWidget {
  const AdminPharmacyLicensesPage({super.key});

  @override
  ConsumerState<AdminPharmacyLicensesPage> createState() =>
      _AdminPharmacyLicensesPageState();
}

class _AdminPharmacyLicensesPageState
    extends ConsumerState<AdminPharmacyLicensesPage> {
  String _status = 'submitted';
  bool _busy = false;

  String _errorText(AppLocalizations l10n, PharmacyLicenseDecisionError e) {
    return switch (e) {
      PharmacyLicenseDecisionError.forbidden =>
        l10n.pharmacyLicenseAdminNotAllowed,
      PharmacyLicenseDecisionError.invalidReason =>
        l10n.pharmacyLicenseAdminReasonRequired,
      PharmacyLicenseDecisionError.invalidExpiry =>
        l10n.pharmacyLicenseAdminInvalidExpiry,
      PharmacyLicenseDecisionError.alreadyDecided =>
        l10n.pharmacyLicenseAdminAlreadyDecided,
      PharmacyLicenseDecisionError.notSubmitted =>
        l10n.pharmacyLicenseAdminNotSubmitted,
      PharmacyLicenseDecisionError.notApproved =>
        l10n.pharmacyLicenseAdminNotApproved,
      PharmacyLicenseDecisionError.other => l10n.pharmacyLicenseAdminFailed,
    };
  }

  void _refresh() {
    ref.invalidate(pharmacyLicenseQueueProvider('submitted'));
    ref.invalidate(pharmacyLicenseQueueProvider('approved'));
    ref.invalidate(pharmacyLicenseQueueProvider('revoked'));
  }

  Future<void> _run(Future<Map<String, dynamic>> Function() door) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final res = await door();
      if (!mounted) return;
      if (res['ok'] == true) {
        _refresh();
        context.showAppSnackBar(l10n.pharmacyLicenseAdminDone);
      } else {
        context.showAppSnackBar(
          _errorText(
            l10n,
            pharmacyLicenseDecisionErrorForCode(res['code'] as String? ?? ''),
          ),
          isError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          _errorText(l10n, pharmacyLicenseDecisionErrorOf(e)),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askApprove(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    final reasonController = TextEditingController();
    DateTime? expiry;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(l10n.pharmacyLicenseAdminApprove),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(row['merchant_name'] as String? ?? ''),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                decoration: InputDecoration(
                  labelText: l10n.pharmacyLicenseAdminReasonOptional,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 3650)),
                  );
                  if (picked != null) setLocal(() => expiry = picked);
                },
                icon: const Icon(Icons.event_rounded),
                label: Text(
                  expiry == null
                      ? l10n.pharmacyLicenseAdminExpiryOptional
                      : l10n.pharmacyLicenseExpiresOn(
                          expiry!.toIso8601String().split('T').first,
                        ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.pharmacyLicenseAdminApprove),
            ),
          ],
        ),
      ),
    );
    final reason = reasonController.text.trim();
    reasonController.dispose();
    if (go == true && mounted) {
      await _run(
        () => decidePharmacyLicense(
          merchantId: row['merchant_id'] as String,
          approve: true,
          reason: reason.isEmpty ? null : reason,
          expiresAt: expiry?.toIso8601String().split('T').first,
        ),
      );
    }
  }

  Future<void> _askReason({
    required String title,
    required Future<Map<String, dynamic>> Function(String reason) door,
  }) async {
    final l10n = AppLocalizations.of(context);
    final reasonController = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: reasonController,
          decoration: InputDecoration(
            labelText: l10n.pharmacyLicenseAdminReason,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(title),
          ),
        ],
      ),
    );
    final reason = reasonController.text.trim();
    reasonController.dispose();
    if (go != true || !mounted) return;
    if (!pharmacyLicenseReasonValid(reason)) {
      context.showAppSnackBar(
        l10n.pharmacyLicenseAdminReasonRequired,
        isError: true,
      );
      return;
    }
    await _run(() => door(reason));
  }

  Future<void> _view(String path) async {
    final l10n = AppLocalizations.of(context);
    try {
      final url = await pharmacyLicenseProofUrl(path);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.pharmacyLicenseViewProof),
          content: SelectableText(url),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          _errorText(l10n, pharmacyLicenseDecisionErrorOf(e)),
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final queue = ref.watch(pharmacyLicenseQueueProvider(_status));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.pharmacyLicenseAdminTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'submitted',
                  label: Text(l10n.pharmacyLicenseStatusSubmitted),
                ),
                ButtonSegment(
                  value: 'approved',
                  label: Text(l10n.pharmacyLicenseStatusApproved),
                ),
                ButtonSegment(
                  value: 'revoked',
                  label: Text(l10n.pharmacyLicenseStatusRevoked),
                ),
              ],
              selected: {_status},
              onSelectionChanged: (s) => setState(() => _status = s.first),
            ),
          ),
          Expanded(
            child: queue.when(
              loading: () =>
                  const Center(child: GenieLoader(kind: GenieKind.loaderSpin)),
              error: (e, _) =>
                  Center(child: Text(l10n.pharmacyLicenseAdminFailed)),
              data: (rows) {
                if (rows.isEmpty) {
                  return Center(child: Text(l10n.pharmacyLicenseAdminNone));
                }
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final row in rows)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row['merchant_name'] as String? ?? '',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                l10n.pharmacyLicenseNumberValue(
                                  row['license_number'] as String? ?? '',
                                ),
                              ),
                              if (row['expires_at'] != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  l10n.pharmacyLicenseExpiresOn(
                                    row['expires_at'] as String,
                                  ),
                                ),
                              ],
                              if (row['decision_reason'] != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  l10n.pharmacyLicenseReason(
                                    row['decision_reason'] as String,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                children: [
                                  TextButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _view(
                                            row['document_path'] as String,
                                          ),
                                    icon: const Icon(Icons.visibility_rounded),
                                    label: Text(l10n.pharmacyLicenseViewProof),
                                  ),
                                  if (_status == 'submitted') ...[
                                    FilledButton.icon(
                                      onPressed: _busy
                                          ? null
                                          : () => _askApprove(row),
                                      icon: const Icon(Icons.check_rounded),
                                      label: Text(
                                        l10n.pharmacyLicenseAdminApprove,
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _busy
                                          ? null
                                          : () => _askReason(
                                              title: l10n
                                                  .pharmacyLicenseAdminReject,
                                              door: (reason) =>
                                                  decidePharmacyLicense(
                                                    merchantId:
                                                        row['merchant_id']
                                                            as String,
                                                    approve: false,
                                                    reason: reason,
                                                  ),
                                            ),
                                      icon: const Icon(Icons.close_rounded),
                                      label: Text(
                                        l10n.pharmacyLicenseAdminReject,
                                      ),
                                    ),
                                  ],
                                  if (_status == 'approved')
                                    OutlinedButton.icon(
                                      onPressed: _busy
                                          ? null
                                          : () => _askReason(
                                              title: l10n
                                                  .pharmacyLicenseAdminRevoke,
                                              door: (reason) =>
                                                  revokePharmacyLicense(
                                                    merchantId:
                                                        row['merchant_id']
                                                            as String,
                                                    reason: reason,
                                                  ),
                                            ),
                                      icon: const Icon(Icons.block_rounded),
                                      label: Text(
                                        l10n.pharmacyLicenseAdminRevoke,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
