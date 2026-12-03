import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/ota/ota_update_dialog.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/services/ota/ota_update_manager.dart';

/// True when [current] (the installed build code) is below the server minimum.
/// A missing, zero or negative [minimum] never blocks.
bool isBelowMinAppVersion({required int current, required int? minimum}) {
  if (minimum == null || minimum <= 0) return false;
  return current < minimum;
}

/// Reads the minimum build code for this platform from `app_public_config`.
/// Returns null (fail-open) on any error, timeout or missing row so an
/// unreachable backend never locks a user out.
Future<int?> fetchMinAppVersion({SupabaseClient? client, bool? android}) async {
  try {
    final c = client ?? Supabase.instance.client;
    final isAndroid = android ?? Platform.isAndroid;
    final column = isAndroid
        ? 'min_app_version_android'
        : 'min_app_version_ios';
    final row = await c
        .from('app_public_config')
        .select(column)
        .limit(1)
        .maybeSingle()
        .timeout(const Duration(seconds: 8));
    final raw = row?[column];
    return raw is num ? raw.toInt() : null;
  } catch (_) {
    return null;
  }
}

/// Wraps the app and replaces it with a blocking update screen while the
/// installed build is below the server minimum. Fail-open.
class MinVersionGate extends ConsumerStatefulWidget {
  const MinVersionGate({
    super.key,
    required this.child,
    this.loadMinimum,
    this.loadCurrent,
    this.checkUpdate,
    this.updateActions,
  });

  final Widget? child;
  final Future<int?> Function()? loadMinimum;
  final Future<int> Function()? loadCurrent;
  final Future<OtaCheckResult> Function(AppFlavor flavor)? checkUpdate;
  final OtaUpdateActions? updateActions;

  @override
  ConsumerState<MinVersionGate> createState() => _MinVersionGateState();
}

class _MinVersionGateState extends ConsumerState<MinVersionGate>
    with WidgetsBindingObserver {
  bool _blocked = false;
  // The nested route is built once, so its inputs are notifiers.
  final ValueNotifier<bool> _noBuild = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _busy = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    minVersionBlocked.value = false;
    _busy.dispose();
    _noBuild.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    try {
      final minimum = await (widget.loadMinimum ?? fetchMinAppVersion)();
      final current = await (widget.loadCurrent ?? _currentBuild)();
      if (!mounted) return;
      final blocked = isBelowMinAppVersion(current: current, minimum: minimum);
      minVersionBlocked.value = blocked;
      if (blocked != _blocked) setState(() => _blocked = blocked);
    } catch (_) {
      // Fail-open.
    }
  }

  static Future<int> _currentBuild() async {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  Future<void> _update(BuildContext screenContext) async {
    if (_busy.value) return;
    _busy.value = true;
    _noBuild.value = false;
    try {
      final flavor = ref.read(appFlavorProvider);
      final result = await (widget.checkUpdate ?? checkForOtaUpdate)(flavor);
      if (!mounted) return;
      if (!result.needsUpdate) {
        _noBuild.value = true;
        return;
      }
      if (!screenContext.mounted) return;
      // The screen owns its own Navigator, so the dialog opens above it and
      // never under the app's router navigator.
      await showDialog<void>(
        context: screenContext,
        barrierDismissible: false,
        builder: (_) => OtaUpdateDialog(
          flavor: flavor,
          result: result,
          actions: widget.updateActions,
        ),
      );
    } catch (_) {
      if (mounted) _noBuild.value = true;
    } finally {
      if (mounted) _busy.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child ?? const SizedBox.shrink();
    if (!_blocked) return child;
    return Stack(
      children: [
        ExcludeSemantics(child: child),
        Positioned.fill(
          child: PopScope(
            canPop: false,
            child: HeroControllerScope.none(
              child: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (routeContext) => ValueListenableBuilder<bool>(
                    valueListenable: _busy,
                    builder: (_, busy, _) => ValueListenableBuilder<bool>(
                      valueListenable: _noBuild,
                      builder: (_, noBuild, _) => _MinVersionScreen(
                        busy: busy,
                        noBuild: noBuild,
                        onUpdate: () => _update(routeContext),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MinVersionScreen extends StatelessWidget {
  const _MinVersionScreen({
    required this.busy,
    required this.noBuild,
    required this.onUpdate,
  });

  final bool busy;
  final bool noBuild;
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const GenieArt(kind: GenieKind.box, size: 120),
                const SizedBox(height: 16),
                Text(
                  l10n.minVersionTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  noBuild ? l10n.minVersionNoBuild : l10n.minVersionBody,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: busy ? null : onUpdate,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (busy) ...[
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(l10n.otaUpdateNow),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
