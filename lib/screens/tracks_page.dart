import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/track.dart';
import '../models/track_filter.dart';
import '../models/track_group.dart';
import '../state/library_controller.dart';
import '../state/track_query.dart';
import '../widgets/empty_state.dart';
import '../widgets/filter_sheet.dart';
import '../widgets/search_field.dart';
import '../widgets/track_tile.dart';

enum _SortAction { toggleDescending }

class TracksPage extends StatefulWidget {
  const TracksPage({
    super.key,
    required this.active,
    required this.debounce,
    required this.openImport,
  });

  final bool active;
  final Duration debounce;
  final VoidCallback openImport;

  @override
  State<TracksPage> createState() => _TracksPageState();
}

class _TracksPageState extends State<TracksPage> {
  final _search = TextEditingController();
  final _selectedIds = <String>{};
  bool _confirmingRemoval = false;
  bool _removing = false;
  Timer? _timer;
  String _query = '';
  TrackFilter _filter = const TrackFilter();
  (LibraryController, int, String, TrackFilter)? _cachedQuery;
  ({List<Track> tracks, Duration time}) _cachedResults = (
    tracks: const [],
    time: Duration.zero,
  );

  ({List<Track> tracks, Duration time}) _tracksFor(LibraryController library) {
    final key = (library, library.revision, _query, _filter);
    if (_cachedQuery != key) {
      final tracks = queryTracks(library.tracks, _query, _filter);
      _cachedResults = (
        tracks: tracks,
        time: tracks.fold(Duration.zero, (sum, track) => sum + track.duration),
      );
      _cachedQuery = key;
    }
    return _cachedResults;
  }

  void _searchChanged(String value) {
    _cancelSelection();
    _timer?.cancel();
    void apply() {
      setState(() {
        _selectedIds.clear();
        _query = value;
      });
    }

    if (value.isEmpty || widget.debounce == Duration.zero) {
      apply();
    } else {
      _timer = Timer(widget.debounce, apply);
    }
  }

  void _clearSearch() {
    _search.clear();
    _searchChanged('');
  }

  void _setFilter(TrackFilter filter) => setState(() {
    _selectedIds.clear();
    _filter = filter;
  });

  void _startSelection(String id) {
    if (_removing || !widget.active) return;
    unawaited(HapticFeedback.mediumImpact());
    setState(
      () => _selectedIds
        ..clear()
        ..add(id),
    );
  }

  void _toggleSelection(String id) {
    if (_removing || !widget.active) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      if (!_selectedIds.add(id)) _selectedIds.remove(id);
    });
  }

  void _cancelSelection() {
    if (_removing || _selectedIds.isEmpty) return;
    setState(_selectedIds.clear);
  }

  Future<void> _removeSelected(LibraryController library) async {
    if (_confirmingRemoval || _removing || !widget.active) return;
    final tracks = [for (final id in _selectedIds) ?library.byId(id)];
    if (tracks.isEmpty) return;

    _confirmingRemoval = true;
    final bool? confirmed;
    try {
      confirmed = await _confirmRemoval(tracks);
    } finally {
      _confirmingRemoval = false;
    }
    if (!mounted || !widget.active || confirmed != true) return;
    final ids = [
      for (final track in tracks)
        if (_selectedIds.contains(track.id) && library.byId(track.id) != null)
          track.id,
    ];
    if (ids.isEmpty) return;

    setState(() => _removing = true);
    try {
      await library.removeMany(ids);
      if (mounted) setState(_selectedIds.clear);
    } catch (_) {
      if (mounted) {
        library.reportWarning('The selected songs could not be removed.');
      }
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  Future<bool?> _confirmRemoval(List<Track> tracks) {
    final single = tracks.length == 1;
    final subject = single
        ? '“${tracks.single.title}”'
        : countLabel(tracks.length, 'song');
    return showDialog<bool>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        title: Text(single ? 'Remove track?' : 'Remove songs?'),
        content: Text('Remove $subject from your Tunli library?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: context.palette.destructiveTextButtonStyle,
            child: const Text('Remove'),
          ),
        ],
      ),
    );
  }

  @override
  void didUpdateWidget(TracksPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active && oldWidget.active) _selectedIds.clear();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.library,
      builder: (context, _) {
        final library = scope.library;
        final (:tracks, :time) = _tracksFor(library);
        final selectedIds = _selectedIds
            .where((id) => library.byId(id) != null)
            .toSet();
        final selecting = selectedIds.isNotEmpty;
        void play(Track track, {bool? shuffle}) => unawaited(
          scope.player.playTrack(
            track,
            sourceQueue: tracks,
            queueTitle: 'Tracks',
            shuffle: shuffle,
          ),
        );

        return PopScope(
          canPop: !(widget.active && selecting),
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && widget.active && selecting) _cancelSelection();
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxHeight < 300;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!compact)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.edge,
                        AppSpacing.edge,
                        AppSpacing.edge,
                        AppSpacing.m,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: const Text(
                              'Tracks',
                              style: pageTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            '${countLabel(tracks.length, 'song')} · ${listeningTime(time)}',
                            style: context.metaText.copyWith(
                              fontFeatures: tabularFigures,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.edge,
                      vertical: AppSpacing.xs,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: SearchField(
                            key: const ValueKey('tracks-search'),
                            controller: _search,
                            label: 'Search tracks',
                            onChanged: _searchChanged,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.s),
                        IconButton(
                          key: const ValueKey('tracks-filter'),
                          style: context.palette.searchActionStyle,
                          tooltip: 'Filter tracks',
                          icon: Badge(
                            isLabelVisible: _filter.activeCount > 0,
                            backgroundColor: context.palette.primary,
                            textColor: context.palette.background,
                            label: Text('${_filter.activeCount}'),
                            child: const Icon(Icons.tune_rounded, size: 21),
                          ),
                          onPressed: () async {
                            final result = await showTrackFilters(
                              context,
                              _filter,
                              library
                                  .groups(GroupKind.genre)
                                  .map((group) => group.name)
                                  .toList(),
                              library
                                  .groups(GroupKind.artist)
                                  .map((group) => group.name)
                                  .toList(),
                            );
                            if (mounted && result != null) {
                              _setFilter(result);
                            }
                          },
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        PopupMenuButton<Object>(
                          key: const ValueKey('tracks-sort'),
                          tooltip: 'Sort tracks',
                          icon: const Icon(Icons.sort_rounded, size: 21),
                          style: context.palette.searchActionStyle,
                          padding: EdgeInsets.zero,
                          popUpAnimationStyle: modalAnimation(context),
                          onSelected: (choice) => _setFilter(switch (choice) {
                            final TrackSort sort => _filter.copyWith(
                              sort: sort,
                              descending: _filter.descending,
                            ),
                            _ => _filter.copyWith(
                              descending: !_filter.descending,
                            ),
                          }),
                          itemBuilder: (_) => [
                            for (final sort in TrackSort.values)
                              CheckedPopupMenuItem(
                                value: sort,
                                checked: _filter.sort == sort,
                                child: Text(sort.label),
                              ),
                            const PopupMenuDivider(),
                            CheckedPopupMenuItem(
                              value: _SortAction.toggleDescending,
                              checked: _filter.descending,
                              child: const Text('Descending'),
                            ),
                          ],
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        IconButton(
                          key: const ValueKey('tracks-shuffle'),
                          style: context.palette.searchActionStyle,
                          tooltip: 'Shuffle tracks',
                          icon: const Icon(Icons.shuffle_rounded, size: 21),
                          onPressed: tracks.isEmpty
                              ? null
                              : () => play(tracks.first, shuffle: true),
                        ),
                      ],
                    ),
                  ),
                  if (!compact)
                    ActiveTrackFilters(filter: _filter, onChange: _setFilter),
                  const SizedBox(height: AppSpacing.s),
                  Expanded(
                    child: library.tracks.isEmpty
                        ? EmptyState(
                            icon: Icons.music_note_outlined,
                            title: 'No tracks yet',
                            message: 'Import audio files to start listening.',
                            actions: [
                              FilledButton(
                                onPressed: widget.openImport,
                                child: const Text('Import music'),
                              ),
                            ],
                          )
                        : tracks.isEmpty
                        ? EmptyState(
                            icon: Icons.search_off,
                            title: _query.trim().isEmpty
                                ? 'No matching tracks'
                                : 'Nothing matches “${_query.trim()}”',
                            message: 'Try a different search or change your filters.',
                            actions: [
                              if (_query.isNotEmpty)
                                FilledButton(
                                  onPressed: _clearSearch,
                                  child: const Text('Clear search'),
                                )
                              else if (_filter.activeCount > 0)
                                FilledButton(
                                  onPressed: () => _setFilter(
                                    TrackFilter(
                                      sort: _filter.sort,
                                      descending: _filter.descending,
                                    ),
                                  ),
                                  child: const Text('Clear filters'),
                                ),
                            ],
                          )
                        : ListView.builder(
                            key: const PageStorageKey('tracks'),
                            itemCount: tracks.length,
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            itemBuilder: (context, index) => TrackTile(
                              key: ValueKey(tracks[index].id),
                              track: tracks[index],
                              onPlay: () => play(tracks[index]),
                              selectionMode: selecting,
                              selected: selectedIds.contains(tracks[index].id),
                              onSelect: () =>
                                  _toggleSelection(tracks[index].id),
                              onLongSelect: () =>
                                  _startSelection(tracks[index].id),
                            ),
                          ),
                  ),
                  _selectionBar(selectedIds, library),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _selectionBar(Set<String> selectedIds, LibraryController library) {
    final palette = context.palette;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.bottomCenter,
        child: child,
      ),
      child: selectedIds.isEmpty && !_removing
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.m,
                AppSpacing.xs,
                AppSpacing.m,
                AppSpacing.s,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Material(
                    key: const ValueKey('tracks-selection-bar'),
                    color: palette.raised,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadius.standard,
                      side: BorderSide(color: palette.lineStrong),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_removing) const LinearProgressIndicator(),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 58),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.m,
                              vertical: AppSpacing.xs,
                            ),
                            child: Center(
                              child: OverflowBar(
                                alignment: MainAxisAlignment.spaceBetween,
                                overflowAlignment: OverflowBarAlignment.end,
                                spacing: AppSpacing.s,
                                overflowSpacing: AppSpacing.xs,
                                children: [
                                  Text(
                                    _removing
                                        ? 'Removing…'
                                        : '${countLabel(selectedIds.length, 'song')} selected',
                                    style: context.metaText.copyWith(
                                      fontFeatures: tabularFigures,
                                    ),
                                  ),
                                  Wrap(
                                    spacing: AppSpacing.s,
                                    runSpacing: AppSpacing.xs,
                                    children: [
                                      OutlinedButton(
                                        key: const ValueKey(
                                          'tracks-selection-cancel',
                                        ),
                                        onPressed: _removing
                                            ? null
                                            : _cancelSelection,
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        key: const ValueKey(
                                          'tracks-selection-remove',
                                        ),
                                        onPressed: _removing
                                            ? null
                                            : () => _removeSelected(library),
                                        child: const Text('Remove'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
