import 'dart:typed_data';

import 'package:delwaqty/features/admin/presentation/widgets/private_document_preview.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Review is explicit; a driver cannot be approved from the list by one tap.
class DriverDocumentReviewDialog extends StatefulWidget {
  const DriverDocumentReviewDialog({
    super.key,
    required this.documents,
    required this.loadDocument,
    this.vehicleDocumentsRequired,
  });

  final List<Map<String, dynamic>> documents;
  final Future<Uint8List> Function(String path) loadDocument;

  /// `platform_settings.require_captain_vehicle_documents` (1317).
  ///
  /// null means the client does not know: the read failed, or the server
  /// predates 1317 and therefore still requires both vehicle documents. Null
  /// is treated as required, never as optional.
  final bool? vehicleDocumentsRequired;

  @override
  State<DriverDocumentReviewDialog> createState() =>
      _DriverDocumentReviewDialogState();
}

class _DriverDocumentReviewDialogState
    extends State<DriverDocumentReviewDialog> {
  bool _reviewed = false;
  final Set<String> _loaded = {};

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // The required set is the server's rule (driver_missing_documents_790):
    // the national ID always, the vehicle papers only while the switch is on.
    final requireVehicle = widget.vehicleDocumentsRequired != false;
    final requiredTypes = [
      'identity',
      if (requireVehicle) ...['driving_license', 'vehicle_registration'],
    ];
    String labelFor(String type) => switch (type) {
      'identity' => l10n.identityDocument,
      'driving_license' => l10n.drivingLicense,
      _ => l10n.vehicleRegistration,
    };
    final requiredDocs = requiredTypes.map((type) {
      final matches = widget.documents.where((doc) => doc['doc_type'] == type);
      return matches.isEmpty ? null : matches.first;
    }).toList();
    final complete = requiredDocs.every((doc) {
      if (doc == null || !['pending', 'verified'].contains(doc['status']))
        return false;
      if ((doc['file_url'] as String? ?? '').isEmpty) return false;
      final expires = DateTime.tryParse(doc['expires_at'] as String? ?? '');
      final now = DateTime.now();
      return expires == null ||
          !expires.isBefore(DateTime(now.year, now.month, now.day));
    });

    return AlertDialog(
      title: Text(l10n.reviewDriverDocuments),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < requiredTypes.length; i++) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.description_outlined),
                  title: Text(labelFor(requiredTypes[i])),
                  subtitle: Text(
                    requiredDocs[i] == null
                        ? l10n.noDocuments
                        : requiredDocs[i]!['status'] == 'verified'
                        ? l10n.documentVerified
                        : requiredDocs[i]!['status'] == 'rejected'
                        ? l10n.documentRejected
                        : l10n.documentPending,
                  ),
                ),
                if ((requiredDocs[i]?['file_url'] as String? ?? '').isNotEmpty)
                  PrivateDocumentPreview(
                    key: ValueKey(requiredDocs[i]!['file_url']),
                    path: requiredDocs[i]!['file_url'] as String,
                    load: widget.loadDocument,
                    onReady: () =>
                        setState(() => _loaded.add(requiredTypes[i])),
                  ),
              ],
              if (!complete)
                Text(
                  l10n.driverDocumentsMissingForReview,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  requireVehicle
                      ? l10n.driverDocumentsReviewedAll
                      : l10n.driverDocumentsReviewedIdOnly,
                ),
                value: _reviewed,
                onChanged: complete && requiredTypes.every(_loaded.contains)
                    ? (value) => setState(() => _reviewed = value ?? false)
                    : null,
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed:
              complete && requiredTypes.every(_loaded.contains) && _reviewed
              ? () => Navigator.pop(context, true)
              : null,
          child: Text(l10n.verify),
        ),
      ],
    );
  }
}
