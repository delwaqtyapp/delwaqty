import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/features/driver/presentation/widgets/captain_signed_out_gate.dart';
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
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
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

/// The badge a document row carries: true Required, false Optional, null
/// no badge at all. The national ID is required whatever the switch says.
/// The vehicle papers are required only while it is on, shown as required
/// while the client cannot tell, and carry no badge when the rule read
/// failed: a failed read states no requirement class. Every other document
/// is optional in every state.
bool? _requirementBadge(String docType, CaptainDocumentRule rule) {
  if (docType == 'identity') return true;
  if (docType != 'driving_license' && docType != 'vehicle_registration') {
    return false;
  }
  if (!vehicleRequirementStated(rule)) return null;
  return vehicleDocumentsShownAsRequired(rule);
}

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
    // Same backdrop and glass as the onboarding screen and the auth screens,
    // so a captain who comes here from signup stays inside the design.
    final tone = AuthTone.of(context);
    if (userId == null) {
      return AuthBackdrop(
        contentScrim: 0.24,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: Text(
              l10n.documentManagement,
              style: TextStyle(color: tone.title),
            ),
          ),
          body: CaptainSignedOutGate(l10n: l10n),
        ),
      );
    }

    final profileAsync = ref.watch(driverProfileProvider(userId));

    return AuthBackdrop(
      contentScrim: 0.24,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          // AppBar defaults to a 3dp under-scroll surface tint.
          scrolledUnderElevation: 0,
          title: Text(
            l10n.documentManagement,
            style: TextStyle(color: tone.title),
          ),
        ),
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
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _DocumentsSummaryCard(
                    documents: documents,
                    rule: rule,
                  ),
                );
              }
              final entry = _docTypeEntries[index - 1];
              final doc = docMap[entry.key];
              return AnimatedFadeIn(
                delay: Duration(milliseconds: 80 * index),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _DocumentCard(
                    docType: entry.key,
                    icon: entry.icon,
                    document: doc,
                    required: _requirementBadge(entry.key, rule),
                    onTap: () => _uploadDocument(entry.key),
                  ),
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
  const _DocumentsSummaryCard({required this.documents, required this.rule});

  final List<DriverDocument> documents;
  final CaptainDocumentRule rule;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final cardFill = theme.colorScheme.surfaceContainerHighest.withValues(
      alpha: 0.18,
    );
    final identityOnFile = isDocumentOnFile(documents, 'identity');
    final vehicleOnFile =
        isDocumentOnFile(documents, 'driving_license') &&
        isDocumentOnFile(documents, 'vehicle_registration');
    final satisfied = captainDocumentsSatisfied(
      rule: rule,
      identityOnFile: identityOnFile,
      vehicleOnFile: vehicleOnFile,
    );
    final complete = rule != CaptainDocumentRule.readFailed && satisfied;
    final String lead;
    if (rule == CaptainDocumentRule.readFailed) {
      lead = l10n.onboardingDocumentsRuleUnconfirmed;
    } else if (vehicleDocumentsShownAsRequired(rule)) {
      lead = l10n.onboardingDocumentsLeadAll;
    } else {
      lead = l10n.documentsCompleteBody;
    }
    return GlassCard(
      // 0.18 is the fill the founder approved on these two screens, where
      // the card sits on the photograph. GlassCard's own default stays at
      // 0.40 so that no other screen in the app changes.
      backgroundColor: cardFill,
      padding: EdgeInsets.zero,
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
              lead,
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

  /// Null states no requirement class: the rule read failed.
  final bool? required;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // A captain with no row has no document. It used to fall back to the
    // string 'pending', so a licence he never sent read "Pending Review":
    // the screen asserting a state that does not exist.
    final String state;
    if (document == null) {
      state = l10n.documentNotUploadedLabel;
    } else if (document!.status == 'rejected') {
      state = l10n.documentRejected;
    } else {
      state = l10n.documentUploadedShort;
    }
    final verified = document?.status == 'verified';
    final String requiredLabel;
    if (required ?? false) {
      requiredLabel = l10n.documentRequiredLabel;
    } else {
      requiredLabel = l10n.documentOptionalLabel;
    }
    final cardFill = theme.colorScheme.surfaceContainerHighest.withValues(
      alpha: 0.18,
    );

    return GlassCard(
      // 0.18 is the fill the founder approved on these two screens, where
      // the card sits on the photograph. GlassCard's own default stays at
      // 0.40 so that no other screen in the app changes.
      backgroundColor: cardFill,
      padding: EdgeInsets.zero,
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
                    // Wrap, not Row: at 320dp and 2x text the badge, the
                    // state and the expiry line do not fit on one line, and
                    // a Row would overflow the card instead of wrapping.
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (required != null)
                          _RequirementBadge(
                            label: requiredLabel,
                            required: required!,
                          ),
                        Text(
                          state,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (document?.expiresAt != null)
                          Text(
                            '${l10n.expiresOn} ${document!.expiresAt!.day}/${document!.expiresAt!.month}/${document!.expiresAt!.year}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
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
    final Color backgroundColor;
    final Color foregroundColor;
    if (required) {
      backgroundColor = theme.colorScheme.primaryContainer;
      foregroundColor = theme.colorScheme.primary;
    } else {
      backgroundColor = theme.colorScheme.surfaceContainerHighest;
      foregroundColor = theme.colorScheme.onSurfaceVariant;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: foregroundColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
