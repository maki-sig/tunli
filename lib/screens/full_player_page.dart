import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../core/app_scope.dart';
import '../core/theme.dart';
import '../models/player_snapshot.dart';
import '../models/track.dart';
import '../playback/player_controller.dart';
import '../state/player_lyrics_session.dart';
import '../widgets/ab_loop_sheet.dart';
import '../widgets/add_to_playlist_dialog.dart';
import '../widgets/artwork.dart';
import '../widgets/empty_state.dart';
import '../widgets/equalizer_sheet.dart';
import '../widgets/lyrics_panel.dart';
import '../widgets/playback_speed_sheet.dart';
import '../widgets/player_timeline.dart';
import '../widgets/popup_action_label.dart';
import '../widgets/queue_sheet.dart';
import '../widgets/share_track.dart';
import 'edit_track_details_page.dart';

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
                            : _contents(
                                player,
                                track,
                                scope.playerLyrics.forTrack(track),
                              ),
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
    key: const ValueKey('full-player-header'),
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
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => Navigator.pop(context),
                tooltip: 'Close player',
                icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 26),
              ),
              const Spacer(),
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
          Positioned(
            top: AppSpacing.xs,
            child: SizedBox(
              key: const ValueKey('full-player-drag-handle'),
              width: 32,
              height: 3,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.palette.lineStrong,
                  borderRadius: AppRadius.standard,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _contents(
    PlayerController player,
    Track track,
    TrackLyricsState lyrics,
  ) => LayoutBuilder(
    builder: (context, size) {
      final sideBySide =
          size.maxWidth >= 760 ||
          (size.maxWidth >= 576 && size.maxHeight < 580);
      final compact = size.maxHeight < 620;
      const columnGap = AppSpacing.xl;
      final playerPadding = sideBySide || size.maxWidth < 320
          ? AppSpacing.m
          : AppSpacing.edge;
      final playerWidth = sideBySide
          ? (size.maxWidth - columnGap) / 2
          : size.maxWidth;
      final contentWidth = playerWidth - playerPadding * 2;
      final reserve = sideBySide ? 304.0 : (compact ? 358.0 : 386.0);
      final nowPlaying = _PlayerBody(
        key: ValueKey(track.id),
        player: player,
        lyrics: lyrics,
        track: track,
        onShare: widget.onShare,
        artworkSize: math.min(
          contentWidth,
          (size.maxHeight - reserve).clamp(112.0, 300.0),
        ),
        compact: compact,
        horizontalPadding: playerPadding,
      );
      final queue = _QueuePreview(player: player, compact: compact);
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
    required this.lyrics,
    required this.onShare,
    required this.artworkSize,
    required this.compact,
    required this.horizontalPadding,
  });

  final PlayerController player;
  final Track track;
  final TrackLyricsState lyrics;
  final Future<void> Function(BuildContext, Track) onShare;
  final double artworkSize;
  final bool compact;
  final double horizontalPadding;

  @override
  State<_PlayerBody> createState() => _PlayerBodyState();
}

enum _MoreAction { addToPlaylist, edit, loop, share }

class _PlayerBodyState extends State<_PlayerBody> {
  late bool _lyricsOpened = widget.lyrics.showLyrics;
  bool _equalizerEnabled = false;
  int _equalizerRead = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshEqualizerState());
  }

  @override
  void didUpdateWidget(_PlayerBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      _equalizerEnabled = false;
      unawaited(_refreshEqualizerState());
    }
  }

  Future<void> _refreshEqualizerState() async {
    final read = ++_equalizerRead;
    try {
      final settings = await widget.player.engine.equalizer?.read();
      if (!mounted || read != _equalizerRead) return;
      final enabled = settings?.enabled ?? false;
      if (_equalizerEnabled != enabled) {
        setState(() => _equalizerEnabled = enabled);
      }
    } catch (_) {
      // Keep the last known state if the audio session cannot be read.
    }
  }

  Future<void> _showEqualizer(BuildContext context) async {
    await openEqualizerSheet(context, widget.player.engine.equalizer);
    if (mounted) await _refreshEqualizerState();
  }

  bool get _showLyrics => widget.lyrics.showLyrics;
  Future<void> _showMore(BuildContext anchor) async {
    final player = widget.player;
    final track = widget.track;
    final overlay =
        Navigator.of(anchor).overlay!.context.findRenderObject()! as RenderBox;
    final button = anchor.findRenderObject()! as RenderBox;
    final origin = button.localToGlobal(Offset.zero, ancestor: overlay);
    final selected = await showMenu<_MoreAction>(
      context: anchor,
      position: RelativeRect.fromSize(origin & button.size, overlay.size),
      popUpAnimationStyle: modalAnimation(anchor),
      items: [
        for (final (action, key, icon, label) in [
          (
            _MoreAction.addToPlaylist,
            'full-player-add-to-playlist',
            Icons.playlist_add_rounded,
            'Add to playlist',
          ),
          (_MoreAction.edit, 'full-player-edit', Icons.edit_outlined, 'Edit'),
          (
            _MoreAction.loop,
            'full-player-ab-loop',
            Icons.loop_rounded,
            player.isAbLoopActive ? 'A-B loop (on)' : 'A-B loop',
          ),
          (
            _MoreAction.share,
            'full-player-share',
            Icons.share_rounded,
            'Share',
          ),
        ])
          PopupMenuItem(
            value: action,
            key: ValueKey(key),
            child: PopupActionLabel(icon: icon, label: label),
          ),
      ],
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case _MoreAction.addToPlaylist:
        await _addToPlaylist(track);
      case _MoreAction.edit:
        await openLibraryTrackEditor(context, track);
      case _MoreAction.loop:
        await openAbLoopSheet(context, player);
      case _MoreAction.share:
        await widget.onShare(context, track);
    }
  }

  Future<void> _addToPlaylist(Track track) async {
    final messenger = ScaffoldMessenger.of(context);
    final added = await openAddToPlaylistDialog(
      context,
      playlists: AppScope.of(context).playlists,
      trackIds: [track.id],
    );
    if (added == null || added.playlists.isEmpty || !messenger.mounted) return;
    final message = added.playlists.length == 1
        ? 'Added to ${added.playlists.single}'
        : 'Added to ${added.playlists.length} playlists';
    messenger.showSnackBar(SnackBar(content: Text(message)));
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
    final repeat = player.repeat;
    final scope = AppScope.of(context);
    final coverSlot = SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Visibility(
            visible: !_showLyrics,
            child: Artwork(
              key: const ValueKey('full-player-artwork'),
              label: track.album,
              seedKey: track.id,
              size: size,
              path: track.artPath,
            ),
          ),
          if (_lyricsOpened)
            Visibility(
              visible: _showLyrics,
              maintainState: true,
              child: LyricsPanel(
                key: ObjectKey(widget.lyrics),
                session: widget.lyrics,
                lrclibClient: scope.lrclibClient,
                track: track,
                player: player,
                library: scope.library,
                size: size,
              ),
            ),
        ],
      ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: topSpacing),
          coverSlot,
          SizedBox(height: artworkGap),
          SizedBox(
            width: size,
            child: PlayerTimeline(
              player: player,
              seekBarKey: const ValueKey('full-player-progress'),
              timeGap: timeGap,
            ),
          ),
          SizedBox(height: titleGap),
          Semantics(
            header: true,
            child: Text(
              track.title,
              textAlign: TextAlign.center,
              maxLines: compact ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: compact ? compactPlayerTitle : pageTitle,
            ),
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
            child: Wrap(
              spacing: AppSpacing.s,
              runSpacing: AppSpacing.s,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _PlayerAction(
                  key: const ValueKey('full-player-speed'),
                  icon: Icons.speed_rounded,
                  tooltip:
                      'Playback speed, ${formatPlaybackSpeed(player.speed)}',
                  active: player.speed != 1.0,
                  onPressed: (context) =>
                      openPlaybackSpeedSheet(context, player),
                ),
                _PlayerAction(
                  key: const ValueKey('full-player-equalizer'),
                  icon: Icons.equalizer_rounded,
                  tooltip: _equalizerEnabled ? 'Equalizer on' : 'Equalizer',
                  toggled: _equalizerEnabled,
                  onPressed: _showEqualizer,
                ),
                _PlayerAction(
                  key: const ValueKey('full-player-lyrics'),
                  icon: Icons.lyrics_rounded,
                  tooltip: _showLyrics ? 'Hide lyrics' : 'Lyrics',
                  toggled: _showLyrics,
                  onPressed: (_) => setState(() {
                    widget.lyrics.showLyrics = !_showLyrics;
                    _lyricsOpened = true;
                  }),
                ),
                _PlayerAction(
                  icon: Icons.shuffle_rounded,
                  tooltip: player.shuffle ? 'Shuffle on' : 'Shuffle off',
                  toggled: player.shuffle,
                  onPressed: (_) => player.toggleShuffle(),
                ),
                _PlayerAction(
                  icon: repeat == RepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  tooltip: 'Repeat ${repeat.name}',
                  toggled: repeat != RepeatMode.off,
                  onPressed: (_) => player.cycleRepeat(),
                ),
                _PlayerAction(
                  key: const ValueKey('full-player-more'),
                  icon: Icons.more_horiz_rounded,
                  tooltip: 'More options',
                  active: player.isAbLoopActive,
                  onPressed: _showMore,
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
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.toggled,
  });

  final IconData icon;
  final String tooltip;
  final bool active;
  final bool? toggled;
  final ValueChanged<BuildContext> onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final highlighted = active || toggled == true;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: OutlinedButton(
        style: ButtonStyle(
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          shape: const WidgetStatePropertyAll(AppRadius.shape),
          side: WidgetStatePropertyAll(
            BorderSide(
              color: highlighted ? palette.primary : palette.lineStrong,
            ),
          ),
          backgroundColor: WidgetStatePropertyAll(
            highlighted ? palette.raisedAlt : Colors.transparent,
          ),
          foregroundColor: highlighted
              ? WidgetStatePropertyAll(palette.primary)
              : palette.mutedButtonForeground,
        ),
        onPressed: () => onPressed(context),
        child: Semantics(
          toggled: toggled,
          child: Icon(icon, size: 20, semanticLabel: tooltip),
        ),
      ),
    );
  }
}

class _PlaybackControls extends StatelessWidget {
  const _PlaybackControls({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final canSeek = player.canSeek;
    final secondaryStyle = IconButton.styleFrom(
      foregroundColor: context.palette.muted,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        IconButton(
          tooltip: 'Back 10 seconds',
          icon: const Icon(Icons.replay_10_rounded, size: 22),
          style: secondaryStyle,
          onPressed: canSeek ? player.skipBackward : null,
        ),
        IconButton(
          tooltip: 'Previous track',
          icon: const Icon(Icons.skip_previous_rounded, size: 26),
          style: secondaryStyle,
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
          icon: const Icon(Icons.skip_next_rounded, size: 26),
          style: secondaryStyle,
          onPressed: player.next,
        ),
        IconButton(
          tooltip: 'Forward 10 seconds',
          icon: const Icon(Icons.forward_10_rounded, size: 22),
          style: secondaryStyle,
          onPressed: canSeek ? player.skipForward : null,
        ),
      ],
    );
  }
}

class _QueuePreview extends StatelessWidget {
  const _QueuePreview({required this.player, required this.compact});

  final PlayerController player;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final queue = player.queue;
    final start = player.currentIndex + 1;
    final end = math.min(start + (compact ? 4 : 5), queue.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.edge,
                  ),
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.edge,
                    ),
                    child: Text('No upcoming tracks', style: context.metaText),
                  ),
                for (var i = start; i < end; i++)
                  QueueRow(track: queue[i], onTap: () => player.jump(i)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
