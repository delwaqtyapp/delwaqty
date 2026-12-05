import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/platform_features/data/platform_features_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// صلاحيات تشغيل المنصة: one row per switchable platform feature.
///
/// The rows come from the server (`platform_features`), so the next switch is
/// one INSERT there and appears here with no change to this page.
class PlatformSwitchesPage extends ConsumerStatefulWidget {
  const PlatformSwitchesPage({super.key});

  @override
  ConsumerState<PlatformSwitchesPage> createState() =>
      _PlatformSwitchesPageState();
}

class _PlatformSwitchesPageState extends ConsumerState<PlatformSwitchesPage> {
  String? _busyKey;

  static String _money(Object? v) => ((v as num?) ?? 0).toStringAsFixed(2);

  Future<String?> _askReason(PlatformFeature f, bool turnOn) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          turnOn
              ? AppLocalizations.of(context)
                    .pswitchTurnOnQuestion((f.title).toString())
              : AppLocalizations.of(context)
                    .pswitchStopQuestion((f.title).toString()),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(turnOn ? f.onEffect : f.offEffect),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context).pswitchReasonRequired,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(AppLocalizations.of(context).insCancel),
          ),
          FilledButton(
            onPressed: () {
              final reason = controller.text.trim();
              if (reason.length < 3) return;
              Navigator.of(ctx).pop(reason);
            },
            child: Text(
              turnOn
                  ? AppLocalizations.of(context).pswitchTurnOnAction
                  : AppLocalizations.of(context).pswitchStopAction,
            ),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmHoldings(
    PlatformFeature f,
    Map<String, dynamic> h,
  ) async {
    final captains = (h['captains'] as num?)?.toInt() ?? 0;
    final merchants = (h['merchants'] as num?)?.toInt() ?? 0;
    final lines = <String>[
      if (captains > 0)
        AppLocalizations.of(context).pswitchCaptainsHoldEgp(
          (captains).toString(),
          (_money(h['captains_total'])).toString(),
        ),
      if (merchants > 0)
        AppLocalizations.of(context).pswitchMerchantsHoldEgp(
          (merchants).toString(),
          (_money(h['merchants_total'])).toString(),
        ),
    ];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          AppLocalizations.of(context).pswitchPeopleStillHoldMoneyInside,
        ),
        content: Text(
          AppLocalizations.of(context)
              .pswitchIfYouStopItTheir((lines.join('\n')).toString()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(AppLocalizations.of(context).pswitchNoKeepItRunning),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              AppLocalizations.of(context)
                  .pswitchStopNamed((f.title).toString()),
            ),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _toggle(PlatformFeature f, bool turnOn) async {
    final reason = await _askReason(f, turnOn);
    if (reason == null || !mounted) return;
    final repo = ref.read(platformFeaturesRepositoryProvider);
    setState(() => _busyKey = f.key);
    try {
      try {
        await repo.set(f.key, turnOn, reason: reason);
      } on FeatureHoldingsConfirmation catch (c) {
        if (!mounted) return;
        if (!await _confirmHoldings(f, c.holdings)) return;
        await repo.set(f.key, turnOn, reason: reason, confirmHoldings: true);
      }
      ref.invalidate(platformFeaturesProvider);
      if (mounted) {
        context.showAppSnackBar(
          turnOn
              ? AppLocalizations.of(context)
                    .pswitchTurnedOnDone((f.title).toString())
              : AppLocalizations.of(context)
                    .pswitchStoppedDone((f.title).toString()),
        );
      }
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          AppLocalizations.of(context).pswitchNothingChangedTryAgain,
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busyKey = null);
    }
  }

  String _lastChange(Map<String, dynamic> c) {
    final at = DateTime.tryParse(c['at'] as String? ?? '')?.toLocal();
    final who = c['actor'] as String? ?? '';
    final when = at == null
        ? ''
        : '${at.day.toString().padLeft(2, '0')}/'
              '${at.month.toString().padLeft(2, '0')}/${at.year} '
              '${at.hour.toString().padLeft(2, '0')}:'
              '${at.minute.toString().padLeft(2, '0')}';
    return AppLocalizations.of(context)
        .pswitchLastChange((who).toString(), (when).toString());
  }

  @override
  Widget build(BuildContext context) {
    final features = ref.watch(platformFeaturesProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).pswitchPlatformSwitches),
        actions: [
          IconButton(
            tooltip: AppLocalizations.of(context).pswitchRefresh,
            onPressed: () => ref.invalidate(platformFeaturesProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: features.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(AppLocalizations.of(context).pswitchCouldNotLoadTheSwitches),
              TextButton(
                onPressed: () => ref.invalidate(platformFeaturesProvider),
                child: Text(AppLocalizations.of(context).insTryAgain),
              ),
            ],
          ),
        ),
        data: (rows) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(platformFeaturesProvider),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final f in rows)
                Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                f.title,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            if (_busyKey == f.key)
                              const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            else
                              Switch(
                                key: ValueKey('switch-${f.key}'),
                                value: f.enabled,
                                onChanged: _busyKey != null
                                    ? null
                                    : (v) => _toggle(f, v),
                              ),
                          ],
                        ),
                        Text(
                          f.enabled
                              ? AppLocalizations.of(context).pswitchOn
                              : AppLocalizations.of(context).pswitchStopped,
                        ),
                        const SizedBox(height: 8),
                        Text(f.summary),
                        const SizedBox(height: 8),
                        Text(
                          AppLocalizations.of(context)
                              .pswitchWhenOn((f.onEffect).toString()),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          AppLocalizations.of(context)
                              .pswitchWhenStopped((f.offEffect).toString()),
                        ),
                        if (f.holdings != null &&
                            ((f.holdings!['accounts'] as num?) ?? 0) > 0) ...[
                          const SizedBox(height: 8),
                          Text(
                            AppLocalizations.of(context)
                                .pswitchMoneyHeldRightNowEgp(
                                  (_money(f.holdings!['total'])).toString(),
                                  ((f.holdings!['accounts'] as num).toInt())
                                      .toString(),
                                ),
                          ),
                        ],
                        if (f.lastChange != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _lastChange(f.lastChange!),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
