import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/features/admin/radar/data/radar_api.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';

/// Owner-only: thresholds and the class / suggested action of each signal.
class RadarRulesPage extends ConsumerWidget {
  const RadarRulesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final rules = ref.watch(radarRulesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.problemRadarRules)),
      body: rules.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => AdminErrorState(
          message: appErrorText(context, e),
          onRetry: () => ref.invalidate(radarRulesProvider),
        ),
        data: (list) => ListView.separated(
          padding: const EdgeInsetsDirectional.all(AppSpacing.d16),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.d8),
          itemBuilder: (_, i) => _RuleTile(item: list[i]),
        ),
      ),
    );
  }
}

String _fmt(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

class _RuleTile extends ConsumerWidget {
  const _RuleTile({required this.item});
  final RadarRuleItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return PremiumCard(
      padding: const EdgeInsetsDirectional.all(AppSpacing.d16),
      onTap: () async {
        final saved = await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => _RuleSheet(item: item),
        );
        if (saved == true) ref.invalidate(radarRulesProvider);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            radarSignalName(l10n, item.key),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.d4),
          Text(
            '${l10n.problemRadarThresholdAmber} ${_fmt(item.amber)}'
            '  ·  ${l10n.problemRadarThresholdRed} ${_fmt(item.red)}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.d8),
          RadarPill(
            label: radarClassLabel(l10n, item.radarClass),
            color: theme.colorScheme.primary,
          ),
        ],
      ),
    );
  }
}

class _RuleSheet extends ConsumerStatefulWidget {
  const _RuleSheet({required this.item});
  final RadarRuleItem item;

  @override
  ConsumerState<_RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends ConsumerState<_RuleSheet> {
  late final TextEditingController _amber = TextEditingController(
    text: _fmt(widget.item.amber),
  );
  late final TextEditingController _red = TextEditingController(
    text: _fmt(widget.item.red),
  );
  late final TextEditingController _en = TextEditingController(
    text: widget.item.actionEn,
  );
  late final TextEditingController _ar = TextEditingController(
    text: widget.item.actionAr,
  );
  late RadarClass _class = widget.item.radarClass;
  late bool _enabled = widget.item.thresholdEnabled && widget.item.ruleEnabled;
  bool _busy = false;

  @override
  void dispose() {
    _amber.dispose();
    _red.dispose();
    _en.dispose();
    _ar.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final amber = num.tryParse(_amber.text.trim());
    final red = num.tryParse(_red.text.trim());
    if (amber == null || red == null || amber < 0 || red < amber) {
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.problemRadarInvalidThreshold)),
      );
      return;
    }
    final en = _en.text.trim();
    final ar = _ar.text.trim();
    if (en.isEmpty || ar.isEmpty) return;
    setState(() => _busy = true);
    try {
      final api = ref.read(radarApiProvider);
      await api.setThreshold(widget.item.key, amber, red, _enabled);
      await api.setRule(widget.item.key, _class, en, ar, _enabled);
      ref.invalidate(radarOverviewProvider);
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.problemRadarSaved)),
      );
      nav.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(appErrorText(context, e))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.d16,
          0,
          AppSpacing.d16,
          AppSpacing.d24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              radarSignalName(l10n, widget.item.key),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpacing.d12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _amber,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: l10n.problemRadarThresholdAmber,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.d12),
                Expanded(
                  child: TextField(
                    controller: _red,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: l10n.problemRadarThresholdRed,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.d12),
            Text(l10n.problemRadarClassLabel),
            const SizedBox(height: AppSpacing.d8),
            Wrap(
              spacing: AppSpacing.d8,
              runSpacing: AppSpacing.d8,
              children: [
                for (final c in RadarClass.values)
                  ChoiceChip(
                    label: Text(radarClassLabel(l10n, c)),
                    selected: _class == c,
                    onSelected: (_) => setState(() => _class = c),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.d12),
            TextField(
              controller: _en,
              maxLength: 300,
              maxLines: null,
              decoration: InputDecoration(labelText: l10n.problemRadarActionEn),
            ),
            TextField(
              controller: _ar,
              maxLength: 300,
              maxLines: null,
              decoration: InputDecoration(labelText: l10n.problemRadarActionAr),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.problemRadarRuleEnabled),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            const SizedBox(height: AppSpacing.d8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _save,
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.save),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
