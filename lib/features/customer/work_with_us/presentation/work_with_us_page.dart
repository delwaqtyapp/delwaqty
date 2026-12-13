import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;

import 'package:delwaqty/shared/widgets/genie_art.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/features/customer/work_with_us/data/work_request_repository.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_options.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

class _Doc {
  const _Doc(this.bytes, this.name);
  final Uint8List bytes;
  final String name;
}

/// "اعمل معنا": a customer asks to become a captain, merchant or provider.
/// The owner approves in the admin app; nothing here changes the account.
class WorkWithUsPage extends ConsumerStatefulWidget {
  const WorkWithUsPage({super.key, this.pickImage, this.pickRegion});

  /// Test seam for the gallery picker.
  final Future<({Uint8List bytes, String name})?> Function()? pickImage;

  /// Test seam for the region picker.
  final Future<Region?> Function()? pickRegion;

  @override
  ConsumerState<WorkWithUsPage> createState() => _WorkWithUsPageState();
}

class _WorkWithUsPageState extends ConsumerState<WorkWithUsPage> {
  WorkAccountType? _type;
  String? _service;
  final _name = TextEditingController();
  final _why = TextEditingController();
  Region? _region;
  bool _termsAccepted = false;
  final Map<String, _Doc> _docs = {};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _why.dispose();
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

  /// Region types submit_area_admin_request accepts (migration 525): a
  /// governorate is too wide, and ezba/nagaa are below the managed area.
  static const _areaAdminRegionTypes = {
    RegionType.village,
    RegionType.city,
    RegionType.area,
    RegionType.markaz,
    RegionType.district,
    RegionType.newCity,
  };

  Future<void> _pickRegion(AppLocalizations l) async {
    final custom = widget.pickRegion;
    final picked = custom != null
        ? await custom()
        : await RegionPickerSheet.show(
            context,
            selectedRegionId: _region?.id,
          );
    if (picked == null || !mounted) return;
    setState(() {
      if (_areaAdminRegionTypes.contains(picked.type)) {
        _region = picked;
        _error = null;
      } else {
        _error = l.workWithUsAreaAdminRegionInvalid;
      }
    });
  }

  String _failureText(AppLocalizations l, WorkRequestFailure f) => switch (f) {
    WorkRequestFailure.alreadyPending => l.workWithUsErrPending,
    WorkRequestFailure.rateLimited => l.workWithUsErrRate,
    WorkRequestFailure.notEligible => l.workWithUsErrNotEligible,
    WorkRequestFailure.upload => l.workWithUsErrUpload,
    WorkRequestFailure.invalidRegion => l.workWithUsAreaAdminRegionInvalid,
    WorkRequestFailure.termsRequired => l.workWithUsAreaAdminTermsRequired,
    WorkRequestFailure.alreadyAreaAdmin => l.workWithUsAreaAdminAlready,
    WorkRequestFailure.other => l.workWithUsErrUpload,
  };

  Future<void> _submit(AppLocalizations l) async {
    final type = _type;
    if (type == null) return;
    final name = _name.text.trim();
    String? err;
    if (type == WorkAccountType.areaAdmin) {
      if (name.length < 2) {
        err = l.workWithUsFullNameRequired;
      } else if (_region == null) {
        err = l.workWithUsAreaAdminRegionRequired;
      } else if (!_docs.containsKey('id_card')) {
        err = l.workWithUsIdRequired;
      } else if (_why.text.trim().length > 600) {
        err = l.workWithUsAreaAdminWhyTooLong;
      } else if (!_termsAccepted) {
        err = l.workWithUsAreaAdminTermsRequired;
      }
    } else if (_service == null) {
      err = l.workWithUsServiceRequired;
    } else if (name.length < 2) {
      err = type == WorkAccountType.driver
          ? l.workWithUsFullNameRequired
          : l.workWithUsNameRequired;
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
    final paths = <String, String>{};
    var saved = false;
    try {
      for (final e in _docs.entries) {
        paths[e.key] = await repo.uploadDocument(
          kind: e.key,
          bytes: e.value.bytes,
          fileName: e.value.name,
        );
      }
      if (type == WorkAccountType.areaAdmin) {
        final why = _why.text.trim();
        await repo.submitAreaAdmin(
          displayName: name,
          idCardPath: paths['id_card']!,
          regionId: _region!.id,
          termsVersion:
              await repo.activeAreaAdminTermsVersion() ?? 'unpublished',
          why: why.isEmpty ? null : why,
        );
      } else {
        await repo.submit(
          accountType: type.code,
          service: _service!,
          displayName: name,
          idCardPath: paths['id_card'],
          drivingLicensePath: paths['driving_license'],
          tradeLicensePath: paths['trade_license'],
          commercialRegisterPath: paths['commercial_register'],
        );
      }
      saved = true;
      if (!mounted) return;
      ref.invalidate(latestWorkRequestProvider);
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l.workWithUsSent)));
    } on WorkRequestException catch (e) {
      final hint = e.hint;
      if (mounted) {
        setState(
          () => _error = (hint != null && hint.isNotEmpty)
              ? hint
              : _failureText(l, e.failure),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = l.workWithUsErrUpload);
    } finally {
      // A request that was not saved must not leave its uploaded files behind.
      if (!saved) await repo.removeDocuments(paths.values.toList());
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(AppLocalizations l, String id) async {
    setState(() => _busy = true);
    try {
      await ref.read(workRequestRepositoryProvider).cancel(id);
      ref.invalidate(latestWorkRequestProvider);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showTrackedSnackBar(SnackBar(content: Text(l.workWithUsCancelled)));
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
    final latest = ref.watch(latestWorkRequestProvider);
    return AuthBackdrop(
      child: AuthColumn(
        onBack: () {
          if (context.canPop()) context.pop();
        },
        children: [
          const SizedBox(height: 2),
          const AuthLogo(height: 130),
          const SizedBox(height: 6),
          AuthTitle(l.workWithUsTitle),
          const SizedBox(height: 10),
          Text(
            l.workWithUsSubtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AuthTone.of(context).soft,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          latest.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) =>
                Text(l.workWithUsErrUpload, textAlign: TextAlign.center),
            data: (req) =>
                req != null && req.isPending ? _pending(l, req) : _form(l, req),
          ),
          const SizedBox(height: 28),
        ],
      ),
    );
  }

  BoxDecoration _glass({bool selected = false}) => BoxDecoration(
    borderRadius: BorderRadius.circular(22),
    color: Colors.white.withValues(alpha: selected ? 0.92 : 0.72),
    border: Border.all(
      color: selected
          ? AppColors.brandPurple
          : Colors.white.withValues(alpha: 0.9),
      width: selected ? 2 : 1,
    ),
    boxShadow: const [
      BoxShadow(color: Color(0x1F5B3DF0), blurRadius: 18, offset: Offset(0, 6)),
    ],
  );

  Widget _pending(AppLocalizations l, WorkRequest req) {
    final type = WorkAccountType.values.firstWhere(
      (t) => t.code == req.accountType,
    );
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: _glass(),
      child: Column(
        children: [
          const GenieArt(kind: GenieKind.verifyPending, size: 52, artSize: 76),
          const SizedBox(height: 12),
          Text(
            l.workWithUsPendingTitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AuthKit.ink,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            req.service == 'area_admin'
                ? type.label(l)
                : '${type.label(l)} - ${workServiceLabel(l, req.service)}',
            style: const TextStyle(
              color: AuthKit.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l.workWithUsPendingBody,
            style: const TextStyle(color: AuthKit.hint),
          ),
          const SizedBox(height: 18),
          AuthWhiteButton(
            label: l.workWithUsCancel,
            onPressed: _busy ? null : () => _cancel(l, req.id),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: Color(0xFFB3261E))),
          ],
        ],
      ),
    );
  }

  Widget _typeCard(
    AppLocalizations l,
    WorkAccountType t,
    IconData icon, {
    String? badge,
  }) {
    final selected = _type == t;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => setState(() {
          _type = t;
          _service = null;
          _error = null;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: _glass(selected: selected),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: selected
                      ? const LinearGradient(
                          colors: [AppColors.brandPurple, AuthKit.gradientEnd],
                        )
                      : null,
                  color: selected ? null : const Color(0x1A5B3DF0),
                ),
                child: Icon(
                  icon,
                  size: 22,
                  color: selected ? Colors.white : AuthKit.ink,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.label(l),
                      style: const TextStyle(
                        color: AuthKit.ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (badge != null)
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: const Color(0x1A5B3DF0),
                        ),
                        child: Text(
                          badge,
                          style: const TextStyle(
                            color: AuthKit.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked,
                color: selected ? AppColors.brandPurple : AuthKit.hint,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _docTile(
    AppLocalizations l,
    String kind,
    String label, {
    required bool required,
  }) {
    final doc = _docs[kind];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        key: ValueKey('doc_$kind'),
        borderRadius: BorderRadius.circular(22),
        onTap: _busy ? null : () => _pick(kind),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: _glass(selected: doc != null),
          child: Row(
            children: [
              Icon(
                doc == null
                    ? Icons.add_photo_alternate_outlined
                    : Icons.check_circle_rounded,
                color: doc == null ? AuthKit.hint : const Color(0xFF1B9E5A),
                size: 26,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        color: AuthKit.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (doc != null)
                      Text(
                        l.workWithUsAttached,
                        style: const TextStyle(
                          color: AuthKit.hint,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: required
                      ? const Color(0x1FB3261E)
                      : const Color(0x1A5B3DF0),
                ),
                child: Text(
                  required ? l.workWithUsRequired : l.workWithUsOptional,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: required ? const Color(0xFFB3261E) : AuthKit.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _serviceDropdown(AppLocalizations l, WorkAccountType type) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: _glass(),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: ValueKey('svc_${type.code}'),
          isExpanded: true,
          value: _service,
          hint: Text(
            type == WorkAccountType.driver
                ? l.workWithUsChooseVehicle
                : l.workWithUsChooseService,
            style: const TextStyle(
              color: AuthKit.hint,
              fontWeight: FontWeight.w600,
            ),
          ),
          style: const TextStyle(
            color: AuthKit.ink,
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(18),
          items: [
            for (final s in workServicesFor(type))
              DropdownMenuItem(value: s, child: Text(workServiceLabel(l, s))),
          ],
          onChanged: (v) => setState(() => _service = v),
        ),
      ),
    );
  }

  Widget _areaAdminIntro(AppLocalizations l) {
    Widget heading(String text) => Text(
      text,
      style: const TextStyle(
        color: AuthKit.ink,
        fontSize: 16,
        fontWeight: FontWeight.w800,
      ),
    );
    Widget body(String text) =>
        Text(text, style: const TextStyle(color: AuthKit.hint, height: 1.5));
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: _glass(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading(l.workWithUsAreaAdminWhatTitle),
          const SizedBox(height: 6),
          body(l.workWithUsAreaAdminWhatBody),
          const SizedBox(height: 14),
          heading(l.workWithUsAreaAdminNeedsTitle),
          const SizedBox(height: 6),
          body(l.workWithUsAreaAdminNeedsBody),
        ],
      ),
    );
  }

  Widget _regionTile(AppLocalizations l) {
    final lang = Localizations.localeOf(context).languageCode;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        key: const ValueKey('area_admin_region'),
        borderRadius: BorderRadius.circular(22),
        onTap: _busy ? null : () => _pickRegion(l),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: _glass(selected: _region != null),
          child: Row(
            children: [
              Icon(
                Icons.place_rounded,
                color: _region == null
                    ? AuthKit.hint
                    : AppColors.brandPurple,
                size: 26,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _region?.displayName(lang) ?? l.workWithUsAreaAdminRegion,
                  style: const TextStyle(
                    color: AuthKit.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AuthKit.hint),
            ],
          ),
        ),
      ),
    );
  }

  Widget _whyField(AppLocalizations l) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: _glass(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l.workWithUsAreaAdminWhyTitle,
              style: const TextStyle(
                color: AuthKit.ink,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l.workWithUsAreaAdminWhyHint,
              style: const TextStyle(color: AuthKit.hint),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('area_admin_why'),
              controller: _why,
              minLines: 3,
              maxLines: 5,
              maxLength: 600,
              decoration: InputDecoration(
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.93),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _termsRow(AppLocalizations l) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Checkbox(
            key: const ValueKey('area_admin_terms'),
            value: _termsAccepted,
            onChanged: _busy
                ? null
                : (v) => setState(() => _termsAccepted = v ?? false),
          ),
          Expanded(
            child: Text(
              l.workWithUsAreaAdminTerms,
              style: TextStyle(
                color: AuthTone.of(context).soft,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _form(AppLocalizations l, WorkRequest? prev) {
    final type = _type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (prev != null && prev.isRejected) ...[
          Container(
            padding: const EdgeInsets.all(14),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: const Color(0x26B3261E),
            ),
            child: Text(
              prev.rejectionReason == null
                  ? l.workWithUsRejectedTitle
                  : '${l.workWithUsRejectedTitle}\n${l.workWithUsRejectedReason(prev.rejectionReason!)}',
              style: TextStyle(
                color: AuthTone.of(context).dark
                    ? const Color(0xFFFFDAD6)
                    : const Color(0xFF7A1812),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        _typeCard(l, WorkAccountType.driver, Icons.two_wheeler_rounded),
        _typeCard(l, WorkAccountType.merchant, Icons.storefront_rounded),
        _typeCard(l, WorkAccountType.provider, Icons.handyman_rounded),
        _typeCard(
          l,
          WorkAccountType.areaAdmin,
          Icons.map_rounded,
          badge: l.workWithUsAreaAdminBadge,
        ),
        if (type != null) ...[
          const SizedBox(height: 4),
          if (type == WorkAccountType.areaAdmin) _areaAdminIntro(l),
          if (type != WorkAccountType.areaAdmin) ...[
            _serviceDropdown(l, type),
            const SizedBox(height: 12),
          ],
          AuthField(
            controller: _name,
            hint:
                type == WorkAccountType.driver ||
                    type == WorkAccountType.areaAdmin
                ? l.workWithUsFullName
                : l.workWithUsBusinessName,
            icon: Icons.badge_outlined,
          ),
          const SizedBox(height: 12),
          if (type == WorkAccountType.areaAdmin) _regionTile(l),
          if (type.needsIdCard)
            _docTile(l, 'id_card', l.workWithUsIdPhoto, required: true),
          if (type == WorkAccountType.areaAdmin) ...[
            _whyField(l),
            _termsRow(l),
          ],
          if (type == WorkAccountType.driver)
            _docTile(
              l,
              'driving_license',
              l.workWithUsDrivingLicense,
              required: false,
            ),
          if (type == WorkAccountType.merchant) ...[
            _docTile(
              l,
              'trade_license',
              l.workWithUsTradeLicense,
              required: false,
            ),
            _docTile(
              l,
              'commercial_register',
              l.workWithUsCommercialRegister,
              required: false,
            ),
          ],
          if (type != WorkAccountType.provider &&
              type != WorkAccountType.areaAdmin)
            Padding(
              padding: const EdgeInsets.only(bottom: 6, top: 2),
              child: Text(
                l.workWithUsOptionalNote,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AuthTone.of(context).soft,
                  fontSize: 13,
                ),
              ),
            ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 6),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AuthTone.of(context).dark
                  ? const Color(0xFFFFB4AB)
                  : const Color(0xFFB3261E),
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        const SizedBox(height: 14),
        KeyedSubtree(
          key: const ValueKey('work_submit'),
          child: AuthGradientButton(
            label: l.workWithUsSubmit,
            isLoading: _busy,
            onPressed: type == null || _busy ? null : () => _submit(l),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          type == WorkAccountType.areaAdmin
              ? l.workWithUsAreaAdminReviewNote
              : l.workWithUsReviewNote,
          textAlign: TextAlign.center,
          style: TextStyle(color: AuthTone.of(context).soft, fontSize: 13),
        ),
      ],
    );
  }
}
