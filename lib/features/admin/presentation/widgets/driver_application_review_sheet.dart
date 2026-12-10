import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/features/admin/presentation/widgets/private_document_preview.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One screen for a captain application, fed by `admin_driver_application_view`
/// (migration 790): the plate typed on the profile next to the registration
/// photo so a human compares them, the identity document and its 14-digit
/// number, insurance, the recorded background check, and any duplicate
/// identity. The three decisions live here too: identity
/// (`admin_review_driver_identity`), background check
/// (`admin_record_driver_background_check`) and the application itself
/// (`review_driver_application`).
class DriverApplicationReviewSheet extends StatefulWidget {
  const DriverApplicationReviewSheet({
    super.key,
    required this.driverId,
    this.onChanged,
  });

  final String driverId;

  /// Called after a decision lands, so the list behind the sheet refreshes.
  final VoidCallback? onChanged;

  @override
  State<DriverApplicationReviewSheet> createState() =>
      _DriverApplicationReviewSheetState();
}

/// The admin-facing text for a reason code the three captain RPCs return.
String driverApplicationReasonText(AppLocalizations l10n, String? reason) {
  switch (reason) {
    case 'NATIONAL_ID_NUMBER_INVALID':
      return l10n.nationalIdInvalid;
    case 'NATIONAL_ID_NUMBER_REQUIRED':
      return l10n.nationalIdRequired;
    case 'IDENTITY_DOCUMENT_MISSING':
      return l10n.identityDocumentMissing;
    case 'DUPLICATE_NATIONAL_ID':
      return l10n.duplicateNationalId;
    case 'DUPLICATE_IDENTITY':
      return l10n.duplicateIdentity;
    case 'REASON_REQUIRED':
      return l10n.rejectReasonMissing;
    case 'NOTE_REQUIRED':
      return l10n.backgroundNoteMissing;
    case 'INVALID_STATUS':
      return l10n.backgroundStatusInvalid;
    case 'REQUIRED_DOCUMENTS_MISSING':
      // An admin is not the person who uploads: this is a status line, not
      // the captain's instruction. The dialog lists which document is missing.
      return l10n.driverDocumentsMissingForReview;
    case 'ACTIVE_VEHICLE_REQUIRED':
      return l10n.activeVehicleRequired;
    case 'PHONE_REQUIRED':
      return l10n.phoneRequired;
    case 'EXPIRY_REQUIRED':
      return l10n.expiryRequired;
    case 'INVALID_INPUT':
      return l10n.expiryRequired;
    case 'DOCUMENT_NOT_FOUND':
      return l10n.noDocuments;
    case 'DRIVER_NOT_FOUND':
      return l10n.driverNotFound;
    case 'FORBIDDEN':
      return l10n.noPermission;
    default:
      return l10n.somethingWentWrong;
  }
}

class _DriverApplicationReviewSheetState
    extends State<DriverApplicationReviewSheet> {
  Map<String, dynamic>? _view;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _client.rpc(
        'admin_driver_application_view',
        params: {'p_driver_id': widget.driverId},
      );
      if (!mounted) return;
      final map = res is Map
          ? Map<String, dynamic>.from(res)
          : <String, dynamic>{};
      final l10n = AppLocalizations.of(context);
      if (map['success'] != true) {
        setState(() {
          _loading = false;
          _view = null;
          _error = driverApplicationReasonText(l10n, map['reason'] as String?);
        });
        return;
      }
      setState(() {
        _view = map;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = appErrorText(context, e);
      });
    }
  }

  Future<void> _runRpc(
    AppLocalizations l10n,
    String fn,
    Map<String, dynamic> params, {
    required String successText,
  }) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await _client.rpc(fn, params: params);
      final map = res is Map
          ? Map<String, dynamic>.from(res)
          : <String, dynamic>{};
      if (map['success'] != true) {
        messenger.showTrackedSnackBar(
          SnackBar(
            content: Text(
              driverApplicationReasonText(l10n, map['reason'] as String?),
            ),
          ),
        );
        return;
      }
      messenger.showTrackedSnackBar(SnackBar(content: Text(successText)));
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide({required bool approve}) async {
    final l10n = AppLocalizations.of(context);
    String? reason;
    if (!approve) {
      reason = await _askText(
        title: l10n.rejectionReason,
        hint: l10n.verificationRejectReasonHint,
        required: true,
      );
      if (reason == null) return;
    }
    await _runRpc(l10n, 'review_driver_application', {
      'p_driver_id': widget.driverId,
      'p_approve': approve,
      'p_reason': reason,
    }, successText: l10n.updatedSuccessfully);
  }

  Future<void> _reviewIdentity() async {
    final l10n = AppLocalizations.of(context);
    final identity = _section('identity');
    final result = await showDialog<_IdentityDecision>(
      context: context,
      builder: (_) => _IdentityReviewDialog(
        initialNumber: (_driver()['national_id_number'] as String?) ?? '',
        hasPhoto: identity['photo'] != null,
      ),
    );
    if (result == null) return;
    await _runRpc(l10n, 'admin_review_driver_identity', {
      'p_driver_id': widget.driverId,
      'p_approve': result.approve,
      'p_national_id_number': result.approve ? result.nationalId : null,
      'p_reason': result.reason,
    }, successText: l10n.updatedSuccessfully);
  }

  Future<void> _recordBackgroundCheck() async {
    final l10n = AppLocalizations.of(context);
    final check = _section('background_check');
    final result = await showDialog<_BackgroundDecision>(
      context: context,
      builder: (_) => _BackgroundCheckDialog(
        initialStatus: _backgroundStatusFor(check['status'] as String?),
      ),
    );
    if (result == null) return;
    await _runRpc(l10n, 'admin_record_driver_background_check', {
      'p_driver_id': widget.driverId,
      'p_status': result.status,
      'p_note': result.note,
    }, successText: l10n.updatedSuccessfully);
  }

  /// Documents whose expiry an admin confirms (791). The captain never types a
  /// date - the server ignores his - so the admin sets it here.
  static const _expiryDocTypes = {
    'driving_license',
    'vehicle_registration',
    'insurance',
  };

  Future<void> _setExpiry(String docType, String? current) async {
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(current ?? '') ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 10),
    );
    if (picked == null || !mounted) return;
    final date =
        '${picked.year.toString().padLeft(4, '0')}-'
        '${picked.month.toString().padLeft(2, '0')}-'
        '${picked.day.toString().padLeft(2, '0')}';
    await _runRpc(l10n, 'admin_set_driver_document_expiry', {
      'p_driver_id': widget.driverId,
      'p_doc_type': docType,
      'p_expires_at': date,
    }, successText: l10n.updatedSuccessfully);
  }

  Future<String?> _askText({
    required String title,
    String? hint,
    bool required = false,
  }) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final l10n = AppLocalizations.of(dialogContext);
        return AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            minLines: 1,
            decoration: InputDecoration(
              hintText: hint,
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () {
                final text = controller.text.trim();
                if (required && text.isEmpty) return;
                Navigator.of(dialogContext).pop(text);
              },
              child: Text(l10n.save),
            ),
          ],
        );
      },
    );
  }

  Map<String, dynamic> _driver() => _asMap(_view?['driver']);
  Map<String, dynamic> _section(String key) => _asMap(_view?[key]);

  static Map<String, dynamic> _asMap(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  /// `driver_documents` rows carry their own bucket; the view returns the
  /// registration photo path without one, so read it from the document list.
  String _bucketFor(String docType, String fallback) {
    final docs = _view?['documents'];
    if (docs is List) {
      for (final row in docs) {
        final doc = _asMap(row);
        if (doc['doc_type'] == docType) {
          final bucket = doc['bucket'] as String?;
          if (bucket != null && bucket.isNotEmpty) return bucket;
        }
      }
    }
    return fallback;
  }

  Future<void> _openDocument(String bucket, String path) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final l10n = AppLocalizations.of(dialogContext);
        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: IconButton(
                    tooltip: l10n.close,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(dialogContext).pop(),
                  ),
                ),
                Flexible(
                  child: _documentPreview(
                    bucket: bucket,
                    path: path,
                    height: 420,
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  /// A private document, rendered from its own bucket. Legacy rows may still
  /// hold a full URL, which is shown directly instead of being downloaded.
  Widget _documentPreview({
    required String bucket,
    required String path,
    double height = 160,
  }) {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return SizedBox(
        height: height,
        child: Image.network(path, fit: BoxFit.contain),
      );
    }
    return SizedBox(
      height: height,
      child: PrivateDocumentPreview(
        key: ValueKey('$bucket/$path'),
        path: path,
        load: (p) => _client.storage.from(bucket).download(p),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 780),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.driverApplicationTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.close,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(child: _body(l10n, theme)),
            if (_view != null) _actions(l10n),
          ],
        ),
      ),
    );
  }

  Widget _body(AppLocalizations l10n, ThemeData theme) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.error),
            ),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: _load, child: Text(l10n.retry)),
          ],
        ),
      );
    }
    final driver = _driver();
    final vehicle = _section('vehicle');
    final duplicates = _section('duplicates');
    final rereview = _section('rereview');
    // Counts cover every duplicate; the id lists are scoped to the drivers this
    // admin may open, so a regional reviewer sees that one exists, not who.
    final phoneDupes =
        (duplicates['phone_count'] as num?)?.toInt() ??
        (duplicates['phone'] as List?)?.length ??
        0;
    final idDupes =
        (duplicates['national_id_count'] as num?)?.toInt() ??
        (duplicates['national_id'] as List?)?.length ??
        0;
    final missingDocs = [
      for (final value in (_view?['missing_documents'] as List? ?? const []))
        if (value is String) value,
    ];
    final ready = _view?['ready_to_approve'] == true;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            (driver['full_name'] as String?) ?? '',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          if ((driver['phone'] as String? ?? '').isNotEmpty)
            Text(
              driver['phone'] as String,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (phoneDupes > 0 || idDupes > 0) ...[
            const SizedBox(height: 12),
            _Banner(
              color: theme.colorScheme.error,
              icon: Icons.report_gmailerrorred_rounded,
              title: l10n.duplicateIdentityBanner,
              lines: [
                if (phoneDupes > 0) l10n.duplicatePhoneMatches,
                if (idDupes > 0) l10n.duplicateNationalIdMatches,
              ],
            ),
          ],
          if (rereview['required'] == true) ...[
            const SizedBox(height: 12),
            _Banner(
              color: Colors.orange,
              icon: Icons.replay_rounded,
              title: l10n.rereviewRequired,
              lines: [
                if ((rereview['reason'] as String? ?? '').isNotEmpty)
                  rereview['reason'] as String,
              ],
            ),
          ],
          if (missingDocs.isNotEmpty) ...[
            const SizedBox(height: 12),
            _Banner(
              color: theme.colorScheme.error,
              icon: Icons.upload_file_outlined,
              title: l10n.missingDocuments,
              lines: [
                for (final type in missingDocs) _docTypeLabel(l10n, type),
              ],
            ),
          ],
          const SizedBox(height: 16),
          _sectionTitle(theme, l10n.vehicleRegistration),
          const SizedBox(height: 8),
          _plateComparison(l10n, theme, vehicle),
          const SizedBox(height: 16),
          _sectionTitle(theme, l10n.identity),
          const SizedBox(height: 8),
          _identity(l10n, theme),
          const SizedBox(height: 16),
          _sectionTitle(theme, l10n.insurance),
          const SizedBox(height: 8),
          _insurance(l10n, theme),
          const SizedBox(height: 16),
          _sectionTitle(theme, l10n.backgroundCheckTitle),
          const SizedBox(height: 8),
          _backgroundCheck(l10n, theme),
          const SizedBox(height: 16),
          _sectionTitle(theme, l10n.documents),
          const SizedBox(height: 4),
          _documents(l10n, theme),
          if (!ready) ...[
            const SizedBox(height: 12),
            Text(
              l10n.readyToApproveHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(ThemeData theme, String text) => Text(
    text,
    style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.bold),
  );

  Widget _plateComparison(
    AppLocalizations l10n,
    ThemeData theme,
    Map<String, dynamic> vehicle,
  ) {
    final registered = (vehicle['plate_registered'] as String?) ?? '';
    final typed = (vehicle['plate_typed_on_profile'] as String?) ?? '';
    final matches = vehicle['plate_matches_profile'] != false;
    final photo = (vehicle['registration_photo'] as String?) ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _PlateCard(
                title: l10n.plateOnRegistration,
                plate: registered,
                photo: photo.isEmpty
                    ? null
                    : _documentPreview(
                        bucket: _bucketFor(
                          'vehicle_registration',
                          'driver-documents',
                        ),
                        path: photo,
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _PlateCard(
                title: l10n.plateOnProfile,
                plate: typed,
                photo: null,
              ),
            ),
          ],
        ),
        if ((vehicle['plate_shared_with'] as String? ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: Colors.orange,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${l10n.plateShared} ${vehicle['plate_shared_with'] as String}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.orange,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (!matches) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 16,
                color: theme.colorScheme.error,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.plateMismatch,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _identity(AppLocalizations l10n, ThemeData theme) {
    final identity = _section('identity');
    final photo = (identity['photo'] as String?) ?? '';
    final bucket =
        (identity['photo_bucket'] as String?) ?? 'identity-documents';
    final onFile = identity['on_file'] == true;
    final number = (_driver()['national_id_number'] as String?) ?? '';
    final grace = identity['grace_until'] as String?;
    final suspended = identity['suspended_at'] != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (photo.isEmpty)
          Text(
            l10n.identityDocumentMissing,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          )
        else
          GestureDetector(
            onTap: () => _openDocument(bucket, photo),
            child: _documentPreview(bucket: bucket, path: photo),
          ),
        const SizedBox(height: 8),
        _row(l10n.nationalId, number.isEmpty ? l10n.notRecorded : number),
        _row(
          l10n.identityOnFile,
          onFile ? l10n.verified : l10n.identityDocumentMissing,
        ),
        if (grace != null) _row(l10n.identityGraceUntil, _date(grace)),
        if (suspended)
          Text(
            l10n.identitySuspended,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }

  Widget _insurance(AppLocalizations l10n, ThemeData theme) {
    final insurance = _section('insurance');
    final onFile = insurance['on_file'] == true;
    final expires = insurance['expires_at'] as String?;
    final lapsed = insurance['lapsed'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _row(l10n.insurance, onFile ? l10n.verified : l10n.notRecorded),
        if (expires != null)
          _row(
            l10n.insuranceExpires,
            _date(expires),
            color: lapsed ? theme.colorScheme.error : null,
          ),
        if (lapsed)
          Text(
            l10n.insuranceExpired,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }

  Widget _backgroundCheck(AppLocalizations l10n, ThemeData theme) {
    final check = _section('background_check');
    final label = (check['label'] as String?) ?? 'not_checked';
    final note = (check['note'] as String?) ?? '';
    final decidedAt = check['decided_at'] as String?;
    final (color, icon, text) = switch (label) {
      'checked_clean' => (
        Colors.green,
        Icons.verified_user_rounded,
        l10n.backgroundCheckClean,
      ),
      'checked_not_clean' => (
        theme.colorScheme.error,
        Icons.gpp_bad_rounded,
        l10n.backgroundCheckNotClean,
      ),
      'in_progress' => (
        Colors.orange,
        Icons.hourglass_top_rounded,
        l10n.backgroundCheckInProgress,
      ),
      _ => (
        theme.colorScheme.onSurfaceVariant,
        Icons.help_outline_rounded,
        l10n.backgroundCheckNotChecked,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 6),
          _row(l10n.backgroundCheckNote, note),
        ],
        if (decidedAt != null) ...[
          const SizedBox(height: 6),
          _row(l10n.backgroundCheckStatus, _date(decidedAt)),
        ],
      ],
    );
  }

  Widget _documents(AppLocalizations l10n, ThemeData theme) {
    final docs = (_view?['documents'] as List?) ?? const [];
    if (docs.isEmpty) {
      return Text(l10n.noDocuments, style: theme.textTheme.bodySmall);
    }
    return Column(
      children: [
        for (final row in docs)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.description_outlined, size: 20),
            title: Text(
              _docTypeLabel(l10n, _asMap(row)['doc_type'] as String?),
            ),
            subtitle: Text(_docSubtitle(l10n, _asMap(row))),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_expiryDocTypes.contains(_asMap(row)['doc_type']))
                  IconButton(
                    tooltip: l10n.setExpiryDate,
                    icon: const Icon(Icons.event_available_outlined, size: 18),
                    onPressed: () => _setExpiry(
                      _asMap(row)['doc_type'] as String,
                      _asMap(row)['expires_at'] as String?,
                    ),
                  ),
                if ((_asMap(row)['file_url'] as String? ?? '').isNotEmpty)
                  IconButton(
                    tooltip: l10n.viewDocument,
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    onPressed: () => _openDocument(
                      (_asMap(row)['bucket'] as String?) ?? 'driver-documents',
                      _asMap(row)['file_url'] as String,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  String _docTypeLabel(AppLocalizations l10n, String? type) {
    switch (type) {
      case 'identity':
        return l10n.identityDocument;
      case 'driving_license':
        return l10n.drivingLicense;
      case 'vehicle_registration':
        return l10n.vehicleRegistration;
      case 'insurance':
        return l10n.insurance;
      default:
        return type ?? l10n.unknown;
    }
  }

  /// Status plus the document expiry: an admin confirms expiry through
  /// admin_set_driver_document_expiry (791), so a document with a date reads as
  /// confirmed and one without says so instead of staying blank.
  String _docSubtitle(AppLocalizations l10n, Map<String, dynamic> row) {
    final status = _docStatusLabel(l10n, row['status'] as String?);
    final expires = row['expires_at'] as String?;
    final expiry = (expires == null || expires.isEmpty)
        ? l10n.documentExpiryMissing
        : '${l10n.insuranceExpires} ${_date(expires)}';
    return '$status · $expiry';
  }

  String _docStatusLabel(AppLocalizations l10n, String? status) {
    switch (status) {
      case 'verified':
        return l10n.documentVerified;
      case 'rejected':
        return l10n.documentRejected;
      case 'pending':
        return l10n.documentPending;
      default:
        return status ?? l10n.unknown;
    }
  }

  Widget _row(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }

  String _date(String iso) => iso.length >= 10 ? iso.substring(0, 10) : iso;

  Widget _actions(AppLocalizations l10n) {
    final ready = _view?['ready_to_approve'] == true;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: [
          TextButton.icon(
            onPressed: _busy ? null : _reviewIdentity,
            icon: const Icon(Icons.badge_outlined, size: 18),
            label: Text(l10n.identityReviewTitle),
          ),
          TextButton.icon(
            onPressed: _busy ? null : _recordBackgroundCheck,
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: Text(l10n.backgroundCheckRecord),
          ),
          TextButton(
            onPressed: _busy ? null : () => _decide(approve: false),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(l10n.reject),
          ),
          FilledButton(
            onPressed: _busy || !ready ? null : () => _decide(approve: true),
            child: Text(l10n.approve),
          ),
        ],
      ),
    );
  }
}

String _backgroundStatusFor(String? status) {
  switch (status) {
    case 'passed':
      return 'passed';
    case 'failed':
      return 'failed';
    default:
      return 'pending';
  }
}

class _PlateCard extends StatelessWidget {
  const _PlateCard({
    required this.title,
    required this.plate,
    required this.photo,
  });

  final String title;
  final String plate;
  final Widget? photo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          if (photo != null) photo!,
          const SizedBox(height: 6),
          Text(
            plate.isEmpty ? '--' : plate,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.color,
    required this.icon,
    required this.title,
    required this.lines,
  });

  final Color color;
  final IconData icon;
  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                for (final line in lines)
                  Text(
                    line,
                    style: theme.textTheme.bodySmall?.copyWith(color: color),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IdentityDecision {
  const _IdentityDecision({
    required this.approve,
    this.nationalId,
    this.reason,
  });

  final bool approve;
  final String? nationalId;
  final String? reason;
}

class _IdentityReviewDialog extends StatefulWidget {
  const _IdentityReviewDialog({
    required this.initialNumber,
    required this.hasPhoto,
  });

  final String initialNumber;
  final bool hasPhoto;

  @override
  State<_IdentityReviewDialog> createState() => _IdentityReviewDialogState();
}

class _IdentityReviewDialogState extends State<_IdentityReviewDialog> {
  late final TextEditingController _number = TextEditingController(
    text: widget.initialNumber,
  );
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _number.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _submit(bool approve) {
    final l10n = AppLocalizations.of(context);
    final number = _number.text.trim();
    final reason = _reason.text.trim();
    if (approve) {
      // The number is typed from the photo, so it must be exactly 14 digits.
      if (!RegExp(r'^[0-9]{14}$').hasMatch(number)) {
        setState(() => _error = l10n.nationalIdInvalid);
        return;
      }
      Navigator.of(context)
          .pop(_IdentityDecision(approve: true, nationalId: number));
      return;
    }
    if (reason.isEmpty) {
      setState(() => _error = l10n.rejectReasonMissing);
      return;
    }
    Navigator.of(context)
        .pop(_IdentityDecision(approve: false, reason: reason));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l10n.identityReviewTitle),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!widget.hasPhoto)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l10n.identityDocumentMissing,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              TextField(
                controller: _number,
                keyboardType: TextInputType.number,
                maxLength: 14,
                decoration: InputDecoration(
                  labelText: l10n.nationalId,
                  hintText: l10n.nationalIdHint,
                  border: const OutlineInputBorder(),
                ),
              ),
              TextField(
                controller: _reason,
                maxLines: 2,
                minLines: 1,
                decoration: InputDecoration(
                  labelText: l10n.rejectionReason,
                  hintText: l10n.verificationRejectReasonHint,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => _submit(false),
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
          child: Text(l10n.reject),
        ),
        FilledButton(onPressed: () => _submit(true), child: Text(l10n.approve)),
      ],
    );
  }
}

class _BackgroundDecision {
  const _BackgroundDecision({required this.status, required this.note});

  final String status;
  final String note;
}

class _BackgroundCheckDialog extends StatefulWidget {
  const _BackgroundCheckDialog({required this.initialStatus});

  final String initialStatus;

  @override
  State<_BackgroundCheckDialog> createState() => _BackgroundCheckDialogState();
}

class _BackgroundCheckDialogState extends State<_BackgroundCheckDialog> {
  late String _status = widget.initialStatus;
  final _note = TextEditingController();
  bool _noteMissing = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l10n.backgroundCheckRecord),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: InputDecoration(
                  labelText: l10n.backgroundCheckStatus,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(
                    value: 'pending',
                    child: Text(l10n.backgroundCheckInProgress),
                  ),
                  DropdownMenuItem(
                    value: 'passed',
                    child: Text(l10n.backgroundCheckClean),
                  ),
                  DropdownMenuItem(
                    value: 'failed',
                    child: Text(l10n.backgroundCheckNotClean),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _status = value ?? 'pending'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                maxLines: 3,
                minLines: 2,
                decoration: InputDecoration(
                  labelText: l10n.backgroundCheckNote,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_noteMissing)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    l10n.backgroundNoteMissing,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            final note = _note.text.trim();
            if (note.isEmpty) {
              setState(() => _noteMissing = true);
              return;
            }
            Navigator.of(context)
                .pop(_BackgroundDecision(status: _status, note: note));
          },
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
