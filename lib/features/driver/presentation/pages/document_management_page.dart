import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/driver/domain/entities/driver_document.dart';
import 'package:delwaqty/features/driver/presentation/providers/captain_document_rule.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

final _documentsProvider = FutureProvider.family<List<DriverDocument>, String>((
  ref,
  driverId,
) async {
  final repo = ref.watch(driverRepositoryProvider);
  return repo.getDocuments(driverId);
});

class _DocTypeEntry {
  const _DocTypeEntry({required this.key, required this.icon});

  final String key;
  final IconData icon;
}

const _docTypeEntries = [
  _DocTypeEntry(key: 'identity', icon: Icons.badge_rounded),
  _DocTypeEntry(key: 'driving_license', icon: Icons.credit_card_rounded),
  _DocTypeEntry(key: 'vehicle_registration', icon: Icons.description_rounded),
  _DocTypeEntry(key: 'insurance', icon: Icons.shield_rounded),
  _DocTypeEntry(key: 'vehicle_photo', icon: Icons.photo_camera_rounded),
  _DocTypeEntry(key: 'profile_photo', icon: Icons.person_rounded),
];

String _docTypeLabel(AppLocalizations l10n, String docType) {
  switch (docType) {
    case 'identity':
      return l10n.identityDocument;
    case 'driving_license':
      return l10n.drivingLicense;
    case 'vehicle_registration':
      return l10n.vehicleRegistration;
    case 'insurance':
      return l10n.insurance;
    case 'vehicle_photo':
      return l10n.vehiclePhoto;
    case 'profile_photo':
      return l10n.profilePhoto;
    default:
      return docType;
  }
}

class DocumentManagementPage extends ConsumerWidget {
  const DocumentManagementPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authStateProvider);

    final userId = authState is AuthAuthenticated ? authState.user.id : null;
    if (userId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.documentManagement)),
        body: Center(child: Text(l10n.pleaseLogIn)),
      );
    }

    final profileAsync = ref.watch(driverProfileProvider(userId));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.documentManagement)),
      body: profileAsync.when(
        loading: () =>
            const Center(child: GenieLoader(kind: GenieKind.loaderBox)),
        error: (e, _) => ErrorState(
          art: GenieKind.error,
          message: appErrorText(context, e),
          retryLabel: AppLocalizations.of(context).errorRetryCta,
          onRetry: () => ref.invalidate(driverProfileProvider(userId)),
        ),
        data: (profile) {
          if (profile == null) {
            return Center(child: Text(l10n.noDocuments));
          }
          return _DocumentListBody(driverId: profile.id);
        },
      ),
    );
  }
}

class _DocumentListBody extends ConsumerStatefulWidget {
  const _DocumentListBody({required this.driverId});

  final String driverId;

  @override
  ConsumerState<_DocumentListBody> createState() => _DocumentListBodyState();
}

class _DocumentListBodyState extends ConsumerState<_DocumentListBody> {
  bool _uploading = false;
  String get driverId => widget.driverId;

  Future<void> _uploadDocument(String docType) async {
    if (_uploading) return;
    setState(() => _uploading = true);
    final l10n = AppLocalizations.of(context);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 10485760) throw StateError('Document exceeds 10 MB');
      final extension = file.name.split('.').last.toLowerCase();
      final contentType = switch (extension) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        'pdf' => 'application/pdf',
        _ => 'image/jpeg',
      };
      final path =
          'driver_documents/$driverId/${DateTime.now().microsecondsSinceEpoch}_$docType.$extension';
      final client = Supabase.instance.client;
      await client.storage
          .from('driver-documents')
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType),
          );
      await ref
          .read(driverRepositoryProvider)
          .upsertDocument(
            driverId,
            docType,
            path,
            fileName: file.name,
            fileSize: bytes.length,
          );
      ref.invalidate(_documentsProvider(driverId));
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showTrackedSnackBar(SnackBar(content: Text(l10n.documentUploaded)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, error))),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final documentsAsync = ref.watch(_documentsProvider(driverId));
    // While the read is in flight, and when the server predates 1317, the
    // stricter rule is shown: the switch has not said "off" yet.
    final rule =
        ref.watch(captainDocumentRuleProvider).asData?.value ??
        CaptainDocumentRule.unknown;
    final vehicleRequiredShown = vehicleDocumentsShownAsRequired(rule);

    if (_uploading) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(_documentsProvider(driverId)),
      child: documentsAsync.when(
        loading: () =>
            const Center(child: GenieLoader(kind: GenieKind.loaderBox)),
        error: (e, _) => ErrorState(
          art: GenieKind.error,
          message: appErrorText(context, e),
          retryLabel: AppLocalizations.of(context).errorRetryCta,
          onRetry: () => ref.invalidate(_documentsProvider(driverId)),
        ),
        data: (documents) {
          final docMap = <String, DriverDocument>{};
          for (final doc in documents) {
            docMap.putIfAbsent(doc.docType, () => doc);
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _docTypeEntries.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return _DocumentsSummaryCard(
                  documents: documents,
                  rule: rule,
                );
              }
              final entry = _docTypeEntries[index - 1];
              final doc = docMap[entry.key];
              return AnimatedFadeIn(
                delay: Duration(milliseconds: 80 * index),
                child: _DocumentCard(
                  docType: entry.key,
                  icon: entry.icon,
                  document: doc,
                  // The national ID is required whatever the switch says; the
                  // vehicle papers are required only while it is on, and are
                  // shown as required while the client cannot tell.
                  required: entry.key == 'identity' || vehicleRequiredShown,
                  onTap: () => _uploadDocument(entry.key),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _DocumentsSummaryCard extends StatelessWidget {
  const _DocumentsSummaryCard({
    required this.documents,
    required this.rule,
  });

  final List<DriverDocument> documents;
  final CaptainDocumentRule rule;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final complete =
        rule != CaptainDocumentRule.readFailed &&
        captainDocumentsSatisfied(
          rule: rule,
          identityOnFile: isDocumentOnFile(documents, 'identity'),
          vehicleOnFile:
              isDocumentOnFile(documents, 'driving_license') &&
              isDocumentOnFile(documents, 'vehicle_registration'),
        );
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (complete) ...[
              Text(
                l10n.documentsCompleteTitle,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Text(
              vehicleDocumentsShownAsRequired(rule)
                  ? l10n.onboardingDocumentsLeadAll
                  : l10n.documentsCompleteBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DocumentCard extends StatelessWidget {
  const _DocumentCard({
    required this.docType,
    required this.icon,
    required this.document,
    required this.required,
    required this.onTap,
  });

  final String docType;
  final IconData icon;
  final DriverDocument? document;
  final bool required;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // A captain with no row has no document. It used to fall back to the
    // string 'pending', so a licence he never sent read "Pending Review":
    // the screen asserting a state that does not exist.
    final state = document == null
        ? l10n.documentNotUploadedLabel
        : document!.status == 'rejected'
        ? l10n.documentRejected
        : l10n.documentUploadedShort;
    final verified = document?.status == 'verified';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: theme.colorScheme.primary),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _docTypeLabel(l10n, docType),
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        // The tick says what the platform decided; the state
                        // text below still says what the file is.
                        if (verified) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 16,
                            color: AppColors.successLight,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        _RequirementBadge(
                          label: required
                              ? l10n.documentRequiredLabel
                              : l10n.documentOptionalLabel,
                          required: required,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          state,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (document?.expiresAt != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            '${l10n.expiresOn} ${document!.expiresAt!.day}/${document!.expiresAt!.month}/${document!.expiresAt!.year}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (document?.rejectionReason != null &&
                        document!.rejectionReason!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${l10n.rejectionReason}: ${document!.rejectionReason}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The requirement class of a row: Required, or Optional.
class _RequirementBadge extends StatelessWidget {
  const _RequirementBadge({required this.label, required this.required});

  final String label;
  final bool required;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: required
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: required
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
