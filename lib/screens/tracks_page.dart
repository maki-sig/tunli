import 'dart:async';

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

class TracksPage extends StatefulWidget {
  const TracksPage({
    super.key,
    required this.debounce,
    required this.openImport,
  });

  final Duration debounce;
  final VoidCallback openImport;

  @override
  State<TracksPage> createState() => _TracksPageState();
}

class _TracksPageState extends State<TracksPage> {
  final _search = TextEditingController();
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
    _timer?.cancel();
    if (value.isEmpty || widget.debounce == Duration.zero) {
      setState(() => _query = value);
    } else {
      _timer = Timer(widget.debounce, () => setState(() => _query = value));
    }
  }

  void _clearSearch() {
    _search.clear();
    _searchChanged('');
  }

  void _setFilter(TrackFilter filter) => setState(() => _filter = filter);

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
        void play(Track track, {bool? shuffle}) => unawaited(
          scope.player.playTrack(
            track,
            sourceQueue: tracks,
            queueTitle: 'Tracks',
            shuffle: shuffle,
          ),
        );

        return LayoutBuilder(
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
                        Row(
                          children: [
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Semantics(
                                  header: true,
                                  child: const Text('Tracks', style: pageTitle),
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.s),
                            OutlinedButton(
                              onPressed: tracks.isEmpty
                                  ? null
                                  : () => play(tracks.first, shuffle: false),
                              child: const Text('Play all'),
                            ),
                            IconButton(
                              tooltip: 'Shuffle tracks',
                              icon: const Icon(Icons.shuffle_rounded, size: 22),
                              onPressed: tracks.isEmpty
                                  ? null
                                  : () => play(tracks.first, shuffle: true),
                            ),
                          ],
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
                        tooltip: 'Filter and sort tracks',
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
                          message:
                              'Try a different search or change your filters.',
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
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
