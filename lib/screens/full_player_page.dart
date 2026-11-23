import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/player_snapshot.dart';
import '../models/track.dart';
import '../playback/player_controller.dart';
import '../widgets/artwork.dart';
import '../widgets/empty_state.dart';
import '../widgets/equalizer_sheet.dart';
import '../widgets/playback_speed_sheet.dart';
import '../widgets/queue_sheet.dart';
import '../widgets/seek_bar.dart';
import '../widgets/share_track.dart';

Future<void> openFullPlayer(BuildContext context) {
  final duration = MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 250);
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      barrierDismissible: false,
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

class FullPlayerPage extends StatefulWidget {
  const FullPlayerPage({super.key, this.onShare = shareTrack});

  final Future<void> Function(BuildContext, Track) onShare;

  @override
  State<FullPlayerPage> createState() => _FullPlayerPageState();
}

enum _PullOrigin { header, scroll }

class _FullPlayerPageState extends State<FullPlayerPage>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  late final _pull = AnimationController.unbounded(vsync: this);
  _PullOrigin? _pullOrigin;
  bool _dismissing = false;

  void _startPull(_PullOrigin origin) {
    if (_dismissing) return;
    _pull.stop();
    _pullOrigin = origin;
  }

  void _movePull(double delta) {
    final current = _pull.value;
    var offset = current + delta;
    if (delta > 0) {
      const resistanceDistance = 320.0;
      final start = resistanceDistance + current;
      // Integrate the resistance so the pull feels consistent across pointer updates.
      offset =
          math.sqrt(start * start + 2 * resistanceDistance * delta) -
          resistanceDistance;
    }
    offset = math.max(0.0, offset);
    if (offset != current) _pull.value = offset;
  }

  void _finishPull(double velocity) {
    _pullOrigin = null;
    final threshold = math.min(MediaQuery.sizeOf(context).height * .18, 160.0);
    final dismiss =
        _pull.value > threshold || (_pull.value > 0 && velocity > 800);
    if (dismiss && ModalRoute.of(context)?.isCurrent == true) {
      _dismissing = true;
      Navigator.pop(context);
    } else {
      _snapBack();
    }
  }

  void _snapBack() {
    _pullOrigin = null;
    if (_pull.value == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pull.value = 0;
    } else {
      _pull.animateTo(
        0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification
        case ScrollStartNotification(:final dragDetails?, :final metrics)
        when dragDetails.kind != PointerDeviceKind.trackpad &&
            metrics.extentBefore == 0) {
      _startPull(_PullOrigin.scroll);
    }
    if (_pullOrigin != _PullOrigin.scroll) return false;

    switch (notification) {
      case OverscrollNotification(:final dragDetails, :final overscroll)
          when dragDetails != null:
        _movePull(-overscroll);
      case ScrollUpdateNotification(:final metrics)
          when metrics.extentBefore > 0:
        // Actual scrolling wins once the content moves away from the top.
        _snapBack();
      case ScrollEndNotification(:final dragDetails):
        if (dragDetails == null) {
          _snapBack();
        } else {
          _finishPull(dragDetails.primaryVelocity ?? 0);
        }
    }
    return false;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _pull.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final player = scope.player;
    return AnimatedBuilder(
      animation: _pull,
      builder: (context, child) =>
          Transform.translate(offset: Offset(0, _pull.value), child: child),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 940),
              child: ListenableBuilder(
                listenable: player,
                builder: (context, _) {
                  final track = player.current;
                  return Column(
                    children: [
                      _header(
                        context,
                        track,
                        track == null
                            ? null
                            : () => scope.library.toggleFavorite(track.id),
                      ),
                      Expanded(
                        child: track == null
                            ? const EmptyState(
                                icon: Icons.music_note_outlined,
                                title: 'Nothing is playing',
                                message: 'Choose a track to start listening.',
                              )
                            : _contents(player, track),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    Track? track,
    VoidCallback? onFavorite,
  ) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onVerticalDragStart: (details) {
      if (details.kind != PointerDeviceKind.trackpad &&
          (!_scroll.hasClients || _scroll.position.extentBefore == 0)) {
        _startPull(_PullOrigin.header);
      }
    },
    onVerticalDragUpdate: (details) {
      if (_pullOrigin == _PullOrigin.header) {
        _movePull(details.primaryDelta ?? 0);
      }
    },
    onVerticalDragEnd: (details) {
      if (_pullOrigin == _PullOrigin.header) {
        _finishPull(details.primaryVelocity ?? 0);
      }
    },
    onVerticalDragCancel: () {
      if (_pullOrigin == _PullOrigin.header) _snapBack();
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            tooltip: 'Close player',
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 26),
          ),
          Expanded(
            child: Center(
              child: Semantics(
                header: true,
                child: const Text('Now playing', style: labelText),
              ),
            ),
          ),
          IconButton(
            tooltip: track?.favorite == true
                ? 'Remove from favorites'
                : 'Add to favorites',
            onPressed: onFavorite,
            icon: Icon(
              track?.favorite == true
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              size: 20,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _contents(PlayerController player, Track track) => LayoutBuilder(
    builder: (context, size) {
      final sideBySide =
          size.maxWidth >= 760 ||
          (size.maxWidth >= 576 && size.maxHeight < 580);
      final compact = size.maxHeight < 620;
      const columnGap = AppSpacing.xl;
      final playerPadding = sideBySide ? AppSpacing.m : AppSpacing.edge;
      final playerWidth = sideBySide
          ? (size.maxWidth - columnGap) / 2
          : size.maxWidth;
      final maxArtworkWidth = playerWidth - playerPadding * 2;
      final reserve = sideBySide ? 304.0 : (compact ? 358.0 : 386.0);
      final nowPlaying = _PlayerBody(
        key: ValueKey(track.id),
        player: player,
        track: track,
        onShare: widget.onShare,
        artworkSize: math.min(
          maxArtworkWidth,
          (size.maxHeight - reserve).clamp(112.0, 300.0),
        ),
        compact: compact,
        horizontalPadding: playerPadding,
      );
      final queue = ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: _QueuePreview(player: player),
      );
      final scrollBehavior = ScrollConfiguration.of(context);
      return ScrollConfiguration(
        behavior: scrollBehavior.copyWith(
          overscroll: false,
          dragDevices: {...scrollBehavior.dragDevices, PointerDeviceKind.mouse},
        ),
        child: NotificationListener<ScrollNotification>(
          onNotification: _handleScroll,
          child: SingleChildScrollView(
            controller: _scroll,
            physics: const ClampingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.only(bottom: AppSpacing.l),
            child: sideBySide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: nowPlaying),
                      const SizedBox(width: columnGap),
                      Expanded(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xl),
                            child: queue,
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(children: [nowPlaying, queue]),
          ),
        ),
      );
    },
  );
}

class _PlayerBody extends StatefulWidget {
  const _PlayerBody({
    super.key,
    required this.player,
    required this.track,
    required this.onShare,
    required this.artworkSize,
    required this.compact,
    required this.horizontalPadding,
  });

  final PlayerController player;
  final Track track;
  final Future<void> Function(BuildContext, Track) onShare;
  final double artworkSize;
  final bool compact;
  final double horizontalPadding;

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
    final size = widget.artworkSize;
    final compact = widget.compact;
    final topSpacing = compact ? AppSpacing.s : AppSpacing.l;
    final artworkGap = compact ? AppSpacing.m : AppSpacing.l;
    final timeGap = compact ? 0.0 : 2.0;
    final titleGap = compact ? AppSpacing.l : AppSpacing.xl;
    final authorGap = compact ? 6.0 : AppSpacing.s;
    final playbackGap = compact ? AppSpacing.l : AppSpacing.xl;
    final actionsGap = compact ? AppSpacing.m : AppSpacing.l;
    final queueGap = compact ? AppSpacing.l : AppSpacing.xl;
    final speedLabel = formatPlaybackSpeed(player.speed);
    final art = Artwork(
      key: const ValueKey('full-player-artwork'),
      label: track.album,
      size: size,
      path: track.artPath,
    );
    Duration fromProgress(double value) => Duration(
      microseconds: (player.duration.inMicroseconds * value).round(),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: topSpacing),
          art,
          SizedBox(height: artworkGap),
          SizedBox(
            width: size,
            child: Column(
              children: [
                ListenableBuilder(
                  listenable: player.positionChanges,
                  builder: (context, _) => SeekBar(
                    key: const ValueKey('full-player-progress'),
                    progress: player.progress,
                    hitHeight: 32,
                    keyboardStep: player.duration > Duration.zero
                        ? 10000000 / player.duration.inMicroseconds
                        : .05,
                    onSeekStart: (value) => _preview.value = value,
                    onSeekUpdate: (value) => _preview.value = value,
                    onSeekCancel: () => _preview.value = null,
                    onSeekEnd:
                        player.duration <= Duration.zero || player.isLoading
                        ? null
                        : (value) {
                            _preview.value = null;
                            unawaited(player.seek(fromProgress(value)));
                          },
                  ),
                ),
                SizedBox(height: timeGap),
                ListenableBuilder(
                  listenable: Listenable.merge([
                    player.positionChanges,
                    _preview,
                  ]),
                  builder: (context, _) {
                    final position = _preview.value == null
                        ? player.position
                        : fromProgress(_preview.value!);
                    final style = context.metaText.copyWith(
                      fontFeatures: tabularFigures,
                    );
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(clockTime(position), style: style),
                        Text(clockTime(player.duration), style: style),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          SizedBox(height: titleGap),
          Text(
            track.title,
            textAlign: TextAlign.center,
            maxLines: compact ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: compact ? titleText.copyWith(fontSize: 16) : pageTitle,
          ),
          SizedBox(height: authorGap),
          Text(
            '${track.artist} · ${track.album}',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.metaText,
          ),
          SizedBox(height: playbackGap),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: _PlaybackControls(player: player),
          ),
          SizedBox(height: actionsGap),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Row(
              children: [
                Expanded(
                  child: _PlayerAction(
                    key: const ValueKey('full-player-share'),
                    icon: Icons.share_outlined,
                    label: 'Share',
                    onPressed: (context) => widget.onShare(context, track),
                  ),
                ),
                const SizedBox(width: AppSpacing.s),
                Expanded(
                  child: _PlayerAction(
                    key: const ValueKey('full-player-equalizer'),
                    icon: Icons.equalizer_rounded,
                    label: 'Equalizer',
                    onPressed: (context) =>
                        openEqualizerSheet(context, player.engine.equalizer),
                  ),
                ),
                const SizedBox(width: AppSpacing.s),
                Expanded(
                  child: _PlayerAction(
                    key: const ValueKey('full-player-speed'),
                    icon: Icons.speed_rounded,
                    label: speedLabel,
                    tooltip: 'Playback speed, $speedLabel',
                    onPressed: (context) =>
                        openPlaybackSpeedSheet(context, player),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: queueGap),
        ],
      ),
    );
  }
}

class _PlayerAction extends StatelessWidget {
  const _PlayerAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final String? tooltip;
  final ValueChanged<BuildContext> onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    style: ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      ),
      shape: const WidgetStatePropertyAll(AppRadius.shape),
      foregroundColor: context.palette.mutedButtonForeground,
    ),
    onPressed: () => onPressed(context),
    child: Tooltip(
      message: tooltip ?? label,
      excludeFromSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              semanticsLabel: tooltip,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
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
          icon: Icon(
            Icons.skip_previous_rounded,
            size: 26,
            color: context.palette.muted,
          ),
          onPressed: player.previous,
        ),
        IconButton.filled(
          tooltip: player.isLoading
              ? 'Loading track'
              : (player.isPlaying ? 'Pause' : 'Play'),
          style: IconButton.styleFrom(
            minimumSize: const Size.square(52),
            fixedSize: const Size.square(52),
            shape: AppRadius.shape,
            foregroundColor: context.palette.background,
            backgroundColor: context.palette.primary,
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
                  size: 30,
                ),
        ),
        IconButton(
          tooltip: 'Next track',
          icon: Icon(
            Icons.skip_next_rounded,
            size: 26,
            color: context.palette.muted,
          ),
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
          Icon(
            icon,
            color: active ? context.palette.primary : context.palette.muted,
            size: 20,
          ),
          if (active)
            Positioned(
              bottom: -6,
              left: 8,
              child: SizedBox.square(
                dimension: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.palette.primary,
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
    final start = player.currentIndex + 1;
    final end = math.min(start + 5, queue.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.edge),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: const Text('Up next', style: titleText),
                ),
              ),
              TextButton(
                onPressed: () => openQueueSheet(context),
                child: const Text('View all'),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        if (start == end)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.edge),
            child: Text('No upcoming tracks', style: context.metaText),
          ),
        for (var i = start; i < end; i++)
          QueueRow(track: queue[i], onTap: () => player.jump(i)),
      ],
    );
  }
}
