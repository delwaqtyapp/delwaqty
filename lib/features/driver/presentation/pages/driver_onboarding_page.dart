import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/core/utils/rpc_result.dart';
import 'package:delwaqty/features/driver/data/datasources/remote/supabase_driver_platform_data_source.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/driver/domain/entities/driver_document.dart';
import 'package:delwaqty/features/driver/presentation/providers/captain_document_rule.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

/// The captain's documents as the server holds them.
///
/// The Complete button is driven by this read, not by what is picked in the
/// form: a file that was picked and failed to upload must not enable a submit
/// that the server will refuse.
final _onboardingDocumentsProvider =
    FutureProvider.family<List<DriverDocument>, String>((ref, driverId) async {
      final repo = ref.watch(driverRepositoryProvider);
      return repo.getDocuments(driverId);
    });

class DriverOnboardingPage extends ConsumerStatefulWidget {
  const DriverOnboardingPage({super.key});

  @override
  ConsumerState<DriverOnboardingPage> createState() =>
      _DriverOnboardingPageState();
}

class _DriverOnboardingPageState extends ConsumerState<DriverOnboardingPage> {
  final SupabaseClient _supabase = Supabase.instance.client;
  File? _identityImage;
  File? _licenseImage;
  File? _vehicleImage;
  String? _identityError;
  String? _licenseError;
  String? _vehicleError;
  bool _isUploading = false;

  @override
  void dispose() {
    super.dispose();
  }

  Future<bool> _pickLicenseImage() async {
    final pickedFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
    );

    if (pickedFile != null && pickedFile.path != null) {
      setState(() => _licenseImage = File(pickedFile.path!));
      _licenseError = null;
      return true;
    }
    return false;
  }

  Future<void> _pickAndUploadLicense() async {
    if (!await _pickLicenseImage()) return;
    if (mounted) await _uploadLicense();
  }

  Future<bool> _pickVehicleImage() async {
    final pickedFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
    );

    if (pickedFile != null && pickedFile.path != null) {
      setState(() => _vehicleImage = File(pickedFile.path!));
      _vehicleError = null;
      return true;
    }
    return false;
  }

  Future<void> _pickAndUploadVehicle() async {
    if (!await _pickVehicleImage()) return;
    if (mounted) await _uploadVehicle();
  }

  Future<bool> _pickIdentityImage() async {
    final pickedFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
    );

    if (pickedFile != null && pickedFile.path != null) {
      setState(() => _identityImage = File(pickedFile.path!));
      _identityError = null;
      return true;
    }
    return false;
  }

  /// One action per card: pick, then send. The split stays internal because the
  /// upload needs the bytes and a driver id; the screen shows one control.
  Future<void> _pickAndUploadIdentity() async {
    if (!await _pickIdentityImage()) return;
    if (mounted) await _uploadIdentity();
  }

  /// The refusal text for REQUIRED_DOCUMENTS_MISSING, in the rule state the
  /// screen is actually in. The identity-only sentence is only true when the
  /// server has said the switch is off; in every other state it would tell a
  /// captain refused for a missing licence that the licence is optional.
  String _requiredDocumentsRefusal(AppLocalizations l10n) {
    final rule =
        ref.read(captainDocumentRuleProvider).asData?.value ??
        CaptainDocumentRule.unknown;
    return switch (rule) {
      CaptainDocumentRule.identityOnly => l10n.driverRequiredDocuments,
      CaptainDocumentRule.readFailed => l10n.onboardingMissingRequiredDocument,
      _ => l10n.onboardingDocumentsLeadAll,
    };
  }

  Future<void> _uploadIdentity() async {
    final l10n = AppLocalizations.of(context);
    if (_identityImage == null) return;
    setState(() => _isUploading = true);
    try {
      final authId = _supabase.auth.currentUser?.id;
      if (authId == null) return;
      // upsert_driver_document keys on driver_documents.driver_id which
      // REFERENCES drivers(id) — NOT the auth uid.
      final profileAsync = await ref.read(driverProfileProvider(authId).future);
      final driverId = profileAsync?.id;
      if (driverId == null) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showTrackedSnackBar(SnackBar(content: Text(l10n.failedToLoad)));
        }
        return;
      }
      // The documents screen already uploads the national ID under
      // `driver_documents/<drivers.id>/…` into the `driver-documents` bucket,
      // and 790 reads the row's own bucket (`_driver_identity_on_file`), so the
      // same key shape is used here: one document, whichever screen wrote it.
      final extension = _identityImage!.path.split('.').last.toLowerCase();
      final fileName =
          'driver_documents/$driverId/${DateTime.now().millisecondsSinceEpoch}_identity.$extension';
      final fileBytes = await _identityImage!.readAsBytes();
      await _supabase.storage
          .from('driver-documents')
          .uploadBinary(
            fileName,
            fileBytes,
            fileOptions: FileOptions(
              contentType: extension == 'png'
                  ? 'image/png'
                  : extension == 'webp'
                  ? 'image/webp'
                  : 'image/jpeg',
            ),
          );

      final result = await _supabase.rpc(
        'upsert_driver_document',
        params: {
          'p_driver_id': driverId,
          'p_doc_type': 'identity',
          'p_file_url': fileName,
          'p_file_name': _identityImage!.path.split('/').last,
          'p_file_size': _identityImage!.lengthSync(),
          'p_expires_at': null,
        },
      );
      checkedRpcResult(result, onFailure: DriverPlatformException.new);

      if (mounted) {
        setState(() {
          _identityError = null;
        });
        ref.invalidate(_onboardingDocumentsProvider(driverId));
        ScaffoldMessenger.of(
          context,
        ).showTrackedSnackBar(SnackBar(content: Text(l10n.documentUploaded)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _identityError = appErrorText(context, e));
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(
              e is DriverPlatformException &&
                      e.reason == 'REQUIRED_DOCUMENTS_MISSING'
                  ? _requiredDocumentsRefusal(l10n)
                  : appErrorText(context, e),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _uploadLicense() async {
    final l10n = AppLocalizations.of(context);
    if (_licenseImage == null) return;
    setState(() => _isUploading = true);
    try {
      final authId = _supabase.auth.currentUser?.id;
      if (authId == null) return;
      // upsert_driver_document keys on driver_documents.driver_id which
      // REFERENCES drivers(id) — NOT the auth uid. Passing the uid made
      // every upload fail with a foreign-key violation.
      final profileAsync = await ref.read(driverProfileProvider(authId).future);
      final driverId = profileAsync?.id;
      if (driverId == null) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showTrackedSnackBar(SnackBar(content: Text(l10n.failedToLoad)));
        }
        return;
      }
      // Storage RLS requires the SECOND path segment to be the driver id
      // (064_driver_documents.sql), so the key is <folder>/<drivers.id>/…
      final extension = _licenseImage!.path.split('.').last.toLowerCase();
      final fileName =
          'driver_licenses/$driverId/${DateTime.now().millisecondsSinceEpoch}.$extension';
      final fileBytes = await _licenseImage!.readAsBytes();
      await _supabase.storage
          .from('driver-documents')
          .uploadBinary(
            fileName,
            fileBytes,
            fileOptions: FileOptions(
              contentType: extension == 'png'
                  ? 'image/png'
                  : extension == 'webp'
                  ? 'image/webp'
                  : 'image/jpeg',
            ),
          );
      final fileUrl = fileName;

      final result = await _supabase.rpc(
        'upsert_driver_document',
        params: {
          'p_driver_id': driverId,
          'p_doc_type': 'driving_license',
          'p_file_url': fileUrl,
          'p_file_name': 'license.jpg',
          'p_file_size': _licenseImage!.lengthSync(),
          'p_expires_at': null,
        },
      );
      checkedRpcResult(result, onFailure: DriverPlatformException.new);

      if (mounted) {
        setState(() {
          _licenseError = null;
        });
        ref.invalidate(_onboardingDocumentsProvider(driverId));
        ScaffoldMessenger.of(
          context,
        ).showTrackedSnackBar(SnackBar(content: Text(l10n.documentUploaded)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _licenseError = appErrorText(context, e));
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(
              e is DriverPlatformException &&
                      e.reason == 'REQUIRED_DOCUMENTS_MISSING'
                  ? _requiredDocumentsRefusal(l10n)
                  : e is DriverPlatformException &&
                        e.reason == 'ACTIVE_VEHICLE_REQUIRED'
                  ? l10n.driverActiveVehicleRequired
                  : appErrorText(context, e),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _uploadVehicle() async {
    final l10n = AppLocalizations.of(context);
    if (_vehicleImage == null) return;
    setState(() => _isUploading = true);
    try {
      final authId = _supabase.auth.currentUser?.id;
      if (authId == null) return;
      // upsert_driver_document keys on driver_documents.driver_id which
      // REFERENCES drivers(id) — NOT the auth uid. Passing the uid made
      // every upload fail with a foreign-key violation.
      final profileAsync = await ref.read(driverProfileProvider(authId).future);
      final driverId = profileAsync?.id;
      if (driverId == null) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showTrackedSnackBar(SnackBar(content: Text(l10n.failedToLoad)));
        }
        return;
      }
      // Storage RLS requires the SECOND path segment to be the driver id
      // (064_driver_documents.sql), so the key is <folder>/<drivers.id>/…
      final extension = _vehicleImage!.path.split('.').last.toLowerCase();
      final fileName =
          'driver_vehicles/$driverId/${DateTime.now().millisecondsSinceEpoch}.$extension';
      final fileBytes = await _vehicleImage!.readAsBytes();
      await _supabase.storage
          .from('driver-documents')
          .uploadBinary(
            fileName,
            fileBytes,
            fileOptions: FileOptions(
              contentType: extension == 'png'
                  ? 'image/png'
                  : extension == 'webp'
                  ? 'image/webp'
                  : 'image/jpeg',
            ),
          );
      // The bucket is PRIVATE, so a public URL cannot be read by anyone;
      // store a signed URL that the admin console can open.
      final fileUrl = fileName;

      final result = await _supabase.rpc(
        'upsert_driver_document',
        params: {
          'p_driver_id': driverId,
          'p_doc_type': 'vehicle_registration',
          'p_file_url': fileUrl,
          'p_file_name': 'vehicle.jpg',
          'p_file_size': _vehicleImage!.lengthSync(),
          'p_expires_at': null,
        },
      );
      checkedRpcResult(result, onFailure: DriverPlatformException.new);

      if (mounted) {
        setState(() {
          _vehicleError = null;
        });
        ref.invalidate(_onboardingDocumentsProvider(driverId));
        ScaffoldMessenger.of(
          context,
        ).showTrackedSnackBar(SnackBar(content: Text(l10n.documentUploaded)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _vehicleError = appErrorText(context, e));
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(
              e is DriverPlatformException &&
                      e.reason == 'REQUIRED_DOCUMENTS_MISSING'
                  ? _requiredDocumentsRefusal(l10n)
                  : e is DriverPlatformException &&
                        e.reason == 'ACTIVE_VEHICLE_REQUIRED'
                  ? l10n.driverActiveVehicleRequired
                  : appErrorText(context, e),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  /// Finishes onboarding for real.
  ///
  /// The button used to be a bare `Navigator.pop()`, so
  /// `complete_driver_onboarding` was never called and
  /// drivers.onboarding_completed stayed false for every driver who
  /// onboarded through the app.
  Future<void> _completeOnboarding() async {
    final l10n = AppLocalizations.of(context);
    final authId = _supabase.auth.currentUser?.id;
    if (authId == null) return;

    setState(() => _isUploading = true);
    try {
      final profile = await ref.read(driverProfileProvider(authId).future);
      final driverId = profile?.id;
      if (driverId == null) throw StateError('Driver profile not found');
      await ref.read(driverRepositoryProvider).completeOnboarding(driverId);
      ref.invalidate(driverProfileProvider(authId));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(l10n.onboardingCompleted)));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/driver');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUploading = false);
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(
            e is DriverPlatformException &&
                    e.reason == 'REQUIRED_DOCUMENTS_MISSING'
                ? _requiredDocumentsRefusal(l10n)
                : e is DriverPlatformException &&
                      e.reason == 'ACTIVE_VEHICLE_REQUIRED'
                ? l10n.driverActiveVehicleRequired
                : appErrorText(context, e),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final authId = _supabase.auth.currentUser?.id;
    final driverId = authId == null
        ? null
        : ref.watch(driverProfileProvider(authId)).asData?.value?.id;
    // While the read is in flight, and when the server predates 1317, the
    // stricter rule is shown: the switch has not said "off" yet.
    final rule =
        ref.watch(captainDocumentRuleProvider).asData?.value ??
        CaptainDocumentRule.unknown;
    final documentsAsync = driverId == null
        ? null
        : ref.watch(_onboardingDocumentsProvider(driverId));
    final documents = documentsAsync?.asData?.value;
    final documentsFailed = documentsAsync?.hasError ?? false;
    final identityOnFile =
        documents != null && isDocumentOnFile(documents, 'identity');
    final vehicleOnFile =
        documents != null &&
        isDocumentOnFile(documents, 'driving_license') &&
        isDocumentOnFile(documents, 'vehicle_registration');
    final ruleOnFile =
        documents != null &&
        rule != CaptainDocumentRule.readFailed &&
        captainDocumentsSatisfied(
          rule: rule,
          identityOnFile: identityOnFile,
          vehicleOnFile: vehicleOnFile,
        );
    // A failed or still-running documents read must not lock a captain out of
    // signup: the server refusal stays the fallback. The identity card's
    // Required badge and its empty row are the whole message when the read
    // says it is missing.
    final canComplete =
        documentsFailed ||
        documents == null ||
        captainDocumentsSatisfied(
          rule: rule,
          identityOnFile: identityOnFile,
          vehicleOnFile: vehicleOnFile,
        );
    // A refused identity document used to be invisible here: the card fell
    // back to "not uploaded" and the captain was never told the last upload
    // was refused, or why. The sentence is generic on purpose - the server
    // does not always send a reason - and the reason, when it comes, is the
    // same field the document-management screen already renders.
    var identityRejected = false;
    String? identityRejectionReason;
    if (documents != null) {
      for (final doc in documents) {
        if (doc.docType != 'identity') continue;
        identityRejected = doc.status == 'rejected';
        identityRejectionReason = doc.rejectionReason;
        break;
      }
    }
    final vehicleRequiredShown = vehicleDocumentsShownAsRequired(rule);
    // A failed rule read states no requirement class: see
    // vehicleRequirementStated for why neither badge would be true there.
    final ruleStated = vehicleRequirementStated(rule);
    final vehicleBadge = !ruleStated
        ? null
        : vehicleRequiredShown
        ? l10n.documentRequiredLabel
        : l10n.documentOptionalLabel;
    final vehicleHint = !ruleStated
        ? null
        : vehicleRequiredShown
        ? l10n.documentRequiredHint
        : l10n.documentOptionalHint;

    // The captain screens use the backdrop and the glass every other screen
    // already uses: AuthBackdrop rotates the shipped scene per launch, light
    // scenes in the light theme and dark ones in the dark theme, and the cards
    // are GlassCard so the scene is visible through them.
    final tone = AuthTone.of(context);
    return AuthBackdrop(
      contentScrim: 0.24,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          // AppBar defaults to a 3dp under-scroll surface tint.
          scrolledUnderElevation: 0,
          title: Text(
            l10n.onboardingTitle,
            style: TextStyle(color: tone.title),
          ),
          leading: IconButton(
            tooltip: l10n.back,
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/driver');
              }
            },
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                !ruleStated
                    ? l10n.onboardingDocumentsRuleUnconfirmed
                    : vehicleRequiredShown
                    ? l10n.onboardingDocumentsLeadAll
                    : l10n.onboardingDocumentsLead,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: tone.soft),
              ),
              const SizedBox(height: 16),
              if (ruleOnFile) ...[
                GlassCard(
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .primaryContainer
                      .withValues(alpha: 0.55),
                  padding: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.documentsCompleteTitle,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n.onboardingNoOtherDocuments,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (identityRejected) ...[
                GlassCard(
                  backgroundColor: Theme.of(context).colorScheme.errorContainer
                      .withValues(alpha: 0.55),
                  padding: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.nationalIdRejectedSentence,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (identityRejectionReason != null &&
                            identityRejectionReason.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            '${l10n.rejectionReason}: $identityRejectionReason',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              // Identity document section: the only document the rule requires.
              _buildDocumentSection(
                title: l10n.identityDocument,
                subtitle: l10n.identityDocumentSubtitle,
                icon: Icons.badge_outlined,
                badge: l10n.documentRequiredLabel,
                image: _identityImage,
                error: _identityError,
                onAction: _pickAndUploadIdentity,
                uploadLabel: l10n.uploadIdCard,
                onFile: identityOnFile,
              ),
              const SizedBox(height: 16),
              // Driving license: required only while the platform switch is on.
              _buildDocumentSection(
                title: l10n.drivingLicense,
                subtitle: vehicleHint,
                icon: Icons.description,
                badge: vehicleBadge,
                image: _licenseImage,
                error: _licenseError,
                onAction: _pickAndUploadLicense,
                uploadLabel: l10n.upload,
                onFile:
                    documents != null &&
                    isDocumentOnFile(documents, 'driving_license'),
              ),
              const SizedBox(height: 16),
              // Vehicle registration. Vehicle Management lives in this card's
              // action row: it manages the vehicle the paper belongs to.
              _buildDocumentSection(
                title: l10n.vehicleRegistration,
                subtitle: vehicleHint,
                icon: Icons.directions_car,
                badge: vehicleBadge,
                image: _vehicleImage,
                error: _vehicleError,
                onAction: _pickAndUploadVehicle,
                uploadLabel: l10n.upload,
                onFile:
                    documents != null &&
                    isDocumentOnFile(documents, 'vehicle_registration'),
                trailing: TextButton.icon(
                  onPressed: () => context.push('/driver/vehicles'),
                  icon: const Icon(Icons.two_wheeler_rounded),
                  label: Text(l10n.vehicleManagement),
                ),
              ),
              const SizedBox(height: 40),
              if (_isUploading)
                const Center(child: CircularProgressIndicator())
              else
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: canComplete ? _completeOnboarding : null,
                    child: Text(l10n.complete),
                  ),
                ),
              // A button that cannot be pressed and says nothing about why is the
              // defect this screen exists to remove, so it always says why.
              // Shown when the button cannot be pressed, and also when the rule
              // could not be read: there the button is enabled but the screen
              // still owes the captain the reason it cannot promise anything.
              if (!canComplete || !ruleStated) ...[
                const SizedBox(height: 10),
                // It sits on the photograph, where onSurfaceVariant measures
                // 2.3:1 at the bottom of the frame. A quiet surface under it -
                // not a card: no border, no shadow, smaller radius - puts it at
                // 5.5:1 without dimming the scene anywhere else.
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Text(
                    !ruleStated
                        ? l10n.onboardingDocumentsRuleUnconfirmed
                        : l10n.onboardingMissingRequiredDocument,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDocumentSection({
    required String title,
    String? subtitle,
    required IconData icon,
    // Null when the screen cannot state the requirement class: the badge is
    // then omitted rather than guessed.
    required String? badge,
    required File? image,
    required String? error,
    required VoidCallback onAction,
    required String uploadLabel,
    required bool onFile,
    Widget? trailing,
  }) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return GlassCard(
      // 0.18 is the fill the founder approved on these two screens, where
      // the card sits on the photograph. GlassCard's own default stays at
      // 0.40 so that no other screen in the app changes.
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest
          .withValues(alpha: 0.18),
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 28, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 8),
                  _RequirementBadge(label: badge),
                ],
              ],
            ),
            const SizedBox(height: 12),
            if (image != null)
              Container(
                height: 120,
                width: double.infinity,
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outline),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Image.file(image),
              )
            else
              // Not a control. It carries no gesture, so it must not look like
              // one: no arrow, no imperative, a hairline instead of a dashed
              // drop zone. The one pressable thing on the card is the button.
              Container(
                height: 120,
                width: double.infinity,
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(8),
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.35,
                  ),
                ),
                child: Center(
                  child: onFile
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(height: 6),
                            Text(l10n.documentUploadedShort),
                          ],
                        )
                      : Text(
                          l10n.documentNotUploadedLabel,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (trailing != null) ...[trailing, const SizedBox(width: 8)],
                // One control per card, as the approved frames draw it: it
                // opens the picker and sends the file on selection. An uploaded
                // document offers the same control to replace it, because a
                // blurred photo is the one thing a captain may need to fix.
                if (onFile)
                  OutlinedButton.icon(
                    onPressed: _isUploading ? null : onAction,
                    icon: const Icon(Icons.upload_file),
                    label: Text(l10n.replace),
                  )
                else
                  ElevatedButton.icon(
                    onPressed: _isUploading ? null : onAction,
                    icon: const Icon(Icons.arrow_upward),
                    label: Text(uploadLabel),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The requirement class of a document row: Required, or Optional.
class _RequirementBadge extends StatelessWidget {
  const _RequirementBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
