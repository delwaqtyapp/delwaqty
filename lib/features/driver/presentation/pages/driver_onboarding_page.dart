import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/core/utils/rpc_result.dart';
import 'package:delwaqty/features/driver/data/datasources/remote/supabase_driver_platform_data_source.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class DriverOnboardingPage extends ConsumerStatefulWidget {
  const DriverOnboardingPage({super.key});

  @override
  ConsumerState<DriverOnboardingPage> createState() =>
      _DriverOnboardingPageState();
}

class _DriverOnboardingPageState extends ConsumerState<DriverOnboardingPage> {
  final SupabaseClient _supabase = Supabase.instance.client;
  File? _licenseImage;
  File? _vehicleImage;
  String? _licenseError;
  String? _vehicleError;
  bool _isUploading = false;

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _pickLicenseImage() async {
    final pickedFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
    );

    if (pickedFile != null && pickedFile.path != null) {
      setState(() => _licenseImage = File(pickedFile.path!));
      _licenseError = null;
    }
  }

  Future<void> _pickVehicleImage() async {
    final pickedFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
    );

    if (pickedFile != null && pickedFile.path != null) {
      setState(() => _vehicleImage = File(pickedFile.path!));
      _vehicleError = null;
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
                  ? l10n.driverRequiredDocuments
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
                  ? l10n.driverRequiredDocuments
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
                ? l10n.driverRequiredDocuments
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

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.onboardingTitle),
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
              l10n.onboardingTitle,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 24),
            // License document section
            _buildDocumentSection(
              l10n.drivingLicense,
              Icons.description,
              _licenseImage,
              _licenseError,
              _pickLicenseImage,
              _uploadLicense,
            ),
            const SizedBox(height: 24),
            // Vehicle document section
            _buildDocumentSection(
              l10n.vehicleInfo,
              Icons.directions_car,
              _vehicleImage,
              _vehicleError,
              _pickVehicleImage,
              _uploadVehicle,
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => context.push('/driver/vehicles'),
              icon: const Icon(Icons.two_wheeler_rounded),
              label: Text(l10n.vehicleManagement),
            ),
            const SizedBox(height: 40),
            // 328x56dp is the floor, not the size. A fixed height clips the
            // label when the text scale is large, and this screen is used by
            // people who set one; a floor keeps the measured box at normal
            // scale and lets the button grow with its label. Both states share
            // the box, so starting or finishing the upload moves nothing.
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 328, minHeight: 56),
              child: _isUploading
                  ? const Center(child: CircularProgressIndicator())
                  : ElevatedButton(
                      onPressed: _completeOnboarding,
                      child: Text(l10n.complete),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocumentSection(
    String title,
    IconData icon,
    File? image,
    String? error,
    VoidCallback onPick,
    VoidCallback onUpload,
  ) {
    final l10n = AppLocalizations.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 28,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (image != null)
              Container(
                height: 120,
                width: double.infinity,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Image.file(image),
              )
            else
              Container(
                // A floor, not a height: the upload prompt is centred text, and
                // a fixed 120 clips it at a large text scale. The image box
                // above keeps its fixed height - it holds no text.
                constraints: const BoxConstraints(minHeight: 120),
                width: double.infinity,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outline
                        .withValues(alpha: 0.5),
                  ),
                  borderRadius: BorderRadius.circular(8),
                  color: Theme.of(context).colorScheme.surface
                      .withValues(alpha: 0.5),
                ),
                child: Center(
                  child: Text(
                    l10n.uploadDocument,
                    style: const TextStyle(color: Colors.grey),
                  ),
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: onPick,
                  icon: const Icon(Icons.upload_file),
                  label: Text(l10n.upload),
                ),
                if (!_isUploading)
                  ElevatedButton.icon(
                    onPressed: onUpload,
                    icon: const Icon(Icons.arrow_upward),
                    label: Text(l10n.upload),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
