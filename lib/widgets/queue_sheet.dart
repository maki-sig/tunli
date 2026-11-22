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
                              child: Text(
                                'Queue',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              player.queueTitle,
                              style: metaText,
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
                const Divider(),
                Expanded(
                  child: queue.isEmpty
                      ? const Center(
                          child: Text('The queue is empty', style: metaText),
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
                const Divider(),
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
    required this.selected,
    required this.playing,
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
        ? (playing ? AppColors.playing : AppColors.paused)
        : Colors.transparent,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 50,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
          child: Row(
            children: [
              Artwork(label: track.album, size: 32, path: track.artPath),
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
                      style: metaText,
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
                style: metaText.copyWith(fontFeatures: tabularFigures),
              ),
              if (onRemove != null)
                IconButton(
                  tooltip: 'Remove ${track.title} from queue',
                  onPressed: onRemove,
                  icon: const Icon(Icons.close, size: 18),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
