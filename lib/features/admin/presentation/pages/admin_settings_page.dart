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
import 'package:delwaqty/core/localization/dynamic_locale.dart';
import 'package:delwaqty/shared/widgets/language_picker.dart';
import 'package:delwaqty/core/theme/theme_mode_provider.dart';
import 'package:delwaqty/features/admin/domain/entities/ramadan_settings.dart';

class AdminSettingsPage extends ConsumerStatefulWidget {
  const AdminSettingsPage({super.key});

  @override
  ConsumerState<AdminSettingsPage> createState() => _AdminSettingsPageState();
}

class _AdminSettingsPageState extends ConsumerState<AdminSettingsPage> {
  late TextEditingController _appNameController;
  late TextEditingController _supportEmailController;
  late TextEditingController _maxDriversPerZoneController;
  late TextEditingController _maxDeliveryRadiusController;
  bool _maintenanceMode = false;
  bool _savedMaintenanceMode = false;
  bool _requireProviderDocuments = false;
  bool _isTogglingProviderDocs = false;
  // 1431: Ramadan mode settings, owner-only like the other launch
  // switches. Default off; nothing reads them yet.
  RamadanSettings _ramadan = const RamadanSettings();
  String? _ramadanError;
  bool _isLoading = false;
  bool _hydrated = false;
  String? _appNameError;
  String? _supportEmailError;
  String? _maxDriversError;
  String? _deliveryRadiusError;

  @override
  void initState() {
    super.initState();
    _appNameController = TextEditingController();
    _supportEmailController = TextEditingController();
    _maxDriversPerZoneController = TextEditingController();
    _maxDeliveryRadiusController = TextEditingController();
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
    // 672: platform-wide default reach for merchants that declare none.
    _maxDeliveryRadiusController.text =
        (data['default_max_delivery_radius_km'] as num?)?.toString() ?? '15';
    _maintenanceMode = data['maintenance_mode'] as bool? ?? false;
    _savedMaintenanceMode = _maintenanceMode;
    _requireProviderDocuments =
        data['require_provider_documents'] as bool? ?? false;
    _ramadan = RamadanSettings.fromSettingsMap(data);
  }

  Future<void> _loadSettings() async {
    try {
      final settings = await ref.read(platformSettingsProvider.future);
      if (mounted) _hydrate(settings);
    } catch (_) {
      // The page body shows the error state with retry; nothing to do here.
    }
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

  Future<void> _pickRamadanDate({required bool isStart}) async {
    final current = isStart ? _ramadan.startDate : _ramadan.endDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2026),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _ramadan = isStart
          ? _ramadan.copyWith(startDate: picked)
          : _ramadan.copyWith(endDate: picked);
    });
  }

  Future<void> _pickRamadanTime({required bool isIftar}) async {
    final current = isIftar ? _ramadan.iftarTime : _ramadan.suhoorTime;
    final picked = await showTimePicker(
      context: context,
      initialTime: current == null
          ? const TimeOfDay(hour: 18, minute: 0)
          : TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (picked == null || !mounted) return;
    final value = RamadanTime(hour: picked.hour, minute: picked.minute);
    setState(() {
      _ramadan = isIftar
          ? _ramadan.copyWith(iftarTime: value)
          : _ramadan.copyWith(suhoorTime: value);
    });
  }

  @override
  void dispose() {
    _appNameController.dispose();
    _supportEmailController.dispose();
    _maxDriversPerZoneController.dispose();
    _maxDeliveryRadiusController.dispose();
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
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.language_rounded),
                                  label: Text(
                                    ref
                                            .watch(adminLocaleSelectionProvider)
                                            .isManual
                                        ? (kLanguageAutonyms[adminLocale
                                                  .languageCode] ??
                                              adminLocale.languageCode)
                                        : l10n.languagePhoneOption,
                                  ),
                                  onPressed: () => showLanguagePickerSheet(
                                    context,
                                    selection: ref.read(
                                      adminLocaleSelectionProvider,
                                    ),
                                    onPickLanguage: (code) => ref
                                        .read(
                                          adminLocaleSelectionProvider.notifier,
                                        )
                                        .setLocale(Locale(code)),
                                    onPickPhone: () => ref
                                        .read(
                                          adminLocaleSelectionProvider.notifier,
                                        )
                                        .usePhoneLanguage(),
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
                            enabled: isOwner,
                            decoration: InputDecoration(
                              labelText: l10n.appName,
                              border: const OutlineInputBorder(),
                              errorText: _appNameError,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _supportEmailController,
                            decoration: InputDecoration(
                              labelText: l10n.supportEmail,
                              border: const OutlineInputBorder(),
                              errorText: _supportEmailError,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _maxDriversPerZoneController,
                            decoration: InputDecoration(
                              labelText: l10n.maxDriversPerZone,
                              border: const OutlineInputBorder(),
                              errorText: _maxDriversError,
                            ),
                            keyboardType: TextInputType.number,
                          ),
                          const SizedBox(height: 12),
                          // 672: the reach a merchant gets when it declares no
                          // delivery_zones row and no profile radius. Saved
                          // through its own permission-gated RPC, not through
                          // the settings upsert.
                          TextField(
                            controller: _maxDeliveryRadiusController,
                            decoration: InputDecoration(
                              labelText: l10n.defaultDeliveryRadiusKm,
                              border: const OutlineInputBorder(),
                              errorText: _deliveryRadiusError,
                            ),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SwitchListTile(
                            title: Text(l10n.maintenanceMode),
                            subtitle: Text(l10n.maintenanceModeDesc),
                            value: _maintenanceMode,
                            // Maintenance mode takes the platform offline:
                            // owner-only, and enabling it needs a confirm.
                            onChanged: !isOwner
                                ? null
                                : (value) async {
                                    if (value && !_maintenanceMode) {
                                      final ok = await showDialog<bool>(
                                        context: context,
                                        builder: (ctx) => AlertDialog(
                                          title: Text(l10n.maintenanceMode),
                                          content: Text(
                                            l10n.maintenanceModeDesc,
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.of(ctx).pop(false),
                                              child: Text(l10n.cancel),
                                            ),
                                            FilledButton(
                                              onPressed: () =>
                                                  Navigator.of(ctx).pop(true),
                                              child: Text(l10n.confirm),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (ok != true || !mounted) return;
                                    }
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
                  delay: const Duration(milliseconds: 330),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              l10n.ramadanModeTitle,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(l10n.ramadanModeDesc),
                            ),
                            value: _ramadan.enabled,
                            // 1431: owner-only, enforced again by the
                            // platform_settings guard on the server.
                            onChanged: !isOwner
                                ? null
                                : (value) => setState(
                                    () => _ramadan = _ramadan.copyWith(
                                      enabled: value,
                                    ),
                                  ),
                          ),
                          const Divider(),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(l10n.ramadanStartDate),
                            subtitle: Text(
                              _ramadan.startDate == null
                                  ? l10n.ramadanNotSet
                                  : MaterialLocalizations.of(
                                      context,
                                    ).formatMediumDate(_ramadan.startDate!),
                            ),
                            trailing: _ramadan.startDate == null || !isOwner
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.clear_rounded),
                                    onPressed: () => setState(
                                      () => _ramadan = _ramadan.copyWith(
                                        clearStartDate: true,
                                      ),
                                    ),
                                  ),
                            onTap: !isOwner
                                ? null
                                : () => _pickRamadanDate(isStart: true),
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(l10n.ramadanEndDate),
                            subtitle: Text(
                              _ramadan.endDate == null
                                  ? l10n.ramadanNotSet
                                  : MaterialLocalizations.of(
                                      context,
                                    ).formatMediumDate(_ramadan.endDate!),
                            ),
                            trailing: _ramadan.endDate == null || !isOwner
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.clear_rounded),
                                    onPressed: () => setState(
                                      () => _ramadan = _ramadan.copyWith(
                                        clearEndDate: true,
                                      ),
                                    ),
                                  ),
                            onTap: !isOwner
                                ? null
                                : () => _pickRamadanDate(isStart: false),
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(l10n.ramadanIftarTime),
                            subtitle: Text(
                              _ramadan.iftarTime == null
                                  ? l10n.ramadanNotSet
                                  : TimeOfDay(
                                      hour: _ramadan.iftarTime!.hour,
                                      minute: _ramadan.iftarTime!.minute,
                                    ).format(context),
                            ),
                            trailing: _ramadan.iftarTime == null || !isOwner
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.clear_rounded),
                                    onPressed: () => setState(
                                      () => _ramadan = _ramadan.copyWith(
                                        clearIftarTime: true,
                                      ),
                                    ),
                                  ),
                            onTap: !isOwner
                                ? null
                                : () => _pickRamadanTime(isIftar: true),
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(l10n.ramadanSuhoorTime),
                            subtitle: Text(
                              _ramadan.suhoorTime == null
                                  ? l10n.ramadanNotSet
                                  : TimeOfDay(
                                      hour: _ramadan.suhoorTime!.hour,
                                      minute: _ramadan.suhoorTime!.minute,
                                    ).format(context),
                            ),
                            trailing: _ramadan.suhoorTime == null || !isOwner
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.clear_rounded),
                                    onPressed: () => setState(
                                      () => _ramadan = _ramadan.copyWith(
                                        clearSuhoorTime: true,
                                      ),
                                    ),
                                  ),
                            onTap: !isOwner
                                ? null
                                : () => _pickRamadanTime(isIftar: false),
                          ),
                          if (_ramadanError != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                _ramadanError!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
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

  /// Validates the inputs before saving (F46). Previously an empty app
  /// name silently fell back to the default, a bad email was saved as-is,
  /// and any non-numeric max-drivers value silently became 10.
  /// Returns true only when every field is valid.
  bool _validate() {
    final l10n = AppLocalizations.of(context);
    final appName = _appNameController.text.trim();
    final email = _supportEmailController.text.trim();
    final maxDrivers = int.tryParse(_maxDriversPerZoneController.text.trim());
    final radius = double.tryParse(_maxDeliveryRadiusController.text.trim());
    setState(() {
      // No dedicated "invalid value" string exists in the arb files, so
      // the existing field-required string names the offending field.
      _appNameError = appName.isEmpty
          ? l10n.fieldRequiredWithName(l10n.appName)
          : null;
      _supportEmailError =
          email.isEmpty || RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)
          ? null
          : l10n.fieldRequiredWithName(l10n.supportEmail);
      _maxDriversError =
          maxDrivers == null || maxDrivers < 1 || maxDrivers > 100
          ? l10n.fieldRequiredWithName(l10n.maxDriversPerZone)
          : null;
      // 672: the server enforces 1..200; refuse the value here too so the
      // admin sees which field is wrong instead of a generic save failure.
      _deliveryRadiusError = radius == null || radius < 1 || radius > 200
          ? l10n.fieldRequiredWithName(l10n.defaultDeliveryRadiusKm)
          : null;
      // 1431: the database check constraint refuses an end date before
      // the start date; name it here so the owner sees which field.
      _ramadanError = _ramadan.hasValidRange
          ? null
          : l10n.ramadanEndBeforeStart;
    });
    return _appNameError == null &&
        _supportEmailError == null &&
        _maxDriversError == null &&
        _deliveryRadiusError == null &&
        _ramadanError == null;
  }

  Future<void> _saveSettings() async {
    final l10n = AppLocalizations.of(context);
    if (!_hydrated) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.failedToLoad)));
      return;
    }
    if (!_validate()) return;
    // Enabling maintenance mode from the saved value takes the platform
    // offline: confirm again at save time, not just at toggle time.
    if (_maintenanceMode && !_savedMaintenanceMode) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.maintenanceMode),
          content: Text(l10n.maintenanceModeDesc),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.confirm),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _isLoading = true);

    final isOwner = ref.read(adminIsOwnerProvider).asData?.value ?? false;
    final adminService = ref.read(adminServiceProvider);
    final payload = <String, dynamic>{
      'app_name': _appNameController.text.trim(),
      'support_email': _supportEmailController.text.trim(),
      'max_drivers_per_zone': int.parse(
        _maxDriversPerZoneController.text.trim(),
      ),
      'maintenance_mode': _maintenanceMode,
      if (isOwner) 'require_provider_documents': _requireProviderDocuments,
      // 1431: owner-only on the server too; a non-owner admin saving
      // other settings must not send these keys at all.
      if (isOwner) ..._ramadan.toPayload(),
    };
    var success = await adminService.updateSettings(payload);
    // 672: the radius is its own permission-gated RPC (SETTINGS_EDIT plus
    // owner/country scope), so it is saved separately and both must succeed.
    final radiusSaved = await adminService.setDefaultDeliveryRadius(
      double.parse(_maxDeliveryRadiusController.text.trim()),
    );
    success = success && radiusSaved;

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
    if (success) {
      _savedMaintenanceMode = _maintenanceMode;
    }

    ref.invalidate(platformSettingsProvider);
    ref.invalidate(requireProviderDocumentsProvider);
  }
}
