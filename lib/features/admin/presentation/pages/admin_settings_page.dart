import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/constants/app_constants.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/localization/admin_locale_provider.dart';
import 'package:delwaqty/core/theme/theme_mode_provider.dart';

class AdminSettingsPage extends ConsumerStatefulWidget {
  const AdminSettingsPage({super.key});

  @override
  ConsumerState<AdminSettingsPage> createState() => _AdminSettingsPageState();
}

class _AdminSettingsPageState extends ConsumerState<AdminSettingsPage> {
  late TextEditingController _appNameController;
  late TextEditingController _supportEmailController;
  late TextEditingController _maxDriversPerZoneController;
  bool _maintenanceMode = false;
  bool _requireProviderDocuments = false;
  bool _isTogglingProviderDocs = false;
  bool _isLoading = false;
  bool _hydrated = false;

  @override
  void initState() {
    super.initState();
    _appNameController = TextEditingController();
    _supportEmailController = TextEditingController();
    _maxDriversPerZoneController = TextEditingController();
    _loadSettings();
  }

  void _hydrate(Map<String, dynamic> data) {
    if (_hydrated || data.isEmpty) return;
    _hydrated = true;
    _appNameController.text =
        data['app_name'] as String? ?? AppConstants.appName;
    _supportEmailController.text = data['support_email'] as String? ?? '';
    _maxDriversPerZoneController.text =
        (data['max_drivers_per_zone'] as num?)?.toString() ?? '10';
    _maintenanceMode = data['maintenance_mode'] as bool? ?? false;
    _requireProviderDocuments =
        data['require_provider_documents'] as bool? ?? false;
  }

  Future<void> _loadSettings() async {
    final settings = await ref.read(platformSettingsProvider.future);
    _hydrate(settings);
  }

  Future<void> _onToggleRequireProviderDocuments(bool value) async {
    final l10n = AppLocalizations.of(context);
    final previous = _requireProviderDocuments;
    setState(() {
      _requireProviderDocuments = value;
      _isTogglingProviderDocs = true;
    });
    try {
      await Supabase.instance.client.rpc(
        'set_require_provider_documents',
        params: {'p_required': value},
      );
      ref.invalidate(requireProviderDocumentsProvider);
      ref.invalidate(platformSettingsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(l10n.settingsSaved),
            backgroundColor: AppColors.successLight,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _requireProviderDocuments = previous);
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(appErrorText(context, e)),
            backgroundColor: AppColors.errorLight,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isTogglingProviderDocs = false);
      }
    }
  }

  @override
  void dispose() {
    _appNameController.dispose();
    _supportEmailController.dispose();
    _maxDriversPerZoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final settingsAsync = ref.watch(platformSettingsProvider);
    final isOwner = ref.watch(adminIsOwnerProvider).asData?.value ?? false;
    final adminLocale = ref.watch(adminLocaleProvider);
    final themeMode = ref.watch(themeModeProvider);
    settingsAsync.whenData(_hydrate);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adminPlatformConfig),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _hydrated = false;
              ref.invalidate(platformSettingsProvider);
              ref.invalidate(adminIsOwnerProvider);
            },
          ),
        ],
      ),
      body: settingsAsync.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => Center(
          child: PremiumEmptyState(
            art: GenieKind.error,
            icon: Icons.error_outline_rounded,
            title: l10n.error,
            message: l10n.errorLoading,
            actionLabel: l10n.retry,
            onAction: () => ref.invalidate(platformSettingsProvider),
          ),
        ),
        data: (_) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: GenieCorner(
            kind: GenieKind.adminSettings,
            size: 56,
            end: 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedFadeIn(
                  child: Text(
                    l10n.adminPersonalSettings,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedFadeIn(
                  delay: const Duration(milliseconds: 60),
                  child: Text(
                    l10n.adminPersonalSettingsDesc,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                AnimatedFadeIn(
                  delay: const Duration(milliseconds: 120),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: [
                          ListTile(
                            title: Text(l10n.adminLanguage),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(l10n.adminLanguageDesc),
                                const SizedBox(height: 8),
                                SegmentedButton<String>(
                                  segments: [
                                    ButtonSegment(
                                      value: 'ar',
                                      label: Text(l10n.arabicAbbreviation),
                                    ),
                                    ButtonSegment(
                                      value: 'en',
                                      label: Text(l10n.englishAbbreviation),
                                    ),
                                  ],
                                  selected: {adminLocale.languageCode},
                                  onSelectionChanged: (selected) {
                                    ref
                                        .read(adminLocaleProvider.notifier)
                                        .setAdminLocale(Locale(selected.first));
                                  },
                                  style: const ButtonStyle(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(),
                          SwitchListTile(
                            title: Text(l10n.darkMode),
                            secondary: Icon(
                              themeMode == ThemeMode.dark
                                  ? Icons.dark_mode_rounded
                                  : Icons.light_mode_rounded,
                            ),
                            value: themeMode == ThemeMode.dark,
                            onChanged: (_) {
                              ref
                                  .read(themeModeProvider.notifier)
                                  .toggleTheme();
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (isOwner) ...[
                  const SizedBox(height: 24),
                  AnimatedFadeIn(
                    delay: const Duration(milliseconds: 150),
                    child: Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: const Color(0xFFD4AF37)
                              .withValues(alpha: 0.55),
                          width: 1.4,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD4AF37)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.verified_user_rounded,
                                    size: 15,
                                    color: Color(0xFFD4AF37),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      l10n.ownerExclusiveControlBadge,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFD4AF37),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                l10n.requireProviderDocumentsTitle,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  l10n.requireProviderDocumentsSubtitle,
                                ),
                              ),
                              value: _requireProviderDocuments,
                              onChanged: _isTogglingProviderDocs
                                  ? null
                                  : _onToggleRequireProviderDocuments,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                AnimatedFadeIn(
                  delay: const Duration(milliseconds: 180),
                  child: Text(
                    l10n.adminGlobalSettings,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedFadeIn(
                  delay: const Duration(milliseconds: 240),
                  child: Text(
                    l10n.adminGlobalSettingsDesc,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                AnimatedFadeIn(
                  delay: const Duration(milliseconds: 300),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextField(
                            controller: _appNameController,
                            decoration: InputDecoration(
                              labelText: l10n.appName,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _supportEmailController,
                            decoration: InputDecoration(
                              labelText: l10n.supportEmail,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _maxDriversPerZoneController,
                            decoration: InputDecoration(
                              labelText: l10n.maxDriversPerZone,
                              border: const OutlineInputBorder(),
                            ),
                            keyboardType: TextInputType.number,
                          ),
                          const SizedBox(height: 12),
                          SwitchListTile(
                            title: Text(l10n.maintenanceMode),
                            subtitle: Text(l10n.maintenanceModeDesc),
                            value: _maintenanceMode,
                            onChanged: (value) {
                              setState(() => _maintenanceMode = value);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                AnimatedFadeIn(
                  delay: const Duration(milliseconds: 360),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _isLoading ? null : _saveSettings,
                      child: _isLoading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l10n.saveSettings),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _saveSettings() async {
    final l10n = AppLocalizations.of(context);
    if (!_hydrated) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.failedToLoad)));
      return;
    }
    setState(() => _isLoading = true);

    final isOwner = ref.read(adminIsOwnerProvider).asData?.value ?? false;
    final adminService = ref.read(adminServiceProvider);
    final payload = <String, dynamic>{
      'app_name': _appNameController.text.trim().isEmpty
          ? AppConstants.appName
          : _appNameController.text.trim(),
      'support_email': _supportEmailController.text.trim(),
      'max_drivers_per_zone':
          int.tryParse(_maxDriversPerZoneController.text) ?? 10,
      'maintenance_mode': _maintenanceMode,
      if (isOwner) 'require_provider_documents': _requireProviderDocuments,
    };
    final success = await adminService.updateSettings(payload);

    setState(() => _isLoading = false);

    if (mounted) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(success ? l10n.settingsSaved : l10n.settingsFailed),
          backgroundColor: success
              ? AppColors.successLight
              : AppColors.errorLight,
        ),
      );
    }

    ref.invalidate(platformSettingsProvider);
    ref.invalidate(requireProviderDocumentsProvider);
  }
}
