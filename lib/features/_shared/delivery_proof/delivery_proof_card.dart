import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import 'delivery_proof_api.dart';

class DeliveryProofCard extends ConsumerStatefulWidget {
  const DeliveryProofCard({
    super.key,
    required this.rideId,
    this.admin = false,
  });
  final String rideId;
  final bool admin;
  @override
  ConsumerState<DeliveryProofCard> createState() => _DeliveryProofCardState();
}

class _DeliveryProofCardState extends ConsumerState<DeliveryProofCard> {
  late Future<DeliveryProof> _future;
  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant DeliveryProofCard old) {
    super.didUpdateWidget(old);
    if (old.rideId != widget.rideId || old.admin != widget.admin) _reload();
  }

  void _reload() {
    _future = ref
        .read(deliveryProofApiProvider)
        .read(widget.rideId, admin: widget.admin);
  }

  Future<void> _photo(String path) async {
    final api = ref.read(deliveryProofApiProvider);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(ctx).podTitle),
        content: FutureBuilder<String>(
          future: api.photoUrl(path),
          builder: (context, s) {
            final l = AppLocalizations.of(context);
            if (s.hasError) return Text(l.podPhotoError);
            if (!s.hasData)
              return const Center(child: CircularProgressIndicator());
            return InteractiveViewer(
              child: Image.network(
                s.data!,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Text(l.podPhotoError),
              ),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(AppLocalizations.of(ctx).close),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
        child: FutureBuilder<DeliveryProof>(
          future: _future,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done)
              return const LinearProgressIndicator();
            if (s.hasError || !s.hasData)
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l.podReadError),
                  TextButton(
                    onPressed: () => setState(_reload),
                    child: Text(l.retry),
                  ),
                ],
              );
            final p = s.data!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l.podTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(switch (p.method) {
                  'code' => l.podCode,
                  'photo_no_code' => l.podFallback,
                  _ => l.podUnknown,
                }),
                if (p.method == 'photo_no_code') ...[
                  if (p.reason != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(p.reason!),
                  ],
                  if (p.photoPath != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton(
                      onPressed: () => _photo(p.photoPath!),
                      child: Text(l.podViewPhoto),
                    ),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
