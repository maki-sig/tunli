import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../models/playlist.dart';
import '../state/playlist_controller.dart';
import 'playlist_cover.dart';

Future<List<String>?> openAddToPlaylistDialog(
  BuildContext context, {
  required PlaylistController playlists,
  required String trackId,
}) => showDialog<List<String>>(
  context: context,
  animationStyle: modalAnimation(context),
  builder: (_) => _AddToPlaylistDialog(playlists: playlists, trackId: trackId),
);

class _AddToPlaylistDialog extends StatefulWidget {
  const _AddToPlaylistDialog({required this.playlists, required this.trackId});

  final PlaylistController playlists;
  final String trackId;

  @override
  State<_AddToPlaylistDialog> createState() => _AddToPlaylistDialogState();
}

class _AddToPlaylistDialogState extends State<_AddToPlaylistDialog> {
  final _selected = <String>{};
  final _added = <String, String>{};
  bool _saving = false;
  String? _error;

  bool _containsTrack(Playlist playlist) =>
      playlist.trackIds.contains(widget.trackId);

  Future<void> _save(List<Playlist> selected) async {
    if (_saving || selected.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    final playlists = widget.playlists;
    final trackId = widget.trackId;
    var failed = false;
    for (final playlist in selected) {
      try {
        await playlists.addTracks(playlist.id, [trackId]);
        final saved = playlists.byId(playlist.id);
        if (saved != null && saved.trackIds.contains(trackId)) {
          _added[saved.id] = saved.name;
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
      Navigator.pop(context, _added.values.toList());
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.playlists,
    builder: (context, _) {
      final playlists = widget.playlists.playlists;
      final selected = [
        for (final playlist in playlists)
          if (_selected.contains(playlist.id) && !_containsTrack(playlist))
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
                        _containsTrack(playlist) ||
                        _selected.contains(playlist.id),
                    onChanged: _saving || _containsTrack(playlist)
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
