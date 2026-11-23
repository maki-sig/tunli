import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/track.dart';
import 'artwork.dart';
import 'playing_indicator.dart';

Future<void> openQueueSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  enableDrag: false,
  sheetAnimationStyle: modalAnimation(context),
  builder: (context) => const QueueSheet(),
);

class QueueSheet extends StatelessWidget {
  const QueueSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .70,
        child: ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final queue = player.queue;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.edge,
                    AppSpacing.m,
                    AppSpacing.s,
                    AppSpacing.m,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text('Queue', style: dialogTitle),
                            ),
                            Text(
                              '${player.queueTitle} · ${countLabel(queue.length, 'track')}',
                              style: context.metaText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close queue',
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: queue.isEmpty
                      ? Center(
                          child: Text(
                            'The queue is empty',
                            style: context.metaText,
                          ),
                        )
                      : ListView.builder(
                          itemCount: queue.length,
                          itemBuilder: (context, index) => QueueRow(
                            track: queue[index],
                            selected: index == player.currentIndex,
                            playing:
                                player.isPlaying &&
                                index == player.currentIndex,
                            onTap: () => player.jump(index),
                            onRemove: index == player.currentIndex
                                ? null
                                : () => player.removeFromQueue(index),
                          ),
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.s),
                    child: TextButton(
                      onPressed: queue.isEmpty ? null : player.clearQueue,
                      child: const Text('Clear queue'),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class QueueRow extends StatelessWidget {
  const QueueRow({
    super.key,
    required this.track,
    this.selected = false,
    this.playing = false,
    required this.onTap,
    this.onRemove,
  });

  final Track track;
  final bool selected, playing;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Material(
    color: selected
        ? (playing ? context.palette.playing : context.palette.paused)
        : Colors.transparent,
    child: InkWell(
      overlayColor: context.palette.inkOverlay,
      onTap: onTap,
      child: SizedBox(
        height: 46,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
          child: Row(
            children: [
              Artwork(label: track.album, size: 28, path: track.artPath),
              const SizedBox(width: AppSpacing.m),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      style: titleText.copyWith(fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      track.artist,
                      style: context.metaText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              PlayingIndicator(current: selected, playing: playing),
              Text(
                track.duration == Duration.zero
                    ? '—'
                    : clockTime(track.duration),
                style: context.metaText.copyWith(fontFeatures: tabularFigures),
              ),
              if (onRemove != null) ...[
                const SizedBox(width: AppSpacing.xs),
                IconButton(
                  tooltip: 'Remove ${track.title} from queue',
                  onPressed: onRemove,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
