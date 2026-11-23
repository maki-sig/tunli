import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/theme.dart';
import '../models/track.dart';
import '../playback/player_controller.dart';
import '../screens/full_player_page.dart';
import 'ring_progress.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final player = AppScope.of(context).player;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.current;
        return AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) => SizeTransition(
            sizeFactor: animation,
            alignment: Alignment.bottomCenter,
            child: child,
          ),
          child: track == null
              ? const SizedBox.shrink()
              : _MiniPlayerCard(player: player, track: track),
        );
      },
    );
  }
}

class _MiniPlayerCard extends StatelessWidget {
  const _MiniPlayerCard({required this.player, required this.track});

  final PlayerController player;
  final Track track;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    minimum: const EdgeInsets.fromLTRB(
      AppSpacing.m,
      AppSpacing.xs,
      AppSpacing.m,
      AppSpacing.s,
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Material(
          key: const ValueKey('mini-player'),
          color: context.palette.raised,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.standard,
            side: BorderSide(color: context.palette.lineStrong),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: 58,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      button: true,
                      hint: 'Open full player',
                      child: InkWell(
                        overlayColor: context.palette.inkOverlay,
                        onTap: () => openFullPlayer(context),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              style: titleText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              track.artist,
                              style: context.metaText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s),
                  IconButton(
                    tooltip: 'Previous track',
                    onPressed: player.previous,
                    icon: const Icon(Icons.skip_previous_rounded, size: 23),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  IconButton(
                    tooltip: player.isLoading
                        ? 'Loading track'
                        : (player.isPlaying ? 'Pause' : 'Play'),
                    onPressed: player.isLoading ? null : player.togglePlayback,
                    icon: ListenableBuilder(
                      listenable: player.positionChanges,
                      builder: (context, _) => RingProgress(
                        key: const ValueKey('mini-player-ring'),
                        size: 36,
                        strokeWidth: 1.5,
                        progress: player.progress,
                        color: context.palette.text,
                        trackColor: context.palette.lineStrong,
                        center: player.isLoading
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                player.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 23,
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  IconButton(
                    tooltip: 'Next track',
                    onPressed: player.next,
                    icon: const Icon(Icons.skip_next_rounded, size: 23),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
