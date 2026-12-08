import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/features/_shared/order_payments/customer_order_payments_card.dart'
    show parseOrderAmount;
import 'package:delwaqty/l10n/app_localizations.dart';

enum DirectActor { customer, merchant, driver }

/// A server-authorized order context. It never starts the older transfer flow.
class DirectOrderCard extends ConsumerStatefulWidget {
  const DirectOrderCard({
    super.key,
    required this.orderId,
    required this.actor,
    this.revision,
  });
  final String orderId;
  final DirectActor actor;
  final Object? revision;
  @override
  ConsumerState<DirectOrderCard> createState() => _DirectOrderCardState();
}

class _DirectOrderCardState extends ConsumerState<DirectOrderCard> {
  Map<String, dynamic>? _data, _payee;
  Object? _error;
  bool _loading = true, _busy = false;
  Timer? _timer;
  Duration _offset = Duration.zero;
  int _generation = 0;
  DirectPaymentsApi get _api => ref.read(directPaymentsApiProvider);
  @override
  void initState() {
    super.initState();
    _load();
    // Local countdown only. Network refresh remains explicit.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _data != null) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant DirectOrderCard old) {
    super.didUpdateWidget(old);
    if (old.orderId != widget.orderId ||
        old.actor != widget.actor ||
        old.revision != widget.revision) {
      _data = null;
      _payee = null;
      _load();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _payee = null;
    super.dispose();
  }

  Future<void> _load() async {
    final id = widget.orderId;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _payee = null;
    });
    try {
      final data = await _api.getOrder(id);
      Map<String, dynamic>? payee;
      if (widget.actor == DirectActor.customer &&
          data['direct'] == true &&
          ['awaiting_payment', 'paid_marked'].contains(data['state'])) {
        payee = await _api.payee(id);
      }
      if (mounted && id == widget.orderId && generation == _generation)
        setState(() {
          _data = data;
          _payee = payee;
          final now = DateTime.tryParse(data['server_now'] as String? ?? '');
          _offset = now?.difference(DateTime.now().toUtc()) ?? Duration.zero;
        });
    } catch (e) {
      if (mounted && id == widget.orderId && generation == _generation)
        setState(() {
          _error = e;
          _data = null;
        });
    } finally {
      if (mounted && id == widget.orderId && generation == _generation)
        setState(() => _loading = false);
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          directErrorText(AppLocalizations.of(context), e),
          isError: true,
        );
        await _load();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmed(
    String title,
    String message,
    Future<void> Function() action,
  ) async {
    final id = widget.orderId;
    if (!_busy &&
        await directConfirm(context, title, message) &&
        mounted &&
        id == widget.orderId) {
      await _act(action);
    }
  }

  Future<void> _propose() async {
    final id = widget.orderId;
    final fee = await showDialog<num>(
      context: context,
      builder: (_) => const _FeeDialog(),
    );
    if (fee != null && mounted && id == widget.orderId) {
      await _act(() => _api.proposeFee(id, fee));
    }
  }

  String _money(AppLocalizations l, Object? amount) => amount is num
      ? isolateLtr(l.amountWithCurrency(formatMoney(amount), l.currencySymbol))
      : l.directUnknown;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context), data = _data;
    final content = <Widget>[];
    if (_loading) {
      content.add(const LinearProgressIndicator());
    } else if (_error != null || data == null) {
      content.add(Text(directErrorText(l, _error)));
    } else if (data['direct'] != true) {
      final methods = (data['methods'] as List?) ?? [];
      if (widget.actor != DirectActor.customer || methods.isEmpty)
        return const SizedBox.shrink();
      content.add(Text(l.directCustomerExplain));
      for (final raw in methods) {
        final m = DirectMethod.fromJson(Map<String, dynamic>.from(raw as Map));
        content.add(
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => _act(() => _api.start(widget.orderId, m.id)),
            child: Text('${directKind(l, m.kind)} · ${isolateLtr(m.masked)}'),
          ),
        );
      }
    } else {
      final state = data['state'] as String?;
      final quote = data['open_quote'] is Map
          ? Map<String, dynamic>.from(data['open_quote'] as Map)
          : null;
      final expiry = DateTime.tryParse(quote?['expires_at'] as String? ?? '');
      final now = DateTime.now().toUtc().add(_offset);
      final expired = expiry == null || !expiry.isAfter(now);
      final canAct = !_busy && !_loading;
      final quoteId = data['quote_id'] as String?;
      final quoteFee = quote?['fee'];
      final total = data['quote_total'];
      final safeQuote = quoteId != null && quoteFee is num;
      Future<void> respond(bool accept) => _api.respondQuote(
        widget.orderId,
        actor: widget.actor.name,
        accept: accept,
        quoteId: quoteId!,
        fee: quoteFee as num,
        total: total as num?,
      );
      if (state == 'awaiting_quote') {
        content.add(
          Text(
            quote == null
                ? l.directAwaitQuote
                : quote['status'] == 'proposed'
                ? (widget.actor == DirectActor.driver
                      ? l.directDriverOffer
                      : l.directAwaitDriver)
                : l.directAcceptTotal,
          ),
        );
        if (quote != null) {
          content.add(
            Text(
              '${l.directFee}: ${_money(l, quote['fee'])}',
              style: AppTextStyles.price,
            ),
          );
          if (expiry != null) {
            final remaining = expiry.difference(now);
            final seconds = remaining.isNegative ? 0 : remaining.inSeconds;
            content.add(
              Text(
                expired
                    ? l.directTimeExpired
                    : l.directExpiresIn(
                        isolateLtr(
                          '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
                        ),
                      ),
              ),
            );
          }
        }
        if (widget.actor == DirectActor.merchant)
          content.add(
            OutlinedButton(
              onPressed: canAct ? _propose : null,
              child: Text(
                l.directPropose,
                style: TextStyle(
                  fontFamily: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.fontFamily,
                ),
              ),
            ),
          );
        if (widget.actor == DirectActor.driver &&
            quote?['status'] == 'proposed') {
          content.add(Text(l.directDriverHelp));
          content.add(
            FilledButton(
              onPressed: canAct && !expired && safeQuote
                  ? () => _confirmed(
                      l.directAcceptFee,
                      '${l.directFee}: ${_money(l, quoteFee)}\n${l.directDriverHelp}',
                      () => respond(true),
                    )
                  : null,
              child: Text(
                l.directAcceptFee,
                style: TextStyle(
                  fontFamily: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.fontFamily,
                ),
              ),
            ),
          );
          content.add(
            TextButton(
              onPressed: canAct && !expired && safeQuote
                  ? () => _act(() => respond(false))
                  : null,
              child: Text(
                l.directDecline,
                style: TextStyle(
                  fontFamily: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.fontFamily,
                ),
              ),
            ),
          );
        }
        if (widget.actor == DirectActor.customer &&
            quote?['status'] == 'driver_accepted') {
          content.add(
            Text(
              '${l.total}: ${_money(l, data['quote_total'])}',
              style: AppTextStyles.price,
            ),
          );
          content.add(
            FilledButton(
              onPressed:
                  canAct && !expired && safeQuote && data['quote_total'] is num
                  ? () => _confirmed(
                      l.directAcceptTotal,
                      '${l.directFee}: ${_money(l, quoteFee)}\n${l.total}: ${_money(l, total)}\n${l.directAcceptHelp}',
                      () async {
                        await respond(true);
                      },
                    )
                  : null,
              child: Text(
                l.directAcceptTotal,
                style: TextStyle(
                  fontFamily: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.fontFamily,
                ),
              ),
            ),
          );
          content.add(
            TextButton(
              onPressed: canAct && !expired && safeQuote
                  ? () => _act(() async {
                      await respond(false);
                    })
                  : null,
              child: Text(
                l.directDecline,
                style: TextStyle(
                  fontFamily: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.fontFamily,
                ),
              ),
            ),
          );
        }
      } else if (state == 'awaiting_payment' || state == 'paid_marked') {
        content.add(
          Text(state == 'awaiting_payment' ? l.directPay : l.directPaidMarked),
        );
        if (widget.actor != DirectActor.customer &&
            data['agreed_total'] is num) {
          content.add(
            Text(
              '${l.total}: ${_money(l, data['agreed_total'])}',
              style: AppTextStyles.price,
            ),
          );
        }
        if (widget.actor == DirectActor.customer && _payee != null) {
          final p = _payee!;
          content.add(Text(directKind(l, p['kind'] as String)));
          content.add(
            SelectableText(
              isolateLtr(p['payee'] as String),
              textDirection: TextDirection.ltr,
            ),
          );
          content.add(
            Text(
              '${l.total}: ${_money(l, p['total'])}',
              style: AppTextStyles.price,
            ),
          );
          content.add(Text('${l.directFee}: ${_money(l, p['delivery_fee'])}'));
          if (state == 'awaiting_payment')
            content.add(
              FilledButton(
                onPressed: canAct
                    ? () => _confirmed(
                        l.directMarkPaid,
                        '${l.total}: ${_money(l, _payee?["total"])}\n${l.directMarkPaidHelp}',
                        () => _api.markPaid(widget.orderId),
                      )
                    : null,
                child: Text(
                  l.directMarkPaid,
                  style: TextStyle(
                    fontFamily: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.fontFamily,
                  ),
                ),
              ),
            );
        }
        if (state == 'paid_marked' && data['confirm_deadline'] != null) {
          final deadline = DateTime.parse(data['confirm_deadline'] as String);
          final remaining = deadline.difference(now);
          content.add(
            Text(
              remaining.isNegative
                  ? l.directTimeExpired
                  : l.directDeadlineIn(
                      isolateLtr(
                        '${remaining.inHours}:${(remaining.inMinutes % 60).toString().padLeft(2, "0")}',
                      ),
                    ),
            ),
          );
        }
        if (widget.actor == DirectActor.merchant && state == 'paid_marked') {
          content.add(
            FilledButton(
              onPressed: canAct
                  ? () => _confirmed(
                      l.directReceived,
                      '${l.total}: ${_money(l, data["agreed_total"])}\n${l.directReceivedHelp}',
                      () => _api.confirmReceived(widget.orderId),
                    )
                  : null,
              child: Text(
                l.directReceived,
                style: TextStyle(
                  fontFamily: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.fontFamily,
                ),
              ),
            ),
          );
          content.add(
            OutlinedButton(
              onPressed: canAct
                  ? () => _confirmed(
                      l.directNotReceived,
                      l.directNotReceivedHelp,
                      () => _api.reportNotReceived(widget.orderId),
                    )
                  : null,
              child: Text(
                l.directNotReceived,
                style: TextStyle(
                  fontFamily: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.fontFamily,
                ),
              ),
            ),
          );
        }
      } else {
        content.add(
          Text(switch (state) {
            'confirmed' => l.directConfirmed,
            'disputed' => l.directDisputed,
            'closed_unpaid' => l.directClosed,
            'cancelled' =>
              data['refund_by_merchant'] == true
                  ? l.directCancelledPaid
                  : l.directCancelled,
            _ => l.directUnknown,
          }),
        );
      }
    }
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.directTitle, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            for (var i = 0; i < content.length; i++) ...[
              if (i > 0)
                SizedBox(
                  height: content[i] is ButtonStyleButton
                      ? AppSpacing.md
                      : AppSpacing.sm,
                ),
              content[i],
            ],
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: IconButton(
                onPressed: _busy || _loading ? null : _load,
                tooltip: l.refresh,
                icon: const Icon(Icons.refresh),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeeDialog extends StatefulWidget {
  const _FeeDialog();
  @override
  State<_FeeDialog> createState() => _FeeDialogState();
}

class _FeeDialogState extends State<_FeeDialog> {
  final _controller = TextEditingController();
  final _key = GlobalKey<FormState>();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.directPropose),
      content: Form(
        key: _key,
        child: TextFormField(
          controller: _controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: l.directFee),
          validator: (v) {
            final n = parseOrderAmount(v ?? '');
            return n == null ||
                    !n.isFinite ||
                    n < 0 ||
                    ((n * 100).roundToDouble() - n * 100).abs() > 0.000001
                ? l.directFeeInvalid
                : null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            l.cancel,
            style: TextStyle(
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            ),
          ),
        ),
        FilledButton(
          onPressed: () {
            if (_key.currentState!.validate())
              Navigator.pop(context, parseOrderAmount(_controller.text));
          },
          child: Text(
            l.directPropose,
            style: TextStyle(
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            ),
          ),
        ),
      ],
    );
  }
}
