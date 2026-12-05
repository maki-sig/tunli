import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../models/track_filter.dart';

Future<TrackFilter?> showTrackFilters(
  BuildContext context,
  TrackFilter filter,
  List<String> genres,
  List<String> artists,
) => showModalBottomSheet<TrackFilter>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  sheetAnimationStyle: modalAnimation(context),
  builder: (_) =>
      _TrackFilters(filter: filter, genres: genres, artists: artists),
);

Future<bool?> showPlaylistFilters(BuildContext context, bool nonEmptyOnly) =>
    showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      sheetAnimationStyle: modalAnimation(context),
      builder: (_) {
        var enabled = nonEmptyOnly;
        return StatefulBuilder(
          builder: (context, setState) => _FilterLayout(
            title: 'Filter playlists',
            reset: () => setState(() => enabled = false),
            apply: () => Navigator.pop(context, enabled),
            children: [
              SwitchListTile(
                title: const Text('Non-empty only'),
                value: enabled,
                onChanged: (value) => setState(() => enabled = value),
              ),
            ],
          ),
        );
      },
    );

Future<Set<String>?> showGenreFilters(
  BuildContext context,
  Set<String> current,
  List<String> genres,
) => showModalBottomSheet<Set<String>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  sheetAnimationStyle: modalAnimation(context),
  builder: (_) {
    var chosen = current;
    return StatefulBuilder(
      builder: (context, setState) => _FilterLayout(
        title: 'Filter by genre',
        reset: () => setState(() => chosen = {}),
        apply: () => Navigator.pop(context, chosen),
        children: [
          GenreChoices(
            genres: genres,
            selected: chosen,
            onChange: (name) =>
                setState(() => chosen = toggleChoice(chosen, name)),
          ),
        ],
      ),
    );
  },
);

Set<String> toggleChoice(Set<String> selected, String name) =>
    selected.contains(name)
    ? ({...selected}..remove(name))
    : {...selected, name};

class GenreChoices extends StatelessWidget {
  const GenreChoices({
    super.key,
    required this.genres,
    required this.selected,
    required this.onChange,
  });

  final List<String> genres;
  final Set<String> selected;
  final ValueChanged<String> onChange;

  @override
  Widget build(BuildContext context) => genres.isEmpty
      ? Text('No genres yet', style: context.metaText)
      : Wrap(
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.xs,
          children: [
            for (final genre in genres)
              FilterChip(
                label: Text(genre),
                selected: selected.contains(genre),
                onSelected: (_) => onChange(genre),
              ),
          ],
        );
}

class _TrackFilters extends StatefulWidget {
  const _TrackFilters({
    required this.filter,
    required this.genres,
    required this.artists,
  });

  final TrackFilter filter;
  final List<String> genres, artists;

  @override
  State<_TrackFilters> createState() => _TrackFiltersState();
}

class _TrackFiltersState extends State<_TrackFilters> {
  late TrackFilter _draft = widget.filter;

  @override
  Widget build(BuildContext context) => _FilterLayout(
    title: 'Filters',
    reset: () => setState(() => _draft = const TrackFilter()),
    apply: () => Navigator.pop(context, _draft),
    children: [
      Text('SORT BY', style: context.sectionText),
      const SizedBox(height: AppSpacing.s),
      Wrap(
        spacing: AppSpacing.s,
        runSpacing: AppSpacing.xs,
        children: [
          for (final sort in TrackSort.values)
            ChoiceChip(
              label: Text(sort.label),
              selected: _draft.sort == sort,
              onSelected: (_) => setState(() {
                if (_draft.sort != sort) {
                  _draft = _draft.copyWith(sort: sort);
                }
              }),
            ),
        ],
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: Icon(
            _draft.descending ? Icons.arrow_downward : Icons.arrow_upward,
            size: 17,
          ),
          label: Text(_draft.descending ? 'Descending' : 'Ascending'),
          onPressed: () => setState(
            () => _draft = _draft.copyWith(descending: !_draft.descending),
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.s),
      Text('GENRE', style: context.sectionText),
      const SizedBox(height: AppSpacing.s),
      GenreChoices(
        genres: widget.genres,
        selected: _draft.genres,
        onChange: (name) => setState(
          () => _draft = _draft.copyWith(
            genres: toggleChoice(_draft.genres, name),
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.l),
      Text('ARTIST', style: context.sectionText),
      const SizedBox(height: AppSpacing.s),
      if (widget.artists.isEmpty)
        Text('No artists yet', style: context.metaText)
      else
        SizedBox(
          height: (widget.artists.length * 48.0).clamp(48.0, 192.0),
          child: ListView.builder(
            primary: false,
            itemCount: widget.artists.length,
            itemBuilder: (context, index) {
              final name = widget.artists[index];
              return CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(name),
                value: _draft.artists.contains(name),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (_) => setState(
                  () => _draft = _draft.copyWith(
                    artists: toggleChoice(_draft.artists, name),
                  ),
                ),
              );
            },
          ),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Favorites only'),
        value: _draft.favoritesOnly,
        onChanged: (value) =>
            setState(() => _draft = _draft.copyWith(favoritesOnly: value)),
      ),
    ],
  );
}

class _FilterLayout extends StatelessWidget {
  const _FilterLayout({
    required this.title,
    required this.children,
    required this.reset,
    required this.apply,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback reset, apply;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .84,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.edge,
              AppSpacing.s,
              AppSpacing.s,
              AppSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: dialogTitle),
                  ),
                ),
                IconButton(
                  tooltip: 'Close filters',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              primary: false,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.edge,
                AppSpacing.s,
                AppSpacing.edge,
                AppSpacing.s,
              ),
              children: children,
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.edge,
              vertical: AppSpacing.s,
            ),
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              overflowSpacing: AppSpacing.xs,
              children: [
                TextButton(onPressed: reset, child: const Text('Clear all')),
                FilledButton(
                  onPressed: apply,
                  child: const Text('Apply filters'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class ActiveTrackFilters extends StatelessWidget {
  const ActiveTrackFilters({
    super.key,
    required this.filter,
    required this.onChange,
  });

  final TrackFilter filter;
  final ValueChanged<TrackFilter> onChange;

  @override
  Widget build(BuildContext context) {
    if (filter.activeCount == 0) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.edge),
      child: Row(
        children: [
          for (final genre in filter.genres)
            _chip(
              genre,
              () => onChange(
                filter.copyWith(genres: toggleChoice(filter.genres, genre)),
              ),
            ),
          for (final artist in filter.artists)
            _chip(
              artist,
              () => onChange(
                filter.copyWith(artists: toggleChoice(filter.artists, artist)),
              ),
            ),
          if (filter.favoritesOnly)
            _chip(
              'Favorites',
              () => onChange(filter.copyWith(favoritesOnly: false)),
            ),
          TextButton(
            onPressed: () => onChange(
              TrackFilter(sort: filter.sort, descending: filter.descending),
            ),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
  }

  Widget _chip(String name, VoidCallback remove) => Padding(
    padding: const EdgeInsets.only(right: AppSpacing.s),
    child: InputChip(
      label: Text(name),
      deleteButtonTooltipMessage: 'Remove $name filter',
      onDeleted: remove,
    ),
  );
}
