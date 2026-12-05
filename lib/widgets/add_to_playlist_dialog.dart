import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../models/playlist.dart';
import '../state/playlist_controller.dart';
import 'playlist_cover.dart';

typedef PlaylistAddResult = ({List<String> playlists, int tracksAdded});

Future<PlaylistAddResult?> openAddToPlaylistDialog(
  BuildContext context, {
  required PlaylistController playlists,
  required Iterable<String> trackIds,
}) => showDialog<PlaylistAddResult>(
  context: context,
  animationStyle: modalAnimation(context),
  builder: (_) =>
      _AddToPlaylistDialog(playlists: playlists, trackIds: trackIds.toSet()),
);

class _AddToPlaylistDialog extends StatefulWidget {
  const _AddToPlaylistDialog({required this.playlists, required this.trackIds});

  final PlaylistController playlists;
  final Set<String> trackIds;

  @override
  State<_AddToPlaylistDialog> createState() => _AddToPlaylistDialogState();
}

class _AddToPlaylistDialogState extends State<_AddToPlaylistDialog> {
  final _selected = <String>{};
  final _added = <String, String>{};
  final _addedTrackIds = <String>{};
  bool _saving = false;
  String? _error;

  bool _containsTracks(Playlist playlist) =>
      widget.trackIds.every(playlist.trackIds.contains);

  Future<void> _save(List<Playlist> selected) async {
    if (_saving || selected.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    final playlists = widget.playlists;
    final trackIds = widget.trackIds;
    var failed = false;
    for (final playlist in selected) {
      try {
        final existing =
            playlists.byId(playlist.id)?.trackIds ?? const <String>[];
        final missing = trackIds.where((id) => !existing.contains(id)).toSet();
        await playlists.addTracks(playlist.id, missing);
        final saved = playlists.byId(playlist.id);
        if (saved != null && _containsTracks(saved)) {
          _added[saved.id] = saved.name;
          _addedTrackIds.addAll(missing);
          _selected.remove(playlist.id);
        } else {
          failed = true;
        }
      } catch (_) {
        failed = true;
      }
      if (!mounted) return;
    }

    if (failed) {
      setState(() {
        _saving = false;
        _error = _added.isEmpty
            ? 'The track could not be added to the selected playlists.'
            : 'The track could not be added to all selected playlists.';
      });
    } else {
      Navigator.pop(context, (
        playlists: _added.values.toList(),
        tracksAdded: _addedTrackIds.length,
      ));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.playlists,
    builder: (context, _) {
      final playlists = widget.playlists.playlists;
      final selected = [
        for (final playlist in playlists)
          if (_selected.contains(playlist.id) && !_containsTracks(playlist))
            playlist,
      ];
      return PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: Row(
            children: [
              const Expanded(child: Text('Add to playlist')),
              IconButton(
                tooltip: 'Close playlist picker',
                onPressed: _saving ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          scrollable: true,
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (playlists.isEmpty) const Text('No playlists yet.'),
                for (final playlist in playlists)
                  CheckboxListTile(
                    key: ValueKey('add-to-playlist-${playlist.id}'),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    title: Row(
                      children: [
                        PlaylistCover(playlist: playlist, size: 40),
                        const SizedBox(width: AppSpacing.m),
                        Expanded(
                          child: Text(
                            playlist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    value:
                        _containsTracks(playlist) ||
                        _selected.contains(playlist.id),
                    onChanged: _saving || _containsTracks(playlist)
                        ? null
                        : (checked) => setState(() {
                            if (checked == true) {
                              _selected.add(playlist.id);
                            } else {
                              _selected.remove(playlist.id);
                            }
                          }),
                  ),
                if (_saving) const LinearProgressIndicator(),
                if (_error case final error?)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: context.metaText.copyWith(
                        color: context.palette.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            if (playlists.isNotEmpty)
              FilledButton(
                onPressed: _saving || selected.isEmpty
                    ? null
                    : () => _save(selected),
                child: const Text('Save'),
              ),
          ],
        ),
      );
    },
  );
}
