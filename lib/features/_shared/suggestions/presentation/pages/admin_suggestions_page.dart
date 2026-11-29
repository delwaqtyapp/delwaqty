import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/_shared/suggestions/domain/entities/suggestion.dart';
import 'package:delwaqty/features/_shared/suggestions/presentation/suggestions_providers.dart';
import 'package:delwaqty/features/_shared/suggestions/presentation/pages/new_suggestion_page.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class AdminSuggestionsPage extends ConsumerStatefulWidget {
  const AdminSuggestionsPage({super.key});

  @override
  ConsumerState<AdminSuggestionsPage> createState() =>
      _AdminSuggestionsPageState();
}

class _AdminSuggestionsPageState extends ConsumerState<AdminSuggestionsPage> {
  String _statusFilter = 'all';
  String _appFilter = 'all';

  static const _apps = ['customer', 'driver', 'provider', 'admin'];

  static const _statuses = [
    'pending',
    'reviewing',
    'accepted',
    'rejected',
    'implemented',
  ];

  // Server-side pagination (#146): the status filter is passed to the RPC
  // so it applies before the LIMIT; pages are appended with load-more.
  // #147: every load fetches fresh from the repository (no provider cache,
  // so refresh/retry/after-triage never show stale rows), and a generation
  // counter plus captured query makes a slow old response unable to append
  // into a newer filter; overlapping pagination calls are blocked.
  static const _pageSize = 100;
  final List<Suggestion> _items = [];
  int _offset = 0;
  int _generation = 0;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    if (!reset && (_loading || _loadingMore)) return; // no overlapping pages
    final generation = ++_generation; // invalidates any in-flight load
    final status = _statusFilter == 'all' ? null : _statusFilter;
    final appRole = _appFilter == 'all' ? null : _appFilter;
    final offset = reset ? 0 : _offset;
    if (reset) {
      setState(() {
        _items.clear();
        _offset = 0;
        _hasMore = false;
        _loading = true;
        _error = null;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final rows = await ref
          .read(suggestionsRepositoryProvider)
          .adminListSuggestions(
            status: status,
            appRole: appRole,
            limit: _pageSize,
            offset: offset,
          );
      if (!mounted || generation != _generation) return; // stale completion
      setState(() {
        _items.addAll(rows);
        _offset = offset + rows.length;
        _hasMore = rows.length == _pageSize;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = e;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.adminSuggestionsTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _statusFilter,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.status,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items: ['all', ..._statuses]
                        .map(
                          (s) => DropdownMenuItem(
                            value: s,
                            child: Text(
                              s == 'all'
                                  ? l10n.all
                                  : suggestionStatusLabel(l10n, s),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      setState(() => _statusFilter = v!);
                      _load(reset: true);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _appFilter,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.suggestionFromApp,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    items: ['all', ..._apps]
                        .map(
                          (a) => DropdownMenuItem(
                            value: a,
                            child: Text(
                              a == 'all'
                                  ? l10n.all
                                  : suggestionAppLabel(l10n, a),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      setState(() => _appFilter = v!);
                      _load(reset: true);
                    },
                  ),
                ),
                IconButton(
                  tooltip: l10n.refresh,
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: () => _load(reset: true),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: AppLoaderCircular())
                : _error != null
                ? PremiumEmptyState(
                    art: GenieKind.error,
                    icon: Icons.error_outline,
                    title: l10n.error,
                    message: appErrorText(context, _error!),
                    actionLabel: l10n.retry,
                    onAction: () => _load(reset: true),
                  )
                : _items.isEmpty
                ? PremiumEmptyState(
                    art: GenieKind.adminReports,
                    icon: Icons.lightbulb_outline_rounded,
                    title: l10n.noSuggestions,
                    message: l10n.noSuggestionsDescription,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _items.length + (_hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index >= _items.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Center(
                            child: _loadingMore
                                ? const AppLoaderCircular()
                                : TextButton.icon(
                                    onPressed: () => _load(reset: false),
                                    icon: const Icon(Icons.expand_more_rounded),
                                    label: Text(l10n.loadMore),
                                  ),
                          ),
                        );
                      }
                      return _SuggestionTile(
                        suggestion: _items[index],
                        cs: cs,
                        l10n: l10n,
                        onTap: () => _showSuggestionDetail(_items[index]),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  void _showSuggestionDetail(Suggestion suggestion) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _SuggestionTriageSheet(
        suggestion: suggestion,
        onStatusChanged: () => _load(reset: true),
      ),
    );
  }
}

Color _suggestionStatusColor(ColorScheme cs, String status) {
  switch (status) {
    case 'pending':
      return cs.tertiary;
    case 'reviewing':
      return Colors.orange;
    case 'accepted':
      return Colors.green;
    case 'rejected':
      return Colors.red;
    case 'implemented':
      return Colors.deepPurple;
    default:
      return cs.onSurface;
  }
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    required this.suggestion,
    required this.cs,
    required this.l10n,
    required this.onTap,
  });
  final Suggestion suggestion;
  final ColorScheme cs;
  final AppLocalizations l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedFadeIn(
        child: GlassCard(
          child: Material(
            type: MaterialType.transparency,
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _suggestionStatusColor(
                    cs,
                    suggestion.status,
                  ).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.lightbulb_outline_rounded,
                  color: _suggestionStatusColor(cs, suggestion.status),
                ),
              ),
              title: Text(
                suggestion.subject,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${suggestionCategoryLabel(l10n, suggestion.category)} · '
                '${suggestionStatusLabel(l10n, suggestion.status)} · '
                '${suggestionAppLabel(l10n, suggestion.appRole)}',
                maxLines: 1,
              ),
              onTap: onTap,
            ),
          ),
        ),
      ),
    );
  }
}

class _SuggestionTriageSheet extends ConsumerStatefulWidget {
  const _SuggestionTriageSheet({
    required this.suggestion,
    required this.onStatusChanged,
  });
  final Suggestion suggestion;
  final VoidCallback onStatusChanged;

  @override
  ConsumerState<_SuggestionTriageSheet> createState() =>
      _SuggestionTriageSheetState();
}

class _SuggestionTriageSheetState
    extends ConsumerState<_SuggestionTriageSheet> {
  final _noteController = TextEditingController();
  final _linkController = TextEditingController();
  String _selectedStatus = '';
  bool _saving = false;

  /// Sheet-owned error: validation and save failures must be visible
  /// INSIDE the sheet (a SnackBar lands on the page ScaffoldMessenger,
  /// which this modal covers).
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _selectedStatus = widget.suggestion.status;
    _noteController.text = widget.suggestion.resolutionNote ?? '';
    _linkController.text = widget.suggestion.linkedUrl ?? '';
  }

  @override
  void dispose() {
    _noteController.dispose();
    _linkController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final s = widget.suggestion;
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder: (ctx, scrollController) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: ListView(
            controller: scrollController,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[400],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(s.subject, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                s.description,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(
                    label: Text(
                      '${l10n.suggestionCategory}: '
                      '${suggestionCategoryLabel(l10n, s.category)}',
                    ),
                  ),
                  Chip(label: Text(suggestionAppLabel(l10n, s.appRole))),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue:
                    _AdminSuggestionsPageState._statuses.contains(
                      _selectedStatus,
                    )
                    ? _selectedStatus
                    : null,
                decoration: InputDecoration(labelText: l10n.updateStatus),
                items: _AdminSuggestionsPageState._statuses
                    .map(
                      (st) => DropdownMenuItem(
                        value: st,
                        child: Text(suggestionStatusLabel(l10n, st)),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _selectedStatus = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteController,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: l10n.suggestionResolutionNote,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _linkController,
                keyboardType: TextInputType.url,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: l10n.suggestionLinkedUrl,
                  hintText: 'https://github.com/…',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: l10n.suggestionOpenLink,
                    icon: const Icon(Icons.open_in_new_rounded),
                    onPressed: _openLink,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_saveError != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _saveError!,
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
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
        );
      },
    );
  }

  Future<void> _openLink() async {
    final uri = Uri.tryParse(_linkController.text.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final link = _linkController.text.trim();
    setState(() => _saveError = null);
    if (link.isNotEmpty) {
      final uri = Uri.tryParse(link);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        setState(() => _saveError = l10n.suggestionLinkInvalid);
        return;
      }
      if (link.length > 500) {
        setState(() => _saveError = l10n.suggestionLinkTooLong);
        return;
      }
    }
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    try {
      final repo = ref.read(suggestionsRepositoryProvider);
      final note = _noteController.text.trim();
      // One atomic triage write: status + note + (changed) link land or
      // roll back together, so a failed save never leaves a half-saved row.
      // An empty note is sent as NULL, which clears a previous note. The
      // link is touched only when it changed, so a status-only save never
      // stamps a link write.
      await repo.adminTriageSuggestion(
        widget.suggestion.id,
        _selectedStatus,
        resolutionNote: note.isEmpty ? null : note,
        linkedUrl: link.isEmpty ? null : link,
        updateLink: link != (widget.suggestion.linkedUrl ?? ''),
      );
      widget.onStatusChanged();
      if (mounted) navigator.pop();
    } catch (e) {
      // A transport failure is ambiguous: the atomic write may still have
      // landed server-side. Say so honestly (never claim nothing changed)
      // and reload the list behind the sheet so it shows the truth.
      widget.onStatusChanged();
      if (mounted) {
        setState(() => _saveError = l10n.suggestionSaveUnconfirmed);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
