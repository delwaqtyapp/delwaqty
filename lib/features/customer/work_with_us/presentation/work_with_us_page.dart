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

  /// Test seam for the area-admin region picker.
  final Future<Region?> Function()? pickRegion;

  @override
  ConsumerState<WorkWithUsPage> createState() => _WorkWithUsPageState();
}

class _WorkWithUsPageState extends ConsumerState<WorkWithUsPage> {
  WorkAccountType? _type;
  String? _service;
  Region? _region;
  bool _termsAccepted = false;
  final _name = TextEditingController();
  final _why = TextEditingController();
  final Map<String, _Doc> _docs = {};
  bool _busy = false;
  String? _error;

  /// Region types submit_area_admin_request accepts (525:187-192). A
  /// governorate is not one of them, so the picker's own check button cannot
  /// hand back a region the server would refuse.
  static const _areaAdminRegionTypes = <RegionType>{
    RegionType.village,
    RegionType.city,
    RegionType.area,
    RegionType.markaz,
    RegionType.district,
    RegionType.newCity,
  };

  @override
  void dispose() {
    _name.dispose();
    _why.dispose();
    super.dispose();
  }

  Future<void> _pickRegion(AppLocalizations l) async {
    final seam = widget.pickRegion;
    final picked = seam != null
        ? await seam()
        : await RegionPickerSheet.show(context, selectedRegionId: _region?.id);
    if (picked == null || !mounted) return;
    if (!_areaAdminRegionTypes.contains(picked.type)) {
      setState(() => _error = l.workWithUsAreaAdminRegionType);
      return;
    }
    setState(() {
      _region = picked;
      _error = null;
    });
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
    WorkRequestFailure.invalidRegion => l.workWithUsAreaAdminRegionType,
    WorkRequestFailure.termsRequired => l.workWithUsAreaAdminTermsRequired,
    WorkRequestFailure.alreadyAreaAdmin => l.workWithUsAreaAdminAlready,
    WorkRequestFailure.other => l.workWithUsErrUpload,
  };

  Future<void> _submit(AppLocalizations l) async {
    final type = _type;
    if (type == null) return;
    final name = _name.text.trim();
    final isAreaAdmin = type == WorkAccountType.areaAdmin;
    final termsVersion = ref.read(areaAdminTermsVersionProvider).value;
    final why = _why.text.trim();
    String? err;
    if (!isAreaAdmin && _service == null) {
      err = l.workWithUsServiceRequired;
    } else if (name.length < 2) {
      err = type == WorkAccountType.driver || isAreaAdmin
          ? l.workWithUsFullNameRequired
          : l.workWithUsNameRequired;
    } else if (type.needsIdCard && !_docs.containsKey('id_card')) {
      err = l.workWithUsIdRequired;
    } else if (isAreaAdmin && _region == null) {
      err = l.workWithUsAreaAdminRegionRequired;
    } else if (isAreaAdmin && termsVersion != null && !_termsAccepted) {
      err = l.workWithUsAreaAdminTermsRequired;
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
      if (isAreaAdmin) {
        await repo.submitAreaAdmin(
          displayName: name,
          idCardPath: paths['id_card'] ?? '',
          regionId: _region!.id,
          termsVersion: termsVersion,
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

  Widget _typeCard(AppLocalizations l, WorkAccountType t, IconData icon) {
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
                child: Text(
                  t.label(l),
                  style: const TextStyle(
                    color: AuthKit.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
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

  /// What the fourth door is, and what it asks for. The founder asked for the
  /// role to be explained before the applicant is asked why they want it.
  Widget _areaAdminIntro(AppLocalizations l) {
    final soft = AuthTone.of(context).soft;
    Widget line(String text, IconData icon) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 18, color: AppColors.brandPurple),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: AuthKit.ink, height: 1.45),
            ),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: _glass(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.workWithUsAreaAdminIntro,
            style: const TextStyle(
              color: AuthKit.ink,
              fontWeight: FontWeight.w700,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          line(l.workWithUsAreaAdminDuty1, Icons.verified_outlined),
          line(l.workWithUsAreaAdminDuty2, Icons.verified_outlined),
          line(l.workWithUsAreaAdminDuty3, Icons.verified_outlined),
          const SizedBox(height: 4),
          Text(
            l.workWithUsAreaAdminNeedsTitle,
            style: const TextStyle(
              color: AuthKit.ink,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l.workWithUsAreaAdminNeeds,
            style: TextStyle(color: soft, height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _regionTile(AppLocalizations l) {
    final name = _region?.displayName(
      Localizations.localeOf(context).languageCode,
    );
    return InkWell(
      key: const ValueKey('area_admin_region'),
      borderRadius: BorderRadius.circular(AuthKit.fieldRadius),
      onTap: _busy ? null : () => _pickRegion(l),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: _glass(selected: _region != null),
        child: Row(
          children: [
            Icon(
              Icons.place_outlined,
              color: _region == null ? AuthKit.hint : AppColors.brandPurple,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name ?? l.workWithUsAreaAdminChooseRegion,
                style: TextStyle(
                  color: name == null ? AuthKit.hint : AuthKit.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Icon(Icons.expand_more_rounded, color: AuthKit.hint),
          ],
        ),
      ),
    );
  }

  /// The accepted terms version. Shown only when the owner published one; when
  /// none is active there is nothing to accept, so the line says so instead of
  /// asking for a tick on an empty box.
  Widget _termsTile(AppLocalizations l, AsyncValue<String?> terms) {
    final soft = AuthTone.of(context).soft;
    return terms.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: SizedBox(
            height: 18,
            width: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ),
      error: (_, _) => Text(
        l.workWithUsAreaAdminTermsUnavailable,
        style: TextStyle(color: soft, height: 1.5),
      ),
      data: (version) {
        if (version == null) {
          return Text(
            l.workWithUsAreaAdminTermsUnavailable,
            style: TextStyle(color: soft, height: 1.5),
          );
        }
        return InkWell(
          key: const ValueKey('area_admin_terms'),
          borderRadius: BorderRadius.circular(AuthKit.fieldRadius),
          onTap: _busy
              ? null
              : () => setState(() => _termsAccepted = !_termsAccepted),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: _glass(selected: _termsAccepted),
            child: Row(
              children: [
                Icon(
                  _termsAccepted
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked,
                  color: _termsAccepted ? AppColors.brandPurple : AuthKit.hint,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l.workWithUsAreaAdminTerms(version),
                    style: const TextStyle(
                      color: AuthKit.ink,
                      fontWeight: FontWeight.w700,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The applicant's own words. Optional on purpose: the server keeps the
  /// column nullable so a stranger is never locked out by a blank box.
  ///
  /// The label lives inside the glass, not on the backdrop: on the dark theme
  /// the ink heading had nothing behind it and disappeared.
  Widget _whyField(AppLocalizations l) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: _glass(selected: _why.text.trim().isNotEmpty),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.workWithUsAreaAdminWhy,
            style: const TextStyle(
              color: AuthKit.ink,
              fontWeight: FontWeight.w800,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey('area_admin_why'),
            controller: _why,
            enabled: !_busy,
            maxLines: 4,
            minLines: 3,
            maxLength: 600,
            // The auth fields centre their text; a paragraph of up to 600
            // characters does not read centred. Start-aligned, reversible.
            textAlign: TextAlign.start,
            textInputAction: TextInputAction.newline,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(color: AuthKit.ink, height: 1.5),
            // The glass is the surface: the theme's filled inputs paint a
            // grey block inside it, and in the dark theme the hint and counter
            // tones are meant for text on the backdrop, not on white glass.
            decoration: InputDecoration(
              border: InputBorder.none,
              filled: false,
              isDense: true,
              hintText: l.workWithUsAreaAdminWhyHint,
              hintStyle: const TextStyle(color: AuthKit.hint, height: 1.5),
              counterStyle: const TextStyle(color: AuthKit.hint),
            ),
          ),
        ],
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

  Widget _form(AppLocalizations l, WorkRequest? prev) {
    final type = _type;
    final isAreaAdmin = type == WorkAccountType.areaAdmin;
    final terms = ref.watch(areaAdminTermsVersionProvider);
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
        _typeCard(l, WorkAccountType.areaAdmin, Icons.manage_accounts_rounded),
        if (isAreaAdmin) ...[const SizedBox(height: 4), _areaAdminIntro(l)],
        if (type != null) ...[
          const SizedBox(height: 4),
          if (isAreaAdmin)
            _regionTile(l)
          else
            Container(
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
                      DropdownMenuItem(
                        value: s,
                        child: Text(workServiceLabel(l, s)),
                      ),
                  ],
                  onChanged: (v) => setState(() => _service = v),
                ),
              ),
            ),
          const SizedBox(height: 12),
          AuthField(
            controller: _name,
            hint: type == WorkAccountType.driver || isAreaAdmin
                ? l.workWithUsFullName
                : l.workWithUsBusinessName,
            icon: Icons.badge_outlined,
          ),
          const SizedBox(height: 12),
          if (type.needsIdCard)
            _docTile(l, 'id_card', l.workWithUsIdPhoto, required: true),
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
          if (isAreaAdmin) ...[
            const SizedBox(height: 4),
            _termsTile(l, terms),
            const SizedBox(height: 14),
            _whyField(l),
          ],
          if (type != WorkAccountType.provider && !isAreaAdmin)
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
            onPressed: type == null || _busy || (isAreaAdmin && terms.isLoading)
                ? null
                : () => _submit(l),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          l.workWithUsReviewNote,
          textAlign: TextAlign.center,
          style: TextStyle(color: AuthTone.of(context).soft, fontSize: 13),
        ),
      ],
    );
  }
}
