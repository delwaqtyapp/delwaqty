import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:delwaqty/features/customer/work_with_us/data/work_request_repository.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_options.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _Doc {
  const _Doc(this.bytes, this.name);
  final Uint8List bytes;
  final String name;
}

/// "اعمل معنا": a customer asks to become a captain, merchant or provider.
/// The owner approves in the admin app; nothing here changes the account.
class WorkWithUsPage extends ConsumerStatefulWidget {
  const WorkWithUsPage({super.key, this.pickImage});

  /// Test seam for the gallery picker.
  final Future<({Uint8List bytes, String name})?> Function()? pickImage;

  @override
  ConsumerState<WorkWithUsPage> createState() => _WorkWithUsPageState();
}

class _WorkWithUsPageState extends ConsumerState<WorkWithUsPage> {
  WorkAccountType? _type;
  String? _service;
  final _name = TextEditingController();
  final Map<String, _Doc> _docs = {};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick(String kind) async {
    final custom = widget.pickImage;
    ({Uint8List bytes, String name})? picked;
    if (custom != null) {
      picked = await custom();
    } else {
      final f = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        imageQuality: 85,
      );
      if (f != null) picked = (bytes: await f.readAsBytes(), name: f.name);
    }
    if (picked == null || !mounted) return;
    setState(() {
      _docs[kind] = _Doc(picked!.bytes, picked.name);
      _error = null;
    });
  }

  String _failureText(AppLocalizations l, WorkRequestFailure f) => switch (f) {
    WorkRequestFailure.alreadyPending => l.workWithUsErrPending,
    WorkRequestFailure.rateLimited => l.workWithUsErrRate,
    WorkRequestFailure.notEligible => l.workWithUsErrNotEligible,
    WorkRequestFailure.upload => l.workWithUsErrUpload,
    WorkRequestFailure.other => l.workWithUsErrUpload,
  };

  Future<void> _submit(AppLocalizations l) async {
    final type = _type;
    if (type == null) return;
    final name = _name.text.trim();
    String? err;
    if (_service == null) {
      err = l.workWithUsServiceRequired;
    } else if (name.length < 2) {
      err = l.workWithUsNameRequired;
    } else if (type.needsIdCard && !_docs.containsKey('id_card')) {
      err = l.workWithUsIdRequired;
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final repo = ref.read(workRequestRepositoryProvider);
    try {
      final paths = <String, String>{};
      for (final e in _docs.entries) {
        paths[e.key] = await repo.uploadDocument(
          kind: e.key,
          bytes: e.value.bytes,
          fileName: e.value.name,
        );
      }
      await repo.submit(
        accountType: type.code,
        service: _service!,
        displayName: name,
        idCardPath: paths['id_card'],
        drivingLicensePath: paths['driving_license'],
        tradeLicensePath: paths['trade_license'],
        commercialRegisterPath: paths['commercial_register'],
      );
      if (!mounted) return;
      ref.invalidate(latestWorkRequestProvider);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.workWithUsSent)));
    } on WorkRequestException catch (e) {
      if (mounted) setState(() => _error = _failureText(l, e.failure));
    } catch (_) {
      if (mounted) setState(() => _error = l.workWithUsErrUpload);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(AppLocalizations l, String id) async {
    setState(() => _busy = true);
    try {
      await ref.read(workRequestRepositoryProvider).cancel(id);
      ref.invalidate(latestWorkRequestProvider);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.workWithUsCancelled)));
      }
    } catch (_) {
      if (mounted) setState(() => _error = l.workWithUsErrUpload);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final latest = ref.watch(latestWorkRequestProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.workWithUsTitle)),
      body: SafeArea(
        child: latest.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(child: Text(l.workWithUsErrUpload)),
          data: (req) => req != null && req.isPending
              ? _pending(l, cs, req)
              : _form(l, cs, req),
        ),
      ),
    );
  }

  Widget _pending(AppLocalizations l, ColorScheme cs, WorkRequest req) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.hourglass_top_rounded, size: 56, color: cs.primary),
          const SizedBox(height: 16),
          Text(
            l.workWithUsPendingTitle,
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            '${WorkAccountType.values.firstWhere((t) => t.code == req.accountType).label(l)} - ${workServiceLabel(l, req.service)}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(l.workWithUsPendingBody, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          OutlinedButton(
            onPressed: _busy ? null : () => _cancel(l, req.id),
            child: Text(l.workWithUsCancel),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: cs.error)),
          ],
        ],
      ),
    );
  }

  Widget _typeCard(
    AppLocalizations l,
    ColorScheme cs,
    WorkAccountType t,
    IconData icon,
  ) {
    final selected = _type == t;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() {
          _type = t;
          _service = null;
          _error = null;
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? cs.primary : cs.outlineVariant,
              width: selected ? 2 : 1,
            ),
            color: selected ? cs.primary.withValues(alpha: 0.08) : null,
          ),
          child: Row(
            children: [
              Icon(icon, color: selected ? cs.primary : cs.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  t.label(l),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected ? cs.primary : cs.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _docTile(
    AppLocalizations l,
    ColorScheme cs,
    String kind,
    String label, {
    required bool required,
  }) {
    final doc = _docs[kind];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        key: ValueKey('doc_$kind'),
        borderRadius: BorderRadius.circular(14),
        onTap: _busy ? null : () => _pick(kind),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Row(
            children: [
              Icon(
                doc == null
                    ? Icons.add_photo_alternate_outlined
                    : Icons.check_circle_rounded,
                color: doc == null ? cs.onSurfaceVariant : Colors.green,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label),
                    if (doc != null)
                      Text(
                        l.workWithUsAttached,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: required
                      ? cs.error.withValues(alpha: 0.12)
                      : cs.surfaceContainerHighest,
                ),
                child: Text(
                  required ? l.workWithUsRequired : l.workWithUsOptional,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: required ? cs.error : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _form(AppLocalizations l, ColorScheme cs, WorkRequest? prev) {
    final type = _type;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          l.workWithUsSubtitle,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        if (prev != null && prev.isRejected) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: cs.error.withValues(alpha: 0.1),
            ),
            child: Text(
              prev.rejectionReason == null
                  ? l.workWithUsRejectedTitle
                  : '${l.workWithUsRejectedTitle}\n${l.workWithUsRejectedReason(prev.rejectionReason!)}',
            ),
          ),
        ],
        const SizedBox(height: 16),
        _typeCard(l, cs, WorkAccountType.driver, Icons.two_wheeler_rounded),
        _typeCard(l, cs, WorkAccountType.merchant, Icons.storefront_rounded),
        _typeCard(l, cs, WorkAccountType.provider, Icons.handyman_rounded),
        if (type != null) ...[
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            key: ValueKey('svc_${type.code}'),
            initialValue: _service,
            decoration: InputDecoration(
              labelText: type == WorkAccountType.driver
                  ? l.workWithUsChooseVehicle
                  : l.workWithUsChooseService,
              border: const OutlineInputBorder(),
            ),
            items: [
              for (final s in workServicesFor(type))
                DropdownMenuItem(value: s, child: Text(workServiceLabel(l, s))),
            ],
            onChanged: (v) => setState(() => _service = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: l.workWithUsBusinessName,
              border: const OutlineInputBorder(),
            ),
          ),
          if (type.needsIdCard)
            _docTile(l, cs, 'id_card', l.workWithUsIdPhoto, required: true),
          if (type == WorkAccountType.driver)
            _docTile(
              l,
              cs,
              'driving_license',
              l.workWithUsDrivingLicense,
              required: false,
            ),
          if (type == WorkAccountType.merchant) ...[
            _docTile(
              l,
              cs,
              'trade_license',
              l.workWithUsTradeLicense,
              required: false,
            ),
            _docTile(
              l,
              cs,
              'commercial_register',
              l.workWithUsCommercialRegister,
              required: false,
            ),
          ],
          if (type != WorkAccountType.provider)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                l.workWithUsOptionalNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: cs.error)),
        ],
        const SizedBox(height: 12),
        FilledButton(
          key: const ValueKey('work_submit'),
          onPressed: type == null || _busy ? null : () => _submit(l),
          child: _busy
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l.workWithUsSubmit),
        ),
        const SizedBox(height: 10),
        Text(
          l.workWithUsReviewNote,
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
