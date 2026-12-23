import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/dictionary_entry.dart';
import '../state/dictionary_controller.dart';
import 'meaning_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final DictionaryController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _keyboardRetryTimer;
  bool _wasInitializing = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wasInitializing = widget.controller.isInitializing;
    widget.controller.addListener(_onControllerChanged);
    if (!_wasInitializing) {
      _focusSearchAndShowKeyboard(withRetry: true);
    }
  }

  void _onControllerChanged() {
    if (_wasInitializing && !widget.controller.isInitializing) {
      _wasInitializing = false;
      _focusSearchAndShowKeyboard(withRetry: true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !widget.controller.isInitializing &&
        _isTopRoute()) {
      _focusSearchAndShowKeyboard(withRetry: true);
    }
  }

  bool _isTopRoute() {
    final route = ModalRoute.of(context);
    return route == null || route.isCurrent;
  }

  @override
  void dispose() {
    _keyboardRetryTimer?.cancel();
    widget.controller.removeListener(_onControllerChanged);
    WidgetsBinding.instance.removeObserver(this);
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _focusSearchAndShowKeyboard({bool withRetry = false}) {
    _keyboardRetryTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isTopRoute()) return;
      _focusNode.requestFocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');

      if (withRetry) {
        // On fast cold launches (when the offline DB is already unpacked),
        // Android may ignore TextInput.show before the Activity window gains
        // focus. Re-requesting shortly after guarantees the keyboard opens.
        _keyboardRetryTimer = Timer(const Duration(milliseconds: 250), () {
          if (!mounted || !_isTopRoute()) return;
          _focusNode.requestFocus();
          SystemChannels.textInput.invokeMethod<void>('TextInput.show');
        });
      }
    });
  }

  Future<void> _openMeaning(DictionaryEntry entry) async {
    _keyboardRetryTimer?.cancel();
    _focusNode.unfocus();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MeaningScreen(
          entry: entry,
          controller: widget.controller,
        ),
      ),
    );
    if (!mounted) return;
    _focusSearchAndShowKeyboard(withRetry: true);
  }

  Future<void> _handleSuggestionTap(SearchSuggestion suggestion) async {
    final entry = await widget.controller.lookupOffline(
      suggestion.word,
      lang: suggestion.lang,
    );
    if (entry != null) {
      await _openMeaning(entry);
    }
  }

  Future<void> _handleSubmitted(String value) async {
    final normalized = widget.controller.normalizedQuery;
    if (normalized.isEmpty) return;

    final exact = await widget.controller.lookupOffline(normalized);
    if (exact != null) {
      await _openMeaning(exact);
      return;
    }

    // If there is no exact match offline, keep focus off keyboard so the user
    // clearly sees the "Search online" button or close prefix suggestions.
    _focusNode.unfocus();
  }

  Future<void> _handleSearchOnline() async {
    final query = widget.controller.normalizedQuery;
    if (query.isEmpty) return;

    final entry = await widget.controller.searchOnline(query);
    if (entry != null && mounted) {
      await _openMeaning(entry);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dictionary'),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final ctrl = widget.controller;

            if (ctrl.isInitializing) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 20),
                      Text(
                        'Preparing offline dictionary…',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'First launch unpacks the database for instant offline lookup.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            if (ctrl.initError != null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 48,
                        color: colors.error,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        ctrl.initError!,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: ctrl.init,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final hasQuery = ctrl.normalizedQuery.isNotEmpty;
            final hasExactMatch = ctrl.suggestions.any(
              (s) => s.word.toLowerCase() == ctrl.normalizedQuery.toLowerCase(),
            );

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    controller: _textController,
                    focusNode: _focusNode,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    autocorrect: false,
                    onChanged: ctrl.onQueryChanged,
                    onSubmitted: _handleSubmitted,
                    decoration: InputDecoration(
                      hintText: 'Search Thai or English word or phrase…',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: hasQuery
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.secondaryContainer,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    ctrl.detectedLang.displayLabel,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSecondaryContainer,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Clear',
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: () {
                                    _textController.clear();
                                    ctrl.clearQuery();
                                  },
                                ),
                              ],
                            )
                          : null,
                      filled: true,
                      fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.6),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: !hasQuery
                      ? _EmptyPrompt()
                      : ctrl.isSearchingOffline
                          ? const Center(child: CircularProgressIndicator())
                          : _SearchResultsBody(
                              query: ctrl.normalizedQuery,
                              suggestions: ctrl.suggestions,
                              hasExactMatch: hasExactMatch,
                              isSearchingOnline: ctrl.isSearchingOnline,
                              onlineError: ctrl.onlineError,
                              onlineNotFound: ctrl.onlineNotFound,
                              onTapSuggestion: _handleSuggestionTap,
                              onSearchOnline: _handleSearchOnline,
                            ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EmptyPrompt extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.menu_book_rounded,
              size: 56,
              color: colors.primary.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 16),
            Text(
              'Offline Thai ↔ English Dictionary',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Type any English or Thai word or phrase above. '
              'Language is detected automatically.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchResultsBody extends StatelessWidget {
  const _SearchResultsBody({
    required this.query,
    required this.suggestions,
    required this.hasExactMatch,
    required this.isSearchingOnline,
    required this.onlineError,
    required this.onlineNotFound,
    required this.onTapSuggestion,
    required this.onSearchOnline,
  });

  final String query;
  final List<SearchSuggestion> suggestions;
  final bool hasExactMatch;
  final bool isSearchingOnline;
  final String? onlineError;
  final bool onlineNotFound;
  final ValueChanged<SearchSuggestion> onTapSuggestion;
  final VoidCallback onSearchOnline;

  @override
  Widget build(BuildContext context) {
    final showOnlineCard = !hasExactMatch;

    if (suggestions.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: _OnlineFallbackCard(
          query: query,
          isSearchingOnline: isSearchingOnline,
          onlineError: onlineError,
          onlineNotFound: onlineNotFound,
          onSearchOnline: onSearchOnline,
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: suggestions.length + (showOnlineCard ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (context, index) {
        if (showOnlineCard && index == suggestions.length) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: _OnlineFallbackCard(
              query: query,
              isSearchingOnline: isSearchingOnline,
              onlineError: onlineError,
              onlineNotFound: onlineNotFound,
              onSearchOnline: onSearchOnline,
            ),
          );
        }

        final item = suggestions[index];
        return ListTile(
          title: Text(
            item.word,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: item.preview.isNotEmpty
              ? Text(
                  item.preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : null,
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => onTapSuggestion(item),
        );
      },
    );
  }
}

class _OnlineFallbackCard extends StatelessWidget {
  const _OnlineFallbackCard({
    required this.query,
    required this.isSearchingOnline,
    required this.onlineError,
    required this.onlineNotFound,
    required this.onSearchOnline,
  });

  final String query;
  final bool isSearchingOnline;
  final String? onlineError;
  final bool onlineNotFound;
  final VoidCallback onSearchOnline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.travel_explore_rounded,
              size: 36,
              color: colors.primary,
            ),
            const SizedBox(height: 10),
            Text(
              '"$query" was not found offline',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Search online for this word or phrase.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (onlineError != null) ...[
              const SizedBox(height: 12),
              Text(
                onlineError!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.error,
                ),
              ),
            ],
            if (onlineNotFound) ...[
              const SizedBox(height: 12),
              Text(
                'No online definition found for "$query".',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: isSearchingOnline ? null : onSearchOnline,
              icon: isSearchingOnline
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_download_outlined),
              label: Text(
                isSearchingOnline ? 'Searching online…' : 'Search online',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
