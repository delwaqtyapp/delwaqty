import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Captain side of the till pickup (1375): the captain shows a short-lived
/// single-use QR, the shop cashier scans it, and the server starts the
/// delivery. Calls captain_create_pickup_token (token valid 5 minutes,
/// bound to this ride and captain).
class CaptainPickupQrPage extends ConsumerStatefulWidget {
  const CaptainPickupQrPage({super.key, required this.rideId});

  final String rideId;

  @override
  ConsumerState<CaptainPickupQrPage> createState() =>
      _CaptainPickupQrPageState();
}

class _CaptainPickupQrPageState extends ConsumerState<CaptainPickupQrPage> {
  bool _busy = false;
  String? _token;
  String? _error;

  Future<void> _create() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _token = null;
    });
    try {
      final res = await ref
          .read(supabaseClientProvider)
          .rpc(
            'captain_create_pickup_token',
            params: {'p_ride_id': widget.rideId},
          );
      if (!mounted) return;
      final map = res is Map ? Map<String, dynamic>.from(res) : const {};
      setState(() {
        if (map['ok'] == true && map['token'] is String) {
          _token = map['token'] as String;
        } else {
          _error = switch (map['code']) {
            'ORDER_NOT_READY' => AppLocalizations.of(context).pickupQrNotReady,
            'NOT_YOUR_ORDER' => AppLocalizations.of(context).pickupQrNotYours,
            'NO_ACTIVE_RIDE' => AppLocalizations.of(context).pickupQrNoRide,
            'CAPTAIN_NOT_OPERATIONAL' => AppLocalizations.of(
              context,
            ).pickupQrSuspended,
            _ => AppLocalizations.of(context).error,
          };
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = AppLocalizations.of(context).error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.pickupQrTitle)),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.d16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
              Text(l10n.pickupQrValidHint, textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.d8),
              SelectableText(_token!, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}
