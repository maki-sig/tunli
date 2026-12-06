import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/track.dart';
import '../screens/edit_track_details_page.dart';
import 'artwork.dart';
import 'playing_indicator.dart';
import 'popup_action_label.dart';

enum _TrackAction { play, playNext, queue, favorite, edit, remove }

class TrackTile extends StatefulWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onPlay,
    this.removeLabel = 'Remove from library',
    this.onRemove,
    this.showRemove = true,
    this.selected = false,
    this.selectionMode = false,
    this.onSelect,
    this.onLongSelect,
  });

  final Track track;
  final VoidCallback onPlay;
  final String removeLabel;
  final Future<void> Function()? onRemove;
  final bool showRemove;
  final bool selected;
  final bool selectionMode;
  final VoidCallback? onSelect;
  final VoidCallback? onLongSelect;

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
        await openLibraryTrackEditor(context, track);
      case _TrackAction.remove:
        if (!widget.showRemove) return;
        if (widget.onRemove case final remove?) {
          await remove();
          return;
        }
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
                style: context.palette.destructiveTextButtonStyle,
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
        final selecting = widget.selectionMode;
        final selected = selecting && widget.selected;
        final palette = context.palette;
        return Semantics(
          selected: selecting ? selected : null,
          button: selecting ? true : null,
          hint: selecting
              ? (selected ? 'Deselect ${track.title}' : 'Select ${track.title}')
              : null,
          child: Material(
            color: selected
                ? palette.selection
                : current
                ? (active ? context.palette.playing : context.palette.paused)
                : Colors.transparent,
            child: InkWell(
              overlayColor: context.palette.inkOverlay,
              onTap: selecting ? widget.onSelect : widget.onPlay,
              onLongPress: selecting
                  ? widget.onSelect
                  : widget.onLongSelect ??
                        () => _menu.currentState?.showButtonMenu(),
              child: SizedBox(
                height: 60,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.edge,
                  ),
                  child: Row(
                    children: [
                      Artwork(
                        label: track.album,
                        seedKey: track.id,
                        path: track.artPath,
                        size: 44,
                      ),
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
                                  ? titleText.copyWith(
                                      color: context.palette.primary,
                                    )
                                  : titleText,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${track.artist} · ${track.album}',
                              style: context.metaText,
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
                        style: context.metaText.copyWith(
                          fontFeatures: tabularFigures,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      if (selecting)
                        SizedBox.square(
                          dimension: controlHeight,
                          child: Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked,
                            size: 20,
                            color: selected ? palette.primary : palette.muted,
                          ),
                        )
                      else
                        PopupMenuButton<_TrackAction>(
                          key: _menu,
                          tooltip: 'Options for ${track.title}',
                          icon: const Icon(Icons.more_vert, size: 20),
                          style: ButtonStyle(
                            foregroundColor:
                                context.palette.mutedButtonForeground,
                          ),
                          padding: EdgeInsets.zero,
                          popUpAnimationStyle: modalAnimation(context),
                          onSelected: _select,
                          itemBuilder: (context) => [
                            const PopupMenuItem(
                              value: _TrackAction.play,
                              child: PopupActionLabel(
                                icon: Icons.play_arrow_rounded,
                                label: 'Play',
                              ),
                            ),
                            const PopupMenuItem(
                              value: _TrackAction.playNext,
                              child: PopupActionLabel(
                                icon: Icons.queue_play_next_rounded,
                                label: 'Play next',
                              ),
                            ),
                            const PopupMenuItem(
                              value: _TrackAction.queue,
                              child: PopupActionLabel(
                                icon: Icons.add_to_queue_rounded,
                                label: 'Add to queue',
                              ),
                            ),
                            PopupMenuItem(
                              value: _TrackAction.favorite,
                              child: PopupActionLabel(
                                icon: track.favorite
                                    ? Icons.favorite_border_rounded
                                    : Icons.favorite_rounded,
                                label: track.favorite
                                    ? 'Unfavorite'
                                    : 'Favorite',
                              ),
                            ),
                            const PopupMenuItem(
                              value: _TrackAction.edit,
                              child: PopupActionLabel(
                                icon: Icons.edit_outlined,
                                label: 'Edit',
                              ),
                            ),
                            if (widget.showRemove)
                              PopupMenuItem(
                                value: _TrackAction.remove,
                                child: PopupActionLabel(
                                  icon:
                                      widget.removeLabel ==
                                          'Remove from playlist'
                                      ? Icons.remove_circle_outline_rounded
                                      : Icons.delete_outline_rounded,
                                  label: widget.removeLabel,
                                  iconColor:
                                      widget.removeLabel ==
                                          'Remove from playlist'
                                      ? null
                                      : context.palette.error,
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
