import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/track.dart';
import 'artwork.dart';
import 'edit_track_details_dialog.dart';
import 'playing_indicator.dart';

enum _TrackAction { play, playNext, queue, favorite, edit, remove }

class TrackTile extends StatefulWidget {
  const TrackTile({super.key, required this.track, required this.onPlay});

  final Track track;
  final VoidCallback onPlay;

  @override
  State<TrackTile> createState() => _TrackTileState();
}

class _TrackTileState extends State<TrackTile> {
  final _menu = GlobalKey<PopupMenuButtonState<_TrackAction>>();

  Future<void> _select(_TrackAction action) async {
    final scope = AppScope.of(context);
    final track = widget.track;
    switch (action) {
      case _TrackAction.play:
        widget.onPlay();
      case _TrackAction.playNext:
        await scope.player.playNext(track);
      case _TrackAction.queue:
        await scope.player.addToQueue(track);
      case _TrackAction.favorite:
        await scope.library.toggleFavorite(track.id);
      case _TrackAction.edit:
        await showEditTrackDetailsDialog(
          context,
          track,
          onSave: (edit) => scope.library.updateTrackDetails(
            track.id,
            title: edit.title,
            artist: edit.artist,
            album: edit.album,
            albumArtist: edit.albumArtist,
            genre: edit.genre,
            year: edit.year,
            trackNumber: edit.trackNumber,
            newArtBytes: edit.newArtBytes,
            newArtExtension: edit.newArtExtension,
            removeArt: edit.removeArt,
          ),
        );
      case _TrackAction.remove:
        final confirmed = await showDialog<bool>(
          context: context,
          animationStyle: modalAnimation(context),
          builder: (context) => AlertDialog(
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            title: const Text('Remove track?'),
            content: Text('Remove “${track.title}” from your Tunli library?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Remove'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        try {
          await scope.library.remove(track.id);
        } catch (_) {
          scope.library.reportWarning('The track could not be removed.');
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final player = AppScope.of(context).player;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final current = player.current?.id == track.id;
        final active = current && player.isPlaying;
        return Material(
          color: current
              ? (active ? AppColors.playing : AppColors.paused)
              : Colors.transparent,
          child: InkWell(
            overlayColor: inkOverlay,
            onTap: widget.onPlay,
            onLongPress: () => _menu.currentState?.showButtonMenu(),
            child: SizedBox(
              height: 68,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.edge,
                ),
                child: Row(
                  children: [
                    Artwork(label: track.album, path: track.artPath, size: 48),
                    const SizedBox(width: AppSpacing.m),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: current
                                ? titleText.copyWith(color: Colors.white)
                                : titleText,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${track.artist} · ${track.album}',
                            style: metaText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    PlayingIndicator(current: current, playing: active),
                    Text(
                      track.duration == Duration.zero
                          ? '—'
                          : clockTime(track.duration),
                      style: metaText.copyWith(fontFeatures: tabularFigures),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    PopupMenuButton<_TrackAction>(
                      key: _menu,
                      tooltip: 'Options for ${track.title}',
                      icon: const Icon(Icons.more_vert, size: 20),
                      style: const ButtonStyle(
                        foregroundColor: WidgetStateProperty<Color?>.fromMap({
                          WidgetState.focused: AppColors.text,
                          WidgetState.hovered: AppColors.text,
                          WidgetState.any: AppColors.muted,
                        }),
                      ),
                      padding: EdgeInsets.zero,
                      popUpAnimationStyle: modalAnimation(context),
                      onSelected: _select,
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: _TrackAction.play,
                          child: Text('Play'),
                        ),
                        const PopupMenuItem(
                          value: _TrackAction.playNext,
                          child: Text('Play next'),
                        ),
                        const PopupMenuItem(
                          value: _TrackAction.queue,
                          child: Text('Add to queue'),
                        ),
                        PopupMenuItem(
                          value: _TrackAction.favorite,
                          child: Text(
                            track.favorite ? 'Unfavorite' : 'Favorite',
                          ),
                        ),
                        const PopupMenuItem(
                          value: _TrackAction.edit,
                          child: Text('Edit details'),
                        ),
                        const PopupMenuItem(
                          value: _TrackAction.remove,
                          child: Text('Remove from library'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
