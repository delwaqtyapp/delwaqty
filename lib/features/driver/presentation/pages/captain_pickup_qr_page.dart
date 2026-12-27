import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

typedef CreateCaptainPickupToken = Future<Object?> Function(String rideId);

final createCaptainPickupTokenProvider = Provider<CreateCaptainPickupToken>((
  ref,
) {
  final client = ref.watch(supabaseClientProvider);
  return (rideId) async => await client.rpc(
    'captain_create_pickup_token',
    params: {'p_ride_id': rideId},
  );
});

/// Captain side of the till pickup (1375): the captain shows a short-lived
/// single-use QR, the shop cashier scans it, and the server starts the
/// delivery. Calls captain_create_pickup_token (token valid 5 minutes,
/// bound to this ride and captain; a new token revokes the old one).
///
/// The QR is made as soon as the page opens. While it is shown the page
/// reads the ride every [pollInterval]; once the cashier's scan has moved it
/// to inTrip the page closes with true, so the caller can say so.
class CaptainPickupQrPage extends ConsumerStatefulWidget {
  const CaptainPickupQrPage({super.key, required this.rideId});

  /// How long a pickup token lives on the server (1375).
  static const tokenLifetime = Duration(minutes: 5);

  /// How often the page checks whether the cashier has scanned.
  static const pollInterval = Duration(seconds: 3);

  /// Reads of the ride after the QR expires, [pollInterval] apart: a scan
  /// in the last seconds can land after the last check, and one of those
  /// reads can fail, so the page looks a few more times before it stops.
  static const finalChecks = 3;

  final String rideId;

  @override
  ConsumerState<CaptainPickupQrPage> createState() =>
      _CaptainPickupQrPageState();
}

class _CaptainPickupQrPageState extends ConsumerState<CaptainPickupQrPage> {
  bool _busy = false;
  String? _token;
  String? _error;
  bool _retryable = false;
  bool _expired = false;
  DateTime? _deadline;
  Duration _remaining = Duration.zero;
  bool _checking = false;
  bool _closed = false;
  Timer? _tickTimer;
  Timer? _pollTimer;
  int _finalChecksLeft = 0;

  @override
  void initState() {
    super.initState();
    // The captain opened this page to show a QR: make it straight away.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_create());
    });
  }

  @override
  void dispose() {
    _stopTimers();
    super.dispose();
  }

  void _stopTimers() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _create() async {
    if (_busy) return;
    _stopTimers();
    setState(() {
      _busy = true;
      _error = null;
      _retryable = false;
      _token = null;
      _expired = false;
      _deadline = null;
    });
    try {
      final res = await ref.read(createCaptainPickupTokenProvider)(
        widget.rideId,
      );
      if (!mounted) return;
      final map = res is Map ? Map<String, dynamic>.from(res) : const {};
      if (map['ok'] == true && map['token'] is String) {
        final now = DateTime.now();
        final remaining = pickupQrRemaining(map['expires_at'], now);
        setState(() {
          _token = map['token'] as String;
          _remaining = remaining;
          _deadline = now.add(remaining);
        });
        _tickTimer = Timer.periodic(const Duration(seconds: 1), _tick);
        _pollTimer = Timer.periodic(CaptainPickupQrPage.pollInterval, _poll);
      } else {
        final l10n = AppLocalizations.of(context);
        setState(() {
          _error = pickupQrErrorText(l10n, map['code']);
          _retryable = false;
        });
        // The ride has no pickup to hand over any more: a scan may already
        // have started it, so look once before leaving the refusal up.
        if (map['code'] == 'NO_ACTIVE_RIDE') unawaited(_checkStarted());
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = appErrorText(context, error);
        _retryable = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// One second of the countdown. The shorter of the ticks counted and the
  /// phone's clock wins: ticks stop while the phone sleeps, the clock does not.
  void _tick(Timer _) {
    final deadline = _deadline;
    if (!mounted || deadline == null) return;
    final byTicks = _remaining - const Duration(seconds: 1);
    final byClock = deadline.difference(DateTime.now());
    final remaining = byClock < byTicks ? byClock : byTicks;
    if (remaining > Duration.zero) {
      setState(() => _remaining = remaining);
      return;
    }
    _stopTimers();
    setState(() {
      _token = null;
      _deadline = null;
      _remaining = Duration.zero;
      _expired = true;
    });
    // A scan in the last seconds may have landed after the last check.
    unawaited(_checkStarted());
    _finalChecksLeft = CaptainPickupQrPage.finalChecks;
    _pollTimer = Timer.periodic(CaptainPickupQrPage.pollInterval, _finalPoll);
  }

  void _poll(Timer _) => unawaited(_checkStarted());

  void _finalPoll(Timer timer) {
    if (_finalChecksLeft <= 0) {
      timer.cancel();
      if (identical(_pollTimer, timer)) _pollTimer = null;
      return;
    }
    // A read still in flight would make this one a no-op; keep the check
    // for a later tick so every counted check is a real read.
    if (_checking) return;
    _finalChecksLeft--;
    unawaited(_checkStarted());
  }

  Future<void> _checkStarted() async {
    if (!mounted || _checking || _closed) return;
    _checking = true;
    try {
      final order = await ref
          .read(deliveryRepositoryProvider)
          .getDeliveryOrderById(widget.rideId);
      if (!mounted) return;
      if (_closed || order?.status != 'inTrip') return;
      // The captain may already be backing out; popping then would close
      // the delivery page underneath instead of this one.
      if (ModalRoute.isCurrentOf(context) != true) return;
      _closed = true;
      _stopTimers();
      Navigator.of(context).pop(true);
    } catch (_) {
      // A missed check is nothing the captain can act on; the next one runs
      // in a few seconds.
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.pickupQrTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.d16),
        children: [
          Text(l10n.pickupQrHint),
          const SizedBox(height: AppSpacing.d16),
          FilledButton(
            onPressed: _busy ? null : _create,
            child: Text(l10n.pickupQrCreate),
          ),
          if (_busy) ...[
            const SizedBox(height: AppSpacing.d16),
            const Center(child: CircularProgressIndicator()),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.d16),
            Text(_error!, textAlign: TextAlign.center),
            if (_retryable) ...[
              const SizedBox(height: AppSpacing.d12),
              FilledButton.tonalIcon(
                onPressed: _busy ? null : _create,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(l10n.retry),
              ),
            ],
          ],
          if (_expired && !_busy) ...[
            const SizedBox(height: AppSpacing.d16),
            Text(l10n.pickupQrExpired, textAlign: TextAlign.center),
          ],
          if (_token != null) ...[
            const SizedBox(height: AppSpacing.d24),
            Center(
              child: QrImageView(
                data: _token!,
                size: 220,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: AppSpacing.d12),
            Text(
              l10n.pickupQrExpiresIn(formatPickupQrCountdown(_remaining)),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.d8),
            Text(l10n.pickupQrValidHint, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.d8),
            SelectableText(_token!, textAlign: TextAlign.center),
          ],
        ],
      ),
    );
  }
}

/// Human text for every refusal code captain_create_pickup_token returns
/// (1375), so the captain never sees a raw code at the shop counter.
String pickupQrErrorText(AppLocalizations l10n, Object? code) {
  return switch (code) {
    'ORDER_NOT_READY' => l10n.pickupQrNotReady,
    'NOT_YOUR_ORDER' => l10n.pickupQrNotYours,
    'NO_ACTIVE_RIDE' => l10n.pickupQrNoRide,
    'CAPTAIN_NOT_OPERATIONAL' => l10n.pickupQrSuspended,
    'ORDER_NOT_FOUND' => l10n.pickupQrOrderNotFound,
    'UNAUTHENTICATED' => l10n.errorUnauthenticated,
    'NOT_A_DRIVER' => l10n.remittanceNotDriver,
    _ => l10n.error,
  };
}

/// How long a new token has left, by the phone's clock. The server stamps
/// expires_at with its own clock; on a phone whose clock is off by more than
/// the token's life that would be a nonsense countdown, so anything outside
/// (0, tokenLifetime] falls back to the full lifetime from now.
Duration pickupQrRemaining(Object? expiresAt, DateTime now) {
  final parsed = expiresAt is String ? DateTime.tryParse(expiresAt) : null;
  if (parsed == null) return CaptainPickupQrPage.tokenLifetime;
  final left = parsed.difference(now);
  if (left <= Duration.zero || left > CaptainPickupQrPage.tokenLifetime) {
    return CaptainPickupQrPage.tokenLifetime;
  }
  return left;
}

/// minutes:seconds, rounded up so the countdown never reads 0:00 while the
/// QR is still on screen.
String formatPickupQrCountdown(Duration remaining) {
  if (remaining.isNegative) return '0:00';
  final seconds = (remaining.inMilliseconds + 999) ~/ 1000;
  final minutes = seconds ~/ 60;
  final rest = (seconds % 60).toString().padLeft(2, '0');
  return '$minutes:$rest';
}
