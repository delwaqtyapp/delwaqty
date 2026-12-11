import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Who is looking at the obligations: the shop that may grant the extra
/// hour, or the captain who may ask for it.
enum RemittanceActor { merchant, driver }

// The copy lives here, in both locales, until it can move into the ARB
// files: app_ar.arb/app_en.arb and the generated localizations are each
// larger than the GitHub API helper's argument limit, so this lane cannot
// upload them whole. The strings are final copy, not placeholders; moving
// them into l10n is a rename, not a rewrite.
String _t(BuildContext context, String ar, String en) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

/// Every refusal code 749's two extension RPCs can return, as a sentence.
/// An unknown code gets the generic line - never a success message.
String remittanceExtensionErrorText(BuildContext context, Object? error) =>
    switch (error) {
      DirectPaymentException(code: 'NO_PENDING_REQUEST') => _t(
        context,
        'مفيش طلب تمديد مستنى على الالتزام ده. بنعرض آخر حالة.',
        'There is no pending extension request on this obligation. Showing the latest state.',
      ),
      DirectPaymentException(code: 'OBLIGATION_OVERDUE') => _t(
        context,
        'الميعاد عدى خلاص، فالتمديد ما ينفعش. سلّم الكاش للمحل فى أسرع وقت.',
        'The deadline has already passed, so an extension is no longer possible. Hand the cash to the shop as soon as possible.',
      ),
      DirectPaymentException(code: 'EXTENSION_ALREADY_REQUESTED_TODAY') => _t(
        context,
        'طلبت تمديد النهاردة خلاص. الطلب مرة واحدة فى اليوم.',
        'You already requested an extension today. One request per day.',
      ),
      DirectPaymentException(code: 'NOT_FOUND') => _t(
        context,
        'الالتزام ده مش موجود أو مش بتاعك. بنعرض آخر حالة.',
        'This obligation was not found or is not yours. Showing the latest state.',
      ),
      DirectPaymentException(code: 'INVALID_STATE') => _t(
        context,
        'الالتزام ده اتقفل أو اتغيّر. بنعرض آخر حالة.',
        'This obligation is closed or already changed. Showing the latest state.',
      ),
      DirectPaymentException(code: 'NOT_A_MERCHANT') => _t(
        context,
        'الموافقة على التمديد من حساب صاحب المحل بس.',
        'Only the shop owner account can grant the extension.',
      ),
      DirectPaymentException(code: 'NOT_A_DRIVER') => _t(
        context,
        'طلب التمديد من حساب الكابتن بس.',
        'Only the captain account can request the extension.',
      ),
      DirectPaymentException(code: 'UNAUTHENTICATED') => _t(
        context,
        'سجّل دخولك تانى وحاول مرة أخرى.',
        'Sign in again and retry.',
      ),
      _ => _t(
        context,
        'حصلت مشكلة وما اتنفذش الطلب. حاول مرة أخرى.',
        'Something went wrong and the request was not carried out. Retry.',
      ),
    };

/// Open cash obligations and the owner's one-hour extension: the captain
/// hands the shop's cash over within two hours, and may ask for one more
/// hour, which only the shop can grant (749). The captain's ask and the
/// shop's grant both live here, on 854's obligation lists, so each side
/// sees the same rows the server sees - amount, deadline, and whether a
/// request is already pending.
///
/// Shows nothing when there are no open obligations, and a retry line when
/// loading failed: a failed read is never drawn as "nothing owed".
class RemittanceObligationsSection extends ConsumerStatefulWidget {
  const RemittanceObligationsSection({
    super.key,
    required this.actor,
    this.merchantId,
  });
  final RemittanceActor actor;

  /// Shop scope on the wallet page. The server already scopes the list to
  /// the caller's shop; this only names which shop the page is showing.
  final String? merchantId;
  @override
  ConsumerState<RemittanceObligationsSection> createState() =>
      RemittanceObligationsSectionState();
}

class RemittanceObligationsSectionState
    extends ConsumerState<RemittanceObligationsSection> {
  List<OpenObligation> _items = const [];
  bool _busy = false, _failed = false, _loaded = false;

  /// Which account the visible rows belong to, and the latest load's
  /// generation - the same guard as the handoffs section: financial rows
  /// for one account must never be shown to another.
  String? _itemsUid;
  int _gen = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Public so a parent page refreshing its own data refreshes these too.
  Future<void> reload() => _load();

  Future<void> _load() async {
    final gen = ++_gen;
    final api = ref.read(directPaymentsApiProvider);
    final uid = api.currentUserId;
    if (uid != _itemsUid && _itemsUid != null && mounted) {
      setState(() {
        _items = const [];
        _itemsUid = null;
        _loaded = false;
      });
    }
    try {
      final items = widget.actor == RemittanceActor.merchant
          ? await api.merchantObligations(merchantId: widget.merchantId)
          : await api.captainObligations();
      if (!mounted || gen != _gen || uid != api.currentUserId) return;
      setState(() {
        _items = items;
        _itemsUid = uid;
        _failed = false;
        _loaded = true;
      });
    } catch (_) {
      if (mounted && gen == _gen) {
        setState(() {
          _failed = true;
          _loaded = true;
        });
      }
    }
  }

  String _dueText(BuildContext context, OpenObligation o) {
    final due = DateFormat('dd/MM HH:mm').format(o.dueAt.toLocal());
    final minutes = o.minutesUntilDue;
    if (o.overdue) {
      return _t(
        context,
        'الميعاد كان $due وعدى',
        'Was due $due and is overdue',
      );
    }
    if (minutes == null) {
      return _t(context, 'التسليم قبل $due', 'Hand over by $due');
    }
    return _t(
      context,
      'التسليم قبل $due · باقى $minutes دقيقة',
      'Hand over by $due · $minutes minutes left',
    );
  }

  Future<void> _act(OpenObligation o) async {
    final l = AppLocalizations.of(context);
    final merchant = widget.actor == RemittanceActor.merchant;
    final detail =
        '${o.orderRef} · ${l.amountWithCurrency(o.amount.toStringAsFixed(2), l.currencySymbol)}';
    final confirmed = await directConfirm(
      context,
      merchant
          ? _t(context, 'الموافقة على تمديد ساعة؟', 'Grant one more hour?')
          : _t(
              context,
              'طلب تمديد ساعة من المحل؟',
              'Ask the shop for one more hour?',
            ),
      merchant
          ? _t(
              context,
              'الكابتن هياخد ساعة زيادة على ميعاد تسليم الكاش. الميعاد الجديد هيظهر هنا بعد الموافقة.',
              'The captain gets one extra hour on the cash handover deadline. The new deadline will show here after you grant it.',
            )
          : _t(
              context,
              'المحل هو اللى يوافق أو لا، والميعاد ما بيتحركش غير بموافقته. الطلب مرة واحدة فى اليوم ولازم قبل ما الميعاد يعدى.',
              'The shop decides, and the deadline does not move without its approval. One request per day, and only before the deadline passes.',
            ),
      detail: detail,
    );
    if (!confirmed || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      final api = ref.read(directPaymentsApiProvider);
      if (merchant) {
        await api.grantRemittanceExtension(o.id);
      } else {
        await api.requestRemittanceExtension(o.id);
      }
      if (mounted) {
        context.showAppSnackBar(
          merchant
              ? _t(
                  context,
                  'اتمددت المهلة ساعة. الميعاد الجديد تحت.',
                  'Extended by one hour. The new deadline is below.',
                )
              : _t(
                  context,
                  'اتبعت الطلب للمحل. الميعاد زى ما هو لحد ما يوافق.',
                  'Request sent to the shop. The deadline stays as it is until it approves.',
                ),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          remittanceExtensionErrorText(context, e),
          isError: true,
        );
        // The obligation may have changed on the other side: show the
        // real state, not the row that was just refused.
        await _load();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final uidNow = ref.read(directPaymentsApiProvider).currentUserId;
    if (_itemsUid != null && uidNow != _itemsUid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
      return const SizedBox.shrink();
    }
    if (_failed) {
      return Card(
        margin: const EdgeInsetsDirectional.only(bottom: AppSpacing.md),
        child: ListTile(
          title: Text(
            _t(
              context,
              'معرفناش نحمّل التزامات تسليم الكاش.',
              'Could not load the cash handover obligations.',
            ),
          ),
          trailing: TextButton(onPressed: _load, child: Text(l.retry)),
        ),
      );
    }
    if (!_loaded || _items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final merchant = widget.actor == RemittanceActor.merchant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          merchant
              ? _t(
                  context,
                  'كاش لسه مع الكابتن',
                  'Cash still with the captain',
                )
              : _t(context, 'كاش لازم تسلّمه للمحل', 'Cash to hand to the shop'),
          textAlign: TextAlign.start,
          style: theme.textTheme.titleSmall?.copyWith(
            fontFamily: theme.textTheme.bodyMedium?.fontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          merchant
              ? _t(
                  context,
                  'الكابتن يسلّم الكاش فى ساعتين. لو طلب ساعة زيادة، الموافقة منك هنا قبل ما الميعاد يعدى.',
                  'The captain hands the cash over within two hours. If he asks for one more hour, you grant it here before the deadline passes.',
                )
              : _t(
                  context,
                  'سلّم كاش المحل فى ساعتين. لو محتاج ساعة زيادة، اطلبها من المحل قبل ما الميعاد يعدى.',
                  'Hand the shop cash over within two hours. If you need one more hour, ask the shop before the deadline passes.',
                ),
          textAlign: TextAlign.start,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: theme.textTheme.bodyMedium?.fontFamily,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        for (final o in _items)
          Card(
            margin: const EdgeInsetsDirectional.only(bottom: AppSpacing.md),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.md),
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (o.orderRef.isNotEmpty)
                    Text(
                      isolateLtr(o.orderRef),
                      style: theme.textTheme.titleMedium,
                    ),
                  if (o.counterpartName.isNotEmpty)
                    Text(
                      merchant
                          ? _t(
                              context,
                              'الكابتن: ${o.counterpartName}',
                              'Captain: ${o.counterpartName}',
                            )
                          : _t(
                              context,
                              'المحل: ${o.counterpartName}',
                              'Shop: ${o.counterpartName}',
                            ),
                    ),
                  Text(
                    isolateLtr(
                      l.amountWithCurrency(
                        o.amount.toStringAsFixed(2),
                        l.currencySymbol,
                      ),
                    ),
                  ),
                  Text(
                    _dueText(context, o),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: o.overdue ? theme.colorScheme.error : null,
                      fontWeight: o.overdue ? FontWeight.w700 : null,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (o.overdue)
                    Text(
                      merchant
                          ? _t(
                              context,
                              'الميعاد عدى، فمفيش تمديد. الكابتن مش هياخد شغل جديد لحد ما يسلّم.',
                              'The deadline passed, so no extension is possible. The captain gets no new work until he hands the cash over.',
                            )
                          : _t(
                              context,
                              'الميعاد عدى، فمفيش تمديد. سلّم الكاش للمحل عشان ترجع تاخد شغل.',
                              'The deadline passed, so no extension is possible. Hand the cash to the shop to take work again.',
                            ),
                    )
                  else if (merchant && !o.extensionPending)
                    Text(
                      _t(
                        context,
                        'الكابتن ما طلبش تمديد على الالتزام ده.',
                        'The captain has not requested an extension on this obligation.',
                      ),
                    )
                  else if (!merchant && o.extensionPending)
                    Text(
                      _t(
                        context,
                        'طلبت التمديد ومستنى موافقة المحل. الميعاد زى ما هو لحد ما يوافق.',
                        'Extension requested; waiting for the shop. The deadline stays as it is until it approves.',
                      ),
                    )
                  else ...[
                    if (merchant)
                      Text(
                        _t(
                          context,
                          'الكابتن طلب ساعة زيادة على الميعاد ده.',
                          'The captain asked for one more hour on this deadline.',
                        ),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(AppSpacing.d48),
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: AppSpacing.lg,
                          vertical: AppSpacing.md,
                        ),
                        textStyle: TextStyle(
                          fontFamily: theme.textTheme.bodyMedium?.fontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _busy ? null : () => _act(o),
                      child: Text(
                        merchant
                            ? _t(
                                context,
                                'الموافقة على تمديد ساعة',
                                'Grant one more hour',
                              )
                            : _t(
                                context,
                                'طلب تمديد ساعة من المحل',
                                'Ask the shop for one more hour',
                              ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }
}
