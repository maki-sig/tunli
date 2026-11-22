import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../screens/full_player_page.dart';
import 'artwork.dart';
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
              : Material(
                  key: const ValueKey('mini-player'),
                  color: AppColors.surface,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1080),
                      child: SizedBox(
                        height: 64,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.m,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  hint: 'Open full player',
                                  child: InkWell(
                                    overlayColor: inkOverlay,
                                    onTap: () => openFullPlayer(context),
                                    child: Row(
                                      children: [
                                        Hero(
                                          tag: playerArtworkHero,
                                          child: Artwork(
                                            label: track.album,
                                            size: 44,
                                            path: track.artPath,
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.m),
                                        Expanded(
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                track.title,
                                                style: titleText.copyWith(
                                                  fontSize: 14,
                                                ),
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
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.s),
                              IconButton(
                                tooltip: 'Previous track',
                                onPressed: player.previous,
                                icon: const Icon(
                                  Icons.skip_previous_rounded,
                                  size: 23,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              IconButton(
                                tooltip: player.isLoading
                                    ? 'Loading track'
                                    : (player.isPlaying ? 'Pause' : 'Play'),
                                onPressed: player.isLoading
                                    ? null
                                    : player.togglePlayback,
                                icon: ListenableBuilder(
                                  listenable: player.positionChanges,
                                  builder: (context, _) => RingProgress(
                                    key: const ValueKey('mini-player-ring'),
                                    size: 40,
                                    strokeWidth: 1.5,
                                    progress: player.progress,
                                    color: AppColors.text,
                                    trackColor: AppColors.lineStrong,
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
                                icon: const Icon(
                                  Icons.skip_next_rounded,
                                  size: 23,
                                ),
                              ),
                            ],
                          ),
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
