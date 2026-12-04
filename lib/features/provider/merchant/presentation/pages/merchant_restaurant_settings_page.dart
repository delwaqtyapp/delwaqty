import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/provider/merchant/data/restaurant_settings_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Restaurant settings (R4-M11): today only the auto-accept toggle — the
/// merchant finally sees whether a cash order confirms itself or waits
/// for his tap, and can change it.
class MerchantRestaurantSettingsPage extends ConsumerStatefulWidget {
  const MerchantRestaurantSettingsPage({super.key});

  @override
  ConsumerState<MerchantRestaurantSettingsPage> createState() =>
      _MerchantRestaurantSettingsPageState();
}

class _MerchantRestaurantSettingsPageState
    extends ConsumerState<MerchantRestaurantSettingsPage> {
  bool? _autoAccept;
  Object? _error;
  bool _loading = true, _busy = false;

  RestaurantSettingsApi get _api => ref.read(restaurantSettingsApiProvider);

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
      final value = await _api.autoAcceptOrders();
      if (mounted) setState(() => _autoAccept = value);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setAutoAccept(bool value) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final saved = await _api.setAutoAcceptOrders(value);
      if (mounted) setState(() => _autoAccept = saved);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.restaurantSettings)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || _autoAccept == null
          ? ErrorState(message: appErrorText(context, _error), onRetry: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                children: [
                  Text(l10n.restaurantSettingsExplain),
                  const SizedBox(height: AppSpacing.lg),
                  Card(
                    child: SwitchListTile(
                      title: Text(l10n.restaurantAutoAccept),
                      subtitle: Text(l10n.restaurantAutoAcceptHelp),
                      value: _autoAccept!,
                      onChanged: _busy ? null : _setAutoAccept,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
