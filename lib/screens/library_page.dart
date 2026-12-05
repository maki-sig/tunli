import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/track_group.dart';
import '../state/library_controller.dart';
import '../state/track_query.dart';
import '../widgets/artwork.dart';
import '../widgets/empty_state.dart';
import '../widgets/filter_sheet.dart';
import '../widgets/search_field.dart';
import 'group_detail_page.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.debounce,
    required this.active,
    required this.openImport,
  });

  final Duration debounce;
  final bool active;
  final VoidCallback openImport;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _GroupTabState {
  final controller = TextEditingController();
  Timer? timer;
  String query = '';
  bool descending = false;
  Set<String> genres = {};

  void dispose() {
    timer?.cancel();
    controller.dispose();
  }
}

class _LibraryPageState extends State<LibraryPage> {
  final _tabs = {for (final kind in GroupKind.values) kind: _GroupTabState()};
  GroupKind _kind = GroupKind.artist;
  String? _selected;
  (LibraryController, int, GroupKind, Set<String>)? _cachedGroupSource;
  Map<String, TrackGroup> _groupsByName = const {};
  (String, bool)? _cachedGroupOrder;
  List<TrackGroup> _orderedGroups = const [];

  void _updateGroups(LibraryController library, Set<String> genres) {
    final key = (library, library.revision, _kind, genres);
    if (_cachedGroupSource == key) return;

    final selectedGenres = genres.map((name) => name.toLowerCase()).toSet();
    final groups = selectedGenres.isEmpty
        ? library.groups(_kind)
        : groupTracks(
            library.tracks
                .where(
                  (track) => selectedGenres.contains(track.genre.toLowerCase()),
                )
                .toList(),
            _kind,
          );
    _groupsByName = {
      for (final group in groups) group.name.toLowerCase(): group,
    };
    _cachedGroupSource = key;
    _cachedGroupOrder = null;
  }

  List<TrackGroup> _groupsFor(_GroupTabState tab) {
    final key = (tab.query, tab.descending);
    if (_cachedGroupOrder != key) {
      final tokens = tab.query.toLowerCase().trim().split(RegExp(r'\s+'));
      final groups = [
        for (final entry in _groupsByName.entries)
          if (tokens.every(entry.key.contains)) entry.value,
      ];
      _orderedGroups = tab.descending ? groups.reversed.toList() : groups;
      _cachedGroupOrder = key;
    }
    return _orderedGroups;
  }

  void _updateSearch(_GroupTabState tab, String value) {
    tab.timer?.cancel();
    if (value.isEmpty || widget.debounce == Duration.zero) {
      setState(() => tab.query = value);
    } else {
      tab.timer = Timer(
        widget.debounce,
        () => setState(() => tab.query = value),
      );
    }
  }

  @override
  void dispose() {
    for (final tab in _tabs.values) {
      tab.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final library = AppScope.of(context).library;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final tab = _tabs[_kind]!;
        _updateGroups(library, tab.genres);
        final group = _groupsByName[_selected];
        return PopScope(
          canPop: !widget.active || group == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && widget.active && group != null) {
              setState(() => _selected = null);
            }
          },
          child: group == null
              ? _buildGroups(context, library, tab, _groupsFor(tab))
              : GroupDetailPage(
                  key: ValueKey((_kind, group.name)),
                  group: group,
                  debounce: widget.debounce,
                  onBack: () => setState(() => _selected = null),
                ),
        );
      },
    );
  }

  Widget _buildGroups(
    BuildContext context,
    LibraryController library,
    _GroupTabState tab,
    List<TrackGroup> ordered,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 300;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.edge),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!compact) ...[
                    const SizedBox(height: AppSpacing.edge),
                    Semantics(
                      header: true,
                      child: Text('Library', style: pageTitle),
                    ),
                    const SizedBox(height: AppSpacing.l),
                  ],
                  if (constraints.maxHeight >= 170)
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<GroupKind>(
                        showSelectedIcon: false,
                        segments: [
                          for (final kind in GroupKind.values)
                            ButtonSegment(
                              value: kind,
                              label: Text(kind.plural),
                            ),
                        ],
                        selected: {_kind},
                        onSelectionChanged: (selection) {
                          FocusManager.instance.primaryFocus?.unfocus();
                          setState(() => _kind = selection.single);
                        },
                      ),
                    ),
                  const SizedBox(height: AppSpacing.s),
                  Row(
                    children: [
                      Expanded(
                        child: SearchField(
                          key: ValueKey('library-search-${_kind.name}'),
                          controller: tab.controller,
                          label: 'Search ${_kind.plural.toLowerCase()}',
                          onChanged: (value) => _updateSearch(tab, value),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.s),
                      if (_kind != GroupKind.genre)
                        IconButton(
                          key: const ValueKey('library-filter'),
                          style: context.palette.searchActionStyle,
                          tooltip: 'Filter library by genre',
                          icon: Badge(
                            isLabelVisible: tab.genres.isNotEmpty,
                            backgroundColor: context.palette.primary,
                            textColor: context.palette.background,
                            label: Text('${tab.genres.length}'),
                            child: const Icon(Icons.tune_rounded, size: 21),
                          ),
                          onPressed: () async {
                            final result = await showGenreFilters(
                              context,
                              tab.genres,
                              library
                                  .groups(GroupKind.genre)
                                  .map((group) => group.name)
                                  .toList(),
                            );
                            if (mounted && result != null) {
                              setState(() => tab.genres = result);
                            }
                          },
                        ),
                      if (_kind != GroupKind.genre)
                        const SizedBox(width: AppSpacing.xs),
                      PopupMenuButton<bool>(
                        key: const ValueKey('library-sort'),
                        popUpAnimationStyle: modalAnimation(context),
                        style: context.palette.searchActionStyle,
                        padding: EdgeInsets.zero,
                        tooltip: 'Sort ${_kind.plural.toLowerCase()}',
                        initialValue: tab.descending,
                        icon: const Icon(Icons.sort_by_alpha_rounded, size: 21),
                        onSelected: (value) =>
                            setState(() => tab.descending = value),
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: false, child: Text('A–Z')),
                          PopupMenuItem(value: true, child: Text('Z–A')),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.m),
            Expanded(
              child: library.tracks.isEmpty
                  ? EmptyState(
                      icon: Icons.library_music_outlined,
                      title: 'Your library is empty',
                      message:
                          'Import music to browse by artist, album, or genre.',
                      actions: [
                        FilledButton(
                          onPressed: widget.openImport,
                          child: const Text('Import music'),
                        ),
                      ],
                    )
                  : ordered.isEmpty
                  ? EmptyState(
                      icon: Icons.search_off,
                      title: 'No matching ${_kind.plural.toLowerCase()}',
                      message: 'Try a different search or clear your filters.',
                      actions: [
                        FilledButton(
                          onPressed: () {
                            tab.controller.clear();
                            _updateSearch(tab, '');
                            setState(() => tab.genres = {});
                          },
                          child: const Text('Clear search and filters'),
                        ),
                      ],
                    )
                  : LayoutBuilder(
                      builder: (context, size) {
                        void open(TrackGroup group) {
                          FocusManager.instance.primaryFocus?.unfocus();
                          setState(() => _selected = group.name.toLowerCase());
                        }

                        if (_kind == GroupKind.album && size.maxWidth < 640) {
                          return GridView.builder(
                            key: const PageStorageKey('library-album-grid'),
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.edge,
                              AppSpacing.xs,
                              AppSpacing.edge,
                              AppSpacing.edge,
                            ),
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  crossAxisSpacing: AppSpacing.m,
                                  mainAxisSpacing: AppSpacing.m,
                                  mainAxisExtent:
                                      (size.maxWidth -
                                              AppSpacing.edge * 2 -
                                              AppSpacing.m) /
                                          2 +
                                      60,
                                ),
                            itemCount: ordered.length,
                            itemBuilder: (context, index) => _AlbumCard(
                              group: ordered[index],
                              onTap: () => open(ordered[index]),
                            ),
                          );
                        }
                        return ListView.builder(
                          key: PageStorageKey('library-${_kind.name}-list'),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: ordered.length,
                          itemBuilder: (context, index) => _GroupRow(
                            group: ordered[index],
                            onTap: () => open(ordered[index]),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.group, required this.onTap});

  final TrackGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    overlayColor: context.palette.inkOverlay,
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.edge,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          children: [
            if (group.kind == GroupKind.album) ...[
              Artwork(
                label: group.name,
                size: 40,
                path: group.tracks.first.artPath,
              ),
              const SizedBox(width: AppSpacing.m),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    style: titleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${countLabel(group.tracks.length, 'track')} · ${listeningTime(group.duration)}',
                    style: context.metaText.copyWith(
                      fontFeatures: tabularFigures,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: context.palette.muted, size: 21),
          ],
        ),
      ),
    ),
  );
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({required this.group, required this.onTap});

  final TrackGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final track = group.tracks.first;
      return InkWell(
        borderRadius: AppRadius.standard,
        overlayColor: context.palette.inkOverlay,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Artwork(
              label: group.name,
              path: track.artPath,
              size: constraints.maxWidth,
            ),
            const SizedBox(height: AppSpacing.s),
            Text(
              group.name,
              style: titleText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${track.albumArtist ?? track.artist} · ${countLabel(group.tracks.length, 'track')}',
              style: context.metaText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      );
    },
  );
}
