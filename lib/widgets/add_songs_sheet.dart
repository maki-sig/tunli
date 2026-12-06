import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import 'artwork.dart';
import 'search_field.dart';

Future<Set<String>?> showAddSongsSheet(
  BuildContext context, {
  required Set<String> existingTrackIds,
  required Duration debounce,
}) => showModalBottomSheet<Set<String>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  sheetAnimationStyle: modalAnimation(context),
  builder: (_) =>
      _AddSongsSheet(existingTrackIds: existingTrackIds, debounce: debounce),
);

class _AddSongsSheet extends StatefulWidget {
  const _AddSongsSheet({
    required this.existingTrackIds,
    required this.debounce,
  });

  final Set<String> existingTrackIds;
  final Duration debounce;

  @override
  State<_AddSongsSheet> createState() => _AddSongsSheetState();
}

class _AddSongsSheetState extends State<_AddSongsSheet> {
  final _search = TextEditingController();
  final _selected = <String>{};
  String _query = '';
  Timer? _timer;

  void _searchChanged(String value) {
    _timer?.cancel();
    final query = value.trim().toLowerCase();
    if (widget.debounce == Duration.zero || query.isEmpty) {
      setState(() => _query = query);
    } else {
      _timer = Timer(widget.debounce, () => setState(() => _query = query));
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
    final library = AppScope.of(context).library;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SizedBox(
          key: const ValueKey('add-songs-sheet'),
          height: MediaQuery.sizeOf(context).height * .84,
          child: ListenableBuilder(
            listenable: library,
            builder: (context, _) {
              final available = library.tracks
                  .where((track) => !widget.existingTrackIds.contains(track.id))
                  .toList();
              final results = _query.isEmpty
                  ? available
                  : available
                        .where((track) => track.searchHaystack.contains(_query))
                        .toList();
              final selected = {
                for (final id in _selected)
                  if (library.byId(id) != null) id,
              };
              final count = countLabel(selected.length, 'track');
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.edge,
                      AppSpacing.s,
                      AppSpacing.s,
                      AppSpacing.s,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: const Text('Add songs', style: dialogTitle),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close song picker',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.edge,
                    ),
                    child: SearchField(
                      controller: _search,
                      label: 'Search songs',
                      onChanged: _searchChanged,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s),
                  Expanded(
                    child: results.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.edge),
                              child: Text(
                                library.tracks.isEmpty
                                    ? 'Your library is empty'
                                    : available.isEmpty
                                    ? 'Every library track is already in this playlist.'
                                    : 'No matching tracks',
                                style: context.metaText,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : ListView.builder(
                            itemCount: results.length,
                            itemBuilder: (context, index) {
                              final track = results[index];
                              return CheckboxListTile(
                                key: ValueKey('add-song-${track.id}'),
                                secondary: Artwork(
                                  label: track.album,
                                  seedKey: track.id,
                                  path: track.artPath,
                                  size: 40,
                                ),
                                title: Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '${track.artist} · ${track.album}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                value: selected.contains(track.id),
                                onChanged: (checked) => setState(() {
                                  if (checked == true) {
                                    _selected.add(track.id);
                                  } else {
                                    _selected.remove(track.id);
                                  }
                                }),
                              );
                            },
                          ),
                  ),
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.edge),
                    child: OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      spacing: AppSpacing.s,
                      overflowSpacing: AppSpacing.xs,
                      children: [
                        Text('$count selected', style: context.metaText),
                        FilledButton(
                          key: const ValueKey('add-songs-apply'),
                          onPressed: selected.isEmpty
                              ? null
                              : () => Navigator.pop(context, selected),
                          child: Text('Add $count'),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
