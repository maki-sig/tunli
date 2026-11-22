import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../core/app_scope.dart';
import '../core/constants.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/player_snapshot.dart';
import '../models/track.dart';
import '../playback/player_controller.dart';
import '../widgets/artwork.dart';
import '../widgets/empty_state.dart';
import '../widgets/queue_sheet.dart';
import '../widgets/seek_bar.dart';

Future<void> openFullPlayer(BuildContext context) {
  final duration = MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 250);
  return Navigator.of(context).push<void>(
    PageRouteBuilder(
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (_, _, _) => const FullPlayerPage(),
      transitionsBuilder: (context, animation, secondary, child) =>
          SlideTransition(
            position: Tween(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).chain(CurveTween(curve: Curves.easeOut)).animate(animation),
            child: child,
          ),
    ),
  );
}

class FullPlayerPage extends StatelessWidget {
  const FullPlayerPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 940),
            child: ListenableBuilder(
              listenable: scope.player,
              builder: (context, _) {
                final player = scope.player;
                final track = player.current;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s,
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            tooltip: 'Close player',
                            icon: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 29,
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: Semantics(
                                header: true,
                                child: Text('NOW PLAYING', style: sectionText),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: track?.favorite == true
                                ? 'Remove from favorites'
                                : 'Add to favorites',
                            onPressed: track == null
                                ? null
                                : () => scope.library.toggleFavorite(track.id),
                            icon: Icon(
                              track?.favorite == true
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: track == null
                          ? const EmptyState(
                              icon: Icons.music_note_outlined,
                              title: 'Nothing is playing',
                              message: 'Choose a track to start listening.',
                            )
                          : LayoutBuilder(
                              builder: (context, size) {
                                final sideBySide =
                                    size.maxWidth >= 760 ||
                                    (size.maxWidth >= 530 &&
                                        size.maxHeight < 580);
                                if (sideBySide) {
                                  return Row(
                                    children: [
                                      Expanded(
                                        child: _PlayerBody(
                                          key: ValueKey(track.id),
                                          player: player,
                                          track: track,
                                          blockSize: math
                                              .min(
                                                300.0,
                                                math.min(
                                                  size.maxWidth / 2 - 40,
                                                  size.maxHeight - 162,
                                                ),
                                              )
                                              .clamp(52.0, 300.0),
                                        ),
                                      ),
                                      const VerticalDivider(),
                                      Expanded(
                                        child: _QueuePreview(player: player),
                                      ),
                                    ],
                                  );
                                }
                                final compact = size.maxHeight < 530;
                                final reserve = size.maxHeight < 470
                                    ? 205
                                    : 260;
                                final blockSize = math
                                    .min(
                                      size.maxWidth - 40,
                                      size.maxHeight - reserve,
                                    )
                                    .clamp(52.0, 300.0);
                                return Column(
                                  children: [
                                    _PlayerBody(
                                      key: ValueKey(track.id),
                                      player: player,
                                      track: track,
                                      blockSize: blockSize,
                                      compact: compact,
                                    ),
                                    Expanded(
                                      child: _QueuePreview(player: player),
                                    ),
                                  ],
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerBody extends StatefulWidget {
  const _PlayerBody({
    super.key,
    required this.player,
    required this.track,
    required this.blockSize,
    this.compact = false,
  });

  final PlayerController player;
  final Track track;
  final double blockSize;
  final bool compact;

  @override
  State<_PlayerBody> createState() => _PlayerBodyState();
}

class _PlayerBodyState extends State<_PlayerBody> {
  final _preview = ValueNotifier<double?>(null);

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final track = widget.track;
    final size = widget.blockSize;
    final art = Hero(
      tag: playerArtworkHero,
      child: Artwork(
        key: const ValueKey('full-player-artwork'),
        label: track.album,
        size: size * .80,
        path: track.artPath,
      ),
    );
    Duration fromProgress(double value) => Duration(
      microseconds: (player.duration.inMicroseconds * value).round(),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.edge),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: widget.compact ? AppSpacing.xs : AppSpacing.m),
          art,
          const SizedBox(height: AppSpacing.s),
          SizedBox(
            width: size * .80,
            child: ListenableBuilder(
              listenable: player.positionChanges,
              builder: (context, _) => SeekBar(
                key: const ValueKey('full-player-progress'),
                progress: player.progress,
                keyboardStep: player.duration > Duration.zero
                    ? 10000000 / player.duration.inMicroseconds
                    : .05,
                onSeekStart: (value) => _preview.value = value,
                onSeekUpdate: (value) => _preview.value = value,
                onSeekCancel: () => _preview.value = null,
                onSeekEnd: player.duration <= Duration.zero || player.isLoading
                    ? null
                    : (value) {
                        _preview.value = null;
                        unawaited(player.seek(fromProgress(value)));
                      },
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          SizedBox(
            width: size * .80,
            child: ListenableBuilder(
              listenable: Listenable.merge([player.positionChanges, _preview]),
              builder: (context, _) {
                final position = _preview.value == null
                    ? player.position
                    : fromProgress(_preview.value!);
                final style = metaText.copyWith(fontFeatures: tabularFigures);
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        clockTime(position),
                        style: style,
                        maxLines: 1,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        clockTime(player.duration),
                        style: style,
                        maxLines: 1,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          SizedBox(height: widget.compact ? AppSpacing.s : AppSpacing.m),
          Text(
            track.title,
            textAlign: TextAlign.center,
            maxLines: widget.compact ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: displayText.copyWith(fontSize: 23, height: 1.12),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${track.artist} · ${track.album}',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: metaText.copyWith(fontSize: 13),
          ),
          const SizedBox(height: AppSpacing.s),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: _PlaybackControls(player: player),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
      ),
    );
  }
}

class _PlaybackControls extends StatelessWidget {
  const _PlaybackControls({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final repeat = player.repeat;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _ModeButton(
          icon: Icons.shuffle_rounded,
          active: player.shuffle,
          onPressed: player.toggleShuffle,
          label: player.shuffle ? 'Shuffle on' : 'Shuffle off',
        ),
        IconButton(
          tooltip: 'Previous track',
          icon: const Icon(Icons.skip_previous_rounded, size: 28),
          onPressed: player.previous,
        ),
        IconButton.filled(
          tooltip: player.isLoading
              ? 'Loading track'
              : (player.isPlaying ? 'Pause' : 'Play'),
          style: IconButton.styleFrom(
            minimumSize: const Size.square(64),
            fixedSize: const Size.square(64),
            shape: AppRadius.shape,
            foregroundColor: AppColors.background,
            backgroundColor: Colors.white,
          ),
          onPressed: player.isLoading ? null : player.togglePlayback,
          icon: player.isLoading
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  player.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 34,
                ),
        ),
        IconButton(
          tooltip: 'Next track',
          icon: const Icon(Icons.skip_next_rounded, size: 28),
          onPressed: player.next,
        ),
        _ModeButton(
          icon: repeat == RepeatMode.one
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          active: repeat != RepeatMode.off,
          onPressed: player.cycleRepeat,
          label: 'Repeat ${repeat.name}',
        ),
      ],
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.icon,
    required this.active,
    required this.onPressed,
    required this.label,
  });

  final IconData icon;
  final bool active;
  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: active,
    child: IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(icon, color: active ? Colors.white : AppColors.muted, size: 22),
          if (active)
            const Positioned(
              bottom: -6,
              left: 9,
              child: SizedBox.square(
                dimension: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _QueuePreview extends StatelessWidget {
  const _QueuePreview({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final queue = player.queue;
    final start = math.max(0, player.currentIndex);
    return LayoutBuilder(
      builder: (context, size) {
        final count = math.min(
          5,
          math.min(
            queue.length - start,
            math.max(0, ((size.maxHeight - 50) / 50).floor()),
          ),
        );
        if (size.maxHeight < 48) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.edge,
                right: AppSpacing.m,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text('UP NEXT', style: sectionText),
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
                  TextButton(
                    onPressed: () => openQueueSheet(context),
                    child: const Text('View all'),
                  ),
                ],
              ),
            ),
            const Divider(),
            for (var i = start; i < start + count; i++)
              QueueRow(
                track: queue[i],
                selected: i == player.currentIndex,
                playing: i == player.currentIndex && player.isPlaying,
                onTap: () => player.jump(i),
              ),
          ],
        );
      },
    );
  }
}
