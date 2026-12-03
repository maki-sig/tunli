import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../widgets/add_songs_sheet.dart';
import '../widgets/playlist_cover.dart';
import '../widgets/empty_state.dart';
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

class _PlaylistsPageState extends State<PlaylistsPage> {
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
        return PopScope(
          canPop: !widget.active || selected == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && widget.active && selected != null) _back();
          },
          child: selected == null
              ? _list(context, scope)
              : _PlaylistDetail(
                  key: ValueKey(selected.id),
                  playlist: selected,
                  debounce: widget.debounce,
                  onBack: _back,
                ),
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
            description: edit.description,
            coverBytes: edit.newCoverBytes,
            coverExtension: edit.newCoverExtension,
          );
        },
      ),
      icon: const Icon(Icons.add, size: 18),
      label: const Text('New playlist'),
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
                mainAxisAlignment: MainAxisAlignment.end,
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
            ],
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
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
                    child: ExcludeFocus(child: IgnorePointer(child: child)),
                  ),
                ?current,
              ],
            ),
            child: KeyedSubtree(
              key: ValueKey(layout),
              child: switch (layout) {
                PlaylistLayout.list => _listRows(scope),
                PlaylistLayout.grid => _grid(scope),
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _listRows(AppScope scope) {
    final playlists = scope.playlists;
    final all = playlists.displayedPlaylists;
    return ListView.builder(
      key: const PageStorageKey('playlists-list'),
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: all.length,
      itemBuilder: (context, index) {
        final item = all[index];
        final summary = [
          _summary(playlists.tracksOf(item)),
          if (item.description.isNotEmpty) item.description,
        ].join(' · ');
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

  Widget _grid(AppScope scope) => LayoutBuilder(
    builder: (context, constraints) {
      final playlists = scope.playlists;
      final all = playlists.displayedPlaylists;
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
          final summary = item.description.isEmpty
              ? _summary(tracks)
              : '${countLabel(tracks.length, 'track')} · ${item.description}';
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

class _PlaylistDetail extends StatelessWidget {
  const _PlaylistDetail({
    super.key,
    required this.playlist,
    required this.debounce,
    required this.onBack,
  });

  final Playlist playlist;
  final Duration debounce;
  final VoidCallback onBack;

  Future<void> _edit(BuildContext context) {
    final playlists = AppScope.of(context).playlists;
    return openPlaylistEditor(
      context,
      playlist: playlist,
      onSave: (edit) => playlists.updatePlaylist(
        playlist.id,
        name: edit.name,
        description: edit.description,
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
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await playlists.deletePlaylist(playlist.id);
      if (context.mounted) onBack();
    } catch (_) {
      playlists.reportWarning('The playlist could not be deleted.');
    }
  }

  Future<void> _addSongs(BuildContext context) async {
    final playlists = AppScope.of(context).playlists;
    final selected = await showAddSongsSheet(
      context,
      existingTrackIds: playlist.trackIds.toSet(),
      debounce: debounce,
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
    final tracks = scope.playlists.tracksOf(playlist);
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

    final add = OutlinedButton.icon(
      key: const ValueKey('playlist-add-songs'),
      onPressed: () => _addSongs(context),
      icon: const Icon(Icons.add, size: 18),
      label: const Text('Add songs'),
    );
    return CustomScrollView(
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
                      onPressed: onBack,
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
                          if (playlist.description.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              playlist.description,
                              style: context.metaText,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          const SizedBox(height: AppSpacing.xs),
                          Text(_summary(tracks), style: context.metaText),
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
                      onPressed: tracks.isEmpty
                          ? null
                          : () => play(tracks.first),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Play'),
                    ),
                    OutlinedButton.icon(
                      onPressed: tracks.isEmpty
                          ? null
                          : () => play(tracks.first, shuffle: true),
                      icon: const Icon(Icons.shuffle_rounded, size: 18),
                      label: const Text('Shuffle'),
                    ),
                    if (!playlist.isSystem) add,
                  ],
                ),
              ],
            ),
          ),
        ),
        if (tracks.isEmpty)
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
        else
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              final track = tracks[index];
              return TrackTile(
                key: ValueKey(track.id),
                track: track,
                onPlay: () => play(track),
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
  }
}

String _summary(List<Track> tracks) {
  final duration = tracks.fold(
    Duration.zero,
    (sum, track) => sum + track.duration,
  );
  return '${countLabel(tracks.length, 'track')} · ${listeningTime(duration)}';
}
