import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/platform_features/data/platform_features_repository.dart';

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
        title: Text(turnOn ? 'تشغيل ${f.title}؟' : 'إيقاف ${f.title}؟'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(turnOn ? f.onEffect : f.offEffect),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'السبب (مطلوب)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final reason = controller.text.trim();
              if (reason.length < 3) return;
              Navigator.of(ctx).pop(reason);
            },
            child: Text(turnOn ? 'شغّل' : 'أوقف'),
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
        '$captains كابتن عندهم ${_money(h['captains_total'])} جنيه',
      if (merchants > 0)
        '$merchants تاجر عندهم ${_money(h['merchants_total'])} جنيه',
    ];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('فيه فلوس عند ناس جوه الخدمة دي'),
        content: Text(
          '${lines.join('\n')}\n\n'
          'لو وقفتها: محفظتهم تختفي من عندهم ومفيش شحن ولا تغطية جديدة. '
          'فلوسهم متتلمسش، وكل واحد منهم لسه يقدر يفتح محفظته ويطلب تسوية '
          'ويسحب رصيده.\n\n'
          'تكمّل الإيقاف؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('لا، سيبها شغالة'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('أوقف ${f.title}'),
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
          turnOn ? 'اتشغّلت ${f.title}' : 'اتوقفت ${f.title}',
        );
      }
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar('ماتغيّرتش. جرب تاني.', isError: true);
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
    return 'آخر تغيير: $who، $when';
  }

  @override
  Widget build(BuildContext context) {
    final features = ref.watch(platformFeaturesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('صلاحيات تشغيل المنصة'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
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
              const Text('مقدرناش نحمّل الصلاحيات'),
              TextButton(
                onPressed: () => ref.invalidate(platformFeaturesProvider),
                child: const Text('حاول تاني'),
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
                        Text(f.enabled ? 'شغّال' : 'واقف'),
                        const SizedBox(height: 8),
                        Text(f.summary),
                        const SizedBox(height: 8),
                        Text('لو شغّال: ${f.onEffect}'),
                        const SizedBox(height: 4),
                        Text('لو واقف: ${f.offEffect}'),
                        if (f.holdings != null &&
                            ((f.holdings!['accounts'] as num?) ?? 0) > 0) ...[
                          const SizedBox(height: 8),
                          Text(
                            'فلوس عند الناس دلوقتي: '
                            '${_money(f.holdings!['total'])} جنيه '
                            'في ${(f.holdings!['accounts'] as num).toInt()} حساب',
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
