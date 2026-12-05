import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/track.dart';
import '../models/track_filter.dart';
import '../models/track_group.dart';
import '../state/track_query.dart';
import '../widgets/artwork.dart';
import '../widgets/empty_state.dart';
import '../widgets/filter_sheet.dart';
import '../widgets/query_action_row.dart';
import '../widgets/track_tile.dart';

class GroupDetailPage extends StatefulWidget {
  const GroupDetailPage({
    super.key,
    required this.group,
    required this.debounce,
    required this.onBack,
  });

  final TrackGroup group;
  final Duration debounce;
  final VoidCallback onBack;

  @override
  State<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends State<GroupDetailPage> {
  final _search = TextEditingController();
  Timer? _timer;
  String _query = '';
  late TrackFilter _filter = TrackFilter(
    sort: widget.group.kind == GroupKind.album
        ? TrackSort.album
        : TrackSort.title,
  );
  bool _showQuery = false;
  (TrackGroup, String, TrackFilter)? _cachedQuery;
  List<Track> _cachedTracks = const [];

  List<Track> _tracksFor(TrackGroup group) {
    final key = (group, _query, _filter);
    if (_cachedQuery != key) {
      _cachedTracks = queryTracks(group.tracks, _query, _filter);
      _cachedQuery = key;
    }
    return _cachedTracks;
  }

  void _searchChanged(String value) {
    _timer?.cancel();
    if (value.isEmpty || widget.debounce == Duration.zero) {
      setState(() => _query = value);
    } else {
      _timer = Timer(widget.debounce, () => setState(() => _query = value));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final player = AppScope.of(context).player;
    final tracks = _tracksFor(group);
    void play(Track track, {bool? shuffle}) => unawaited(
      player.playTrack(
        track,
        sourceQueue: tracks,
        queueTitle: '${group.kind.label}: ${group.name}',
        shuffle: shuffle,
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 325;
        return CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(
                      left: AppSpacing.s,
                      right: AppSpacing.m,
                      top: AppSpacing.s,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Back to library',
                          onPressed: widget.onBack,
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                        Expanded(
                          child: Text(
                            group.kind.label.toUpperCase(),
                            style: context.sectionText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!compact)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.edge,
                        AppSpacing.s,
                        AppSpacing.edge,
                        AppSpacing.m,
                      ),
                      child: Row(
                        children: [
                          if (group.kind == GroupKind.album &&
                              group.tracks.isNotEmpty) ...[
                            Artwork(
                              label: group.name,
                              size: 64,
                              path: group.tracks.first.artPath,
                            ),
                            const SizedBox(width: AppSpacing.m),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    group.name,
                                    style: pageTitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  '${countLabel(group.tracks.length, 'track')} · ${listeningTime(group.duration)}',
                                  style: context.metaText.copyWith(
                                    fontFeatures: tabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.edge,
                      0,
                      AppSpacing.edge,
                      AppSpacing.s,
                    ),
                    child: Wrap(
                      spacing: AppSpacing.s,
                      runSpacing: AppSpacing.s,
                      children: [
                        FilledButton.icon(
                          icon: const Icon(Icons.play_arrow_rounded, size: 20),
                          label: const Text('Play'),
                          onPressed: tracks.isEmpty
                              ? null
                              : () => play(tracks.first, shuffle: false),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.shuffle_rounded, size: 18),
                          label: const Text('Shuffle'),
                          onPressed: tracks.isEmpty
                              ? null
                              : () => play(tracks.first, shuffle: true),
                        ),
                        DetailSearchToggle(
                          key: const ValueKey('group-detail-search-toggle'),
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
                  ),
                  if (_showQuery)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.edge,
                        AppSpacing.xs,
                        AppSpacing.edge,
                        AppSpacing.m,
                      ),
                      child: QueryActionRow(
                        keyPrefix: 'group-detail',
                        searchLabel: 'Search group tracks',
                        filterLabel: 'Filter group tracks',
                        sortLabel: 'Sort group tracks',
                        search: _search,
                        onSearchChanged: _searchChanged,
                        activeFilters: _filter.activeCount,
                        onFilter: () async {
                          final genres =
                              group.tracks
                                  .map((track) => track.genre)
                                  .toSet()
                                  .toList()
                                ..sort(compareLabels);
                          final artists =
                              group.tracks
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
                          for (final sort in TrackSort.values)
                            sort:
                                sort == TrackSort.album &&
                                    group.kind == GroupKind.album
                                ? 'Track number'
                                : sort.label,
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
                    ),
                  const SizedBox(height: AppSpacing.s),
                ],
              ),
            ),
            if (tracks.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.search_off,
                  title: 'No matching tracks',
                  message: 'Try a different search or change your filters.',
                  actions: [
                    if (_query.trim().isNotEmpty)
                      FilledButton(
                        onPressed: () {
                          _search.clear();
                          _searchChanged('');
                        },
                        child: const Text('Clear search'),
                      ),
                    if (_filter.activeCount > 0)
                      TextButton(
                        onPressed: () => setState(
                          () => _filter = TrackFilter(
                            sort: _filter.sort,
                            descending: _filter.descending,
                          ),
                        ),
                        child: const Text('Clear filters'),
                      ),
                  ],
                ),
              )
            else
              SliverList.builder(
                itemCount: tracks.length,
                itemBuilder: (context, index) => TrackTile(
                  key: ValueKey(tracks[index].id),
                  track: tracks[index],
                  onPlay: () => play(tracks[index]),
                ),
              ),
          ],
        );
      },
    );
  }
}
