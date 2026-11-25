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
import '../widgets/search_field.dart';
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
  TrackSort? _sort;
  (TrackGroup, String, TrackSort)? _cachedQuery;
  List<Track> _cachedTracks = const [];

  List<Track> _tracksFor(TrackGroup group) {
    final sort =
        _sort ??
        (group.kind == GroupKind.album ? TrackSort.album : TrackSort.title);
    final key = (group, _query, sort);
    if (_cachedQuery != key) {
      _cachedTracks = queryTracks(
        group.tracks,
        _query,
        TrackFilter(sort: sort),
      );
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
    final showSearch = group.tracks.length > 8 || _search.text.isNotEmpty;
    final sortMenu = PopupMenuButton<TrackSort>(
      tooltip: 'Sort group tracks',
      popUpAnimationStyle: modalAnimation(context),
      style: showSearch ? context.palette.searchActionStyle : null,
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.sort_rounded, size: 21),
      initialValue: _sort,
      onSelected: (sort) => setState(() => _sort = sort),
      itemBuilder: (context) => [
        if (group.kind == GroupKind.album)
          const PopupMenuItem(
            value: TrackSort.album,
            child: Text('Track number'),
          ),
        for (final sort in [
          TrackSort.title,
          TrackSort.artist,
          TrackSort.duration,
        ])
          PopupMenuItem(value: sort, child: Text(sort.label)),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 325;
        return Column(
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
                  if (!showSearch) sortMenu,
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
                    if (group.kind == GroupKind.album) ...[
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
            if (!compact)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.edge,
                  0,
                  AppSpacing.edge,
                  AppSpacing.s,
                ),
                child: Wrap(
                  spacing: AppSpacing.s,
                  children: [
                    OutlinedButton.icon(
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
                  ],
                ),
              ),
            if (showSearch)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.edge,
                  AppSpacing.xs,
                  AppSpacing.edge,
                  AppSpacing.m,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SearchField(
                        controller: _search,
                        label: 'Search group tracks',
                        onChanged: _searchChanged,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.s),
                    sortMenu,
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.s),
            Expanded(
              child: tracks.isEmpty
                  ? EmptyState(
                      icon: Icons.search_off,
                      title: 'No matching tracks',
                      message: 'Try a different search.',
                      actions: [
                        FilledButton(
                          onPressed: () {
                            _search.clear();
                            _searchChanged('');
                          },
                          child: const Text('Clear search'),
                        ),
                      ],
                    )
                  : ListView.builder(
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
  }
}
