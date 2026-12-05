import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../models/track_filter.dart';
import '../state/playlist_query.dart';
import '../state/track_query.dart';
import '../widgets/add_songs_sheet.dart';
import '../widgets/playlist_cover.dart';
import '../widgets/empty_state.dart';
import '../widgets/filter_sheet.dart';
import '../widgets/query_action_row.dart';
import '../widgets/track_selection_bar.dart';
import '../widgets/track_tile.dart';
import 'edit_playlist_page.dart';

class PlaylistsPage extends StatefulWidget {
  const PlaylistsPage({
    super.key,
    required this.debounce,
    required this.active,
  });

  final Duration debounce;
  final bool active;

  @override
  State<PlaylistsPage> createState() => _PlaylistsPageState();
}

mixin _PlaylistSearch<T extends StatefulWidget> on State<T> {
  final _search = TextEditingController();
  Timer? _timer;
  String _query = '';

  Duration get _debounce;

  void _searchChanged(String value) {
    _timer?.cancel();
    if (value.isEmpty || _debounce == Duration.zero) {
      setState(() => _query = value);
    } else {
      _timer = Timer(_debounce, () => setState(() => _query = value));
    }
  }

  void _clearSearch() {
    _search.clear();
    _searchChanged('');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }
}

class _PlaylistsPageState extends State<PlaylistsPage>
    with _PlaylistSearch<PlaylistsPage> {
  PlaylistFilter _filter = const PlaylistFilter();

  @override
  Duration get _debounce => widget.debounce;
  String? _selectedId;

  void _back() => setState(() => _selectedId = null);

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final playlists = scope.playlists;
    return ListenableBuilder(
      listenable: Listenable.merge([playlists, scope.library]),
      builder: (context, _) {
        final selected = _selectedId == null
            ? null
            : playlists.byId(_selectedId!);
        return selected == null
            ? _list(context, scope)
            : _PlaylistDetail(
                key: ValueKey(selected.id),
                playlist: selected,
                debounce: widget.debounce,
                active: widget.active,
                onBack: _back,
              );
      },
    );
  }

  Widget _list(BuildContext context, AppScope scope) {
    final playlists = scope.playlists;
    final create = FilledButton.icon(
      key: const ValueKey('new-playlist'),
      onPressed: () => openPlaylistEditor(
        context,
        onSave: (edit) async {
          await playlists.createPlaylist(
            name: edit.name,

            coverBytes: edit.newCoverBytes,
            coverExtension: edit.newCoverExtension,
          );
        },
      ),
      icon: const Icon(Icons.add, size: 18),
      label: const Text('New playlist'),
    );

    final visible = queryPlaylists(
      playlists.displayedPlaylists,
      _query,
      _filter,
    );
    final layout = playlists.layout;
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.edge,
            AppSpacing.edge,
            AppSpacing.edge,
            AppSpacing.s,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: const Text('Playlists', style: pageTitle),
              ),

              const SizedBox(height: AppSpacing.s),
              Row(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 2 * kMinInteractiveDimension,
                    child: Semantics(
                      label: 'Playlist layout',
                      child: SegmentedButton<PlaylistLayout>(
                        key: const ValueKey('playlists-layout'),
                        showSelectedIcon: false,
                        expandedInsets: EdgeInsets.zero,
                        style: palette.searchActionStyle.copyWith(
                          backgroundColor: WidgetStateProperty.fromMap({
                            WidgetState.selected: Color.alphaBlend(
                              palette.playing,
                              palette.background,
                            ),
                            WidgetState.any: palette.background,
                          }),
                          foregroundColor: WidgetStatePropertyAll(
                            Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          visualDensity: VisualDensity.standard,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          iconSize: const WidgetStatePropertyAll(18.0),
                          padding: const WidgetStatePropertyAll(
                            EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                          ),
                        ),
                        segments: const [
                          ButtonSegment(
                            value: PlaylistLayout.list,
                            icon: SizedBox(
                              height: controlHeight,
                              child: Icon(Icons.view_list_rounded, size: 18),
                            ),
                            tooltip: 'List',
                          ),
                          ButtonSegment(
                            value: PlaylistLayout.grid,
                            icon: SizedBox(
                              height: controlHeight,
                              child: Icon(Icons.grid_view_rounded, size: 18),
                            ),
                            tooltip: 'Grid',
                          ),
                        ],
                        selected: {layout},
                        onSelectionChanged: (selection) {
                          FocusManager.instance.primaryFocus?.unfocus();
                          unawaited(playlists.setLayout(selection.single));
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s),
                  Flexible(child: create),
                ],
              ),
              const SizedBox(height: AppSpacing.s),
              QueryActionRow(
                keyPrefix: 'playlists',
                searchLabel: 'Search playlists',
                filterLabel: 'Filter playlists',
                sortLabel: 'Sort playlists',
                search: _search,
                onSearchChanged: _searchChanged,
                activeFilters: _filter.nonEmptyOnly ? 1 : 0,
                onFilter: () async {
                  final result = await showPlaylistFilters(
                    context,
                    _filter.nonEmptyOnly,
                  );
                  if (mounted && result != null) {
                    setState(
                      () => _filter = _filter.copyWith(nonEmptyOnly: result),
                    );
                  }
                },
                sorts: {
                  for (final sort in PlaylistSort.values) sort: sort.label,
                },
                sort: _filter.sort,
                descending: _filter.descending,
                onSort: (sort, descending) => setState(
                  () => _filter = _filter.copyWith(
                    sort: sort,
                    descending: descending,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? _noMatches(
                  title: 'No matching playlists',
                  clearSearch: _query.trim().isNotEmpty ? _clearSearch : null,
                  clearFilters: _filter.nonEmptyOnly
                      ? () => setState(
                          () => _filter = _filter.copyWith(nonEmptyOnly: false),
                        )
                      : null,
                )
              : AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  switchInCurve: Curves.easeInOut,
                  switchOutCurve: Curves.easeInOut,
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final child in previous)
                        ExcludeSemantics(
                          child: ExcludeFocus(
                            child: IgnorePointer(child: child),
                          ),
                        ),
                      ?current,
                    ],
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(layout),
                    child: switch (layout) {
                      PlaylistLayout.list => _listRows(scope, visible),
                      PlaylistLayout.grid => _grid(scope, visible),
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _listRows(AppScope scope, List<Playlist> all) {
    final playlists = scope.playlists;
    return ListView.builder(
      key: const PageStorageKey('playlists-list'),
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: all.length,
      itemBuilder: (context, index) {
        final item = all[index];
        final summary = _summary(playlists.tracksOf(item));
        return ListTile(
          key: ValueKey('playlist-row-${item.id}'),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.edge,
            vertical: AppSpacing.xs,
          ),
          leading: PlaylistCover(
            key: ValueKey('playlist-cover-${item.id}'),
            playlist: item,
            size: 48,
          ),
          title: Text(
            item.name,
            style: titleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            summary,
            style: context.metaText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Icon(
            Icons.chevron_right,
            color: context.palette.muted,
            size: 21,
          ),
          onTap: () => setState(() => _selectedId = item.id),
        );
      },
    );
  }

  Widget _grid(AppScope scope, List<Playlist> all) => LayoutBuilder(
    builder: (context, constraints) {
      final playlists = scope.playlists;
      final columns = switch (constraints.maxWidth) {
        < 640 => 2,
        < 900 => 3,
        _ => 4,
      };
      final itemWidth =
          (constraints.maxWidth -
              AppSpacing.edge * 2 -
              AppSpacing.m * (columns - 1)) /
          columns;
      return GridView.builder(
        key: const PageStorageKey('playlists-grid'),
        primary: false,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.edge,
          AppSpacing.xs,
          AppSpacing.edge,
          AppSpacing.edge,
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: AppSpacing.m,
          mainAxisSpacing: AppSpacing.m,
          mainAxisExtent: itemWidth + 64,
        ),
        itemCount: all.length,
        itemBuilder: (context, index) {
          final item = all[index];
          final tracks = playlists.tracksOf(item);
          final summary = _summary(tracks);
          return _PlaylistCard(
            key: ValueKey('playlist-card-${item.id}'),
            playlist: item,
            summary: summary,
            onTap: () => setState(() => _selectedId = item.id),
          );
        },
      );
    },
  );
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    super.key,
    required this.playlist,
    required this.summary,
    required this.onTap,
  });

  final Playlist playlist;
  final String summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: AppRadius.standard,
    overlayColor: context.palette.inkOverlay,
    onTap: onTap,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) => PlaylistCover(
            key: ValueKey('playlist-card-cover-${playlist.id}'),
            playlist: playlist,
            size: constraints.maxWidth,
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        Text(
          playlist.name,
          style: titleText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          summary,
          style: context.metaText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );
}

class _PlaylistDetail extends StatefulWidget {
  const _PlaylistDetail({
    super.key,
    required this.playlist,
    required this.debounce,
    required this.onBack,
    required this.active,
  });

  final Playlist playlist;
  final Duration debounce;
  final VoidCallback onBack;
  final bool active;

  @override
  State<_PlaylistDetail> createState() => _PlaylistDetailState();
}

class _PlaylistDetailState extends State<_PlaylistDetail>
    with _PlaylistSearch<_PlaylistDetail> {
  TrackFilter _filter = const TrackFilter();
  bool _showQuery = false;

  final _selectedIds = <String>{};
  bool _removing = false;

  void _back() {
    if (_removing) return;
    if (_selectedIds.isEmpty) {
      widget.onBack();
    } else {
      setState(_selectedIds.clear);
    }
  }

  @override
  void didUpdateWidget(_PlaylistDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selectedIds.retainAll(widget.playlist.trackIds);
    if (!widget.active) _selectedIds.clear();
  }

  void _toggleSelected(String id) {
    if (_removing) return;
    setState(() {
      if (!_selectedIds.add(id)) _selectedIds.remove(id);
    });
  }

  Future<void> _removeSelected() async {
    if (_removing || playlist.isSystem || _selectedIds.isEmpty) return;
    final playlists = AppScope.of(context).playlists;
    final ids = _selectedIds.toSet();
    final id = playlist.id;
    final confirmed = await showDialog<bool>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => AlertDialog(
        title: const Text('Remove from playlist?'),
        content: Text(
          'Remove ${countLabel(ids.length, 'song')} from this playlist?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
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
    if (!mounted || confirmed != true) return;
    setState(() => _removing = true);
    var removed = false;
    try {
      await playlists.removePlaylistTracks(id, ids);
      removed = true;
    } catch (_) {
      playlists.reportWarning(
        'The selected songs could not be removed from the playlist.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _removing = false;
          if (removed) _selectedIds.clear();
        });
      }
    }
  }

  Playlist get playlist => widget.playlist;

  @override
  Duration get _debounce => widget.debounce;

  Future<void> _edit(BuildContext context) {
    final playlists = AppScope.of(context).playlists;
    return openPlaylistEditor(
      context,
      playlist: playlist,
      onSave: (edit) => playlists.updatePlaylist(
        playlist.id,
        name: edit.name,

        newCoverBytes: edit.newCoverBytes,
        newCoverExtension: edit.newCoverExtension,
        removeCover: edit.removeCover,
      ),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final playlists = AppScope.of(context).playlists;
    final confirmed = await showDialog<bool>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => AlertDialog(
        title: const Text('Delete playlist?'),
        content: Text(
          'Delete “${playlist.name}”? The songs stay in your library.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: context.palette.destructiveTextButtonStyle,
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await playlists.deletePlaylist(playlist.id);
      if (context.mounted) widget.onBack();
    } catch (_) {
      playlists.reportWarning('The playlist could not be deleted.');
    }
  }

  Future<void> _addSongs(BuildContext context) async {
    final playlists = AppScope.of(context).playlists;
    final selected = await showAddSongsSheet(
      context,
      existingTrackIds: playlist.trackIds.toSet(),
      debounce: _debounce,
    );
    if (selected == null || selected.isEmpty) return;
    try {
      await playlists.addTracks(playlist.id, selected);
    } catch (_) {
      playlists.reportWarning('The songs could not be added to the playlist.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final allTracks = scope.playlists.tracksOf(playlist);
    final tracks = queryTracks(allTracks, _query, _filter);
    final size = MediaQuery.sizeOf(context);
    final coverSize = size.width < 480 || size.height < 650 ? 72.0 : 96.0;

    void play(Track track, {bool shuffle = false}) => unawaited(
      scope.player.playTrack(
        track,
        sourceQueue: tracks,
        queueTitle: 'Playlist: ${playlist.name}',
        shuffle: shuffle,
      ),
    );

    final playFirst = tracks.isEmpty ? null : () => play(tracks.first);
    const playIcon = Icon(Icons.play_arrow_rounded, size: 18);
    const playLabel = Text('Play');

    final selecting = _selectedIds.isNotEmpty;
    final scroll = CustomScrollView(
      key: const ValueKey('playlist-detail-scroll'),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.edge),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Back to playlists',
                      icon: const Icon(Icons.arrow_back_rounded, size: 20),
                      onPressed: _back,
                    ),
                    const SizedBox(width: AppSpacing.s),
                    Expanded(
                      child: Text(
                        playlist.isSystem ? 'FAVORITES' : 'PLAYLIST',
                        style: context.sectionText,
                      ),
                    ),
                    if (playlist.isSystem)
                      ExcludeSemantics(
                        child: Icon(
                          Icons.favorite_rounded,
                          size: 18,
                          color: context.palette.muted,
                        ),
                      )
                    else ...[
                      IconButton(
                        key: const ValueKey('playlist-edit'),
                        tooltip: 'Edit playlist',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: () => _edit(context),
                      ),
                      IconButton(
                        key: const ValueKey('playlist-delete'),
                        tooltip: 'Delete playlist',
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: () => _delete(context),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: AppSpacing.m),
                Row(
                  children: [
                    PlaylistCover(
                      key: const ValueKey('playlist-detail-cover'),
                      playlist: playlist,
                      size: coverSize,
                    ),
                    const SizedBox(width: AppSpacing.m),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              playlist.name,
                              style: pageTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),

                          const SizedBox(height: AppSpacing.xs),
                          Text(_summary(allTracks), style: context.metaText),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.m),
                Wrap(
                  spacing: AppSpacing.s,
                  runSpacing: AppSpacing.s,
                  children: [
                    FilledButton.icon(
                      onPressed: playFirst,
                      icon: playIcon,
                      label: playLabel,
                    ),
                    OutlinedButton.icon(
                      onPressed: tracks.isEmpty
                          ? null
                          : () => play(tracks.first, shuffle: true),
                      icon: const Icon(Icons.shuffle_rounded, size: 18),
                      label: const Text('Shuffle'),
                    ),
                    if (!playlist.isSystem)
                      IconButton(
                        key: const ValueKey('playlist-add-songs'),
                        tooltip: 'Add songs',
                        onPressed: () => _addSongs(context),
                        icon: const Icon(Icons.add_rounded, size: 20),
                        style: context.palette.searchActionStyle,
                      ),
                    DetailSearchToggle(
                      key: const ValueKey('playlist-detail-search-toggle'),
                      expanded: _showQuery,
                      onPressed: () {
                        if (_showQuery) {
                          FocusManager.instance.primaryFocus?.unfocus();
                        }
                        setState(() => _showQuery = !_showQuery);
                      },
                    ),
                  ],
                ),
                if (_showQuery) ...[
                  const SizedBox(height: AppSpacing.m),
                  QueryActionRow(
                    keyPrefix: 'playlist-detail',
                    searchLabel: 'Search playlist tracks',
                    filterLabel: 'Filter playlist tracks',
                    sortLabel: 'Sort tracks',
                    search: _search,
                    onSearchChanged: _searchChanged,
                    activeFilters: _filter.activeCount,
                    onFilter: () async {
                      final genres =
                          allTracks.map((track) => track.genre).toSet().toList()
                            ..sort(compareLabels);
                      final artists =
                          allTracks
                              .map((track) => track.artist)
                              .toSet()
                              .toList()
                            ..sort(compareLabels);
                      final result = await showTrackFilters(
                        context,
                        _filter,
                        genres,
                        artists,
                      );
                      if (mounted && result != null) {
                        setState(() => _filter = result);
                      }
                    },
                    sorts: {
                      for (final sort in TrackSort.values) sort: sort.label,
                    },
                    sort: _filter.sort,
                    descending: _filter.descending,
                    onSort: (sort, descending) => setState(
                      () => _filter = _filter.copyWith(
                        sort: sort,
                        descending: descending,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (allTracks.isEmpty)
          SliverToBoxAdapter(
            child: playlist.isSystem
                ? const EmptyState(
                    icon: Icons.favorite_border_rounded,
                    title: 'No favorites yet',
                    message: 'Tap the heart on any song to keep it here.',
                  )
                : const EmptyState(
                    icon: Icons.music_note_rounded,
                    title: 'This playlist is empty',
                    message: 'Add songs from your library.',
                  ),
          )
        else if (tracks.isEmpty)
          SliverToBoxAdapter(
            child: _noMatches(
              title: 'No matching tracks',
              clearSearch: _query.trim().isNotEmpty ? _clearSearch : null,
              clearFilters: _filter.activeCount == 0
                  ? null
                  : () => setState(
                      () => _filter = TrackFilter(
                        sort: _filter.sort,
                        descending: _filter.descending,
                      ),
                    ),
            ),
          )
        else
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              final track = tracks[index];
              return TrackTile(
                key: ValueKey(track.id),
                track: track,
                onPlay: () => play(track),
                selectionMode: selecting,
                selected: _selectedIds.contains(track.id),
                onSelect: () => _toggleSelected(track.id),
                onLongSelect: playlist.isSystem
                    ? null
                    : () => _toggleSelected(track.id),
                removeLabel: 'Remove from playlist',
                showRemove: !playlist.isSystem,
                onRemove: playlist.isSystem
                    ? null
                    : () async {
                        try {
                          await scope.playlists.removeTrack(
                            playlist.id,
                            track.id,
                          );
                        } catch (_) {
                          scope.playlists.reportWarning(
                            'The song could not be removed from the playlist.',
                          );
                        }
                      },
              );
            },
          ),
      ],
    );
    return PopScope(
      canPop: !widget.active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.active) _back();
      },
      child: Column(
        children: [
          Expanded(child: scroll),
          TrackSelectionBar(
            barKey: const ValueKey('playlist-selection-bar'),
            count: _selectedIds.length,
            busy: _removing,
            actions: [
              IconButton(
                key: const ValueKey('playlist-selection-cancel'),
                tooltip: 'Cancel selection',
                style: context.palette.searchActionStyle,
                onPressed: _removing ? null : _back,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
              IconButton(
                key: const ValueKey('playlist-selection-remove'),
                tooltip: 'Remove from playlist',
                style: context.palette.destructiveIconButtonStyle,
                onPressed: _removing || _selectedIds.isEmpty
                    ? null
                    : _removeSelected,
                icon: const Icon(Icons.remove_circle_outline_rounded, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _noMatches({
  required String title,
  VoidCallback? clearSearch,
  VoidCallback? clearFilters,
}) => EmptyState(
  icon: Icons.search_off,
  title: title,
  message: 'Try a different search or change your filters.',
  actions: [
    if (clearSearch != null)
      TextButton(onPressed: clearSearch, child: const Text('Clear search')),
    if (clearFilters != null)
      TextButton(onPressed: clearFilters, child: const Text('Clear filters')),
  ],
);

String _summary(List<Track> tracks) {
  final duration = tracks.fold(
    Duration.zero,
    (sum, track) => sum + track.duration,
  );
  return '${countLabel(tracks.length, 'track')} · ${listeningTime(duration)}';
}
