import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderSliverList, ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../core/lyrics.dart';
import '../core/lyrics_picker.dart';
import '../core/theme.dart';
import '../models/track.dart';
import '../playback/player_controller.dart';
import '../state/library_controller.dart';
import '../state/player_lyrics_session.dart';

class LyricsPanel extends StatefulWidget {
  const LyricsPanel({
    super.key,
    required this.track,
    required this.player,
    required this.library,
    required this.session,
    required this.size,
  });

  final Track track;
  final PlayerController player;
  final LibraryController library;
  final TrackLyricsState session;
  final double size;

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel> {
  late final Future<Lyrics?> _lyrics = widget.session.load(_load);
  ScrollController? _plainScroll;
  bool _busy = false;

  @override
  void dispose() {
    _plainScroll?.dispose();
    super.dispose();
  }

  Future<Lyrics?> _load() async {
    if (widget.track.lyricsPath == null) return null;
    final source = await widget.library.lyricsText(widget.track.id);
    return source == null ? null : parseLyrics(source);
  }

  Future<void> _add() async {
    setState(() => _busy = true);
    try {
      final file = await pickLyrics();
      if (!mounted || file == null) return;
      await widget.library.setLyrics(
        widget.track.id,
        bytes: file.bytes,
        extension: file.extension,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is FormatException
                ? error.message
                : 'The lyrics file could not be added.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final compact = widget.size < 160;
    final inset = compact ? AppSpacing.s : AppSpacing.m;
    return SizedBox.square(
      key: const ValueKey('full-player-lyrics-panel'),
      dimension: widget.size,
      child: Material(
        color: palette.raised,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.standard,
          side: BorderSide(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (notification) {
            if (notification.depth == 0) {
              final metrics = notification.metrics;
              widget.session.scrollOffset = metrics.pixels.clamp(
                metrics.minScrollExtent,
                metrics.maxScrollExtent,
              );
            }
            return false;
          },
          child: _content(context, inset, compact),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, double inset, bool compact) {
    final palette = context.palette;
    return FutureBuilder<Lyrics?>(
      key: ValueKey(widget.track.lyricsPath),
      future: _lyrics,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            widget.track.lyricsPath != null) {
          return const Center(child: _LyricsProgress());
        }
        final lyrics = snapshot.data;
        if (lyrics == null || lyrics.lines.isEmpty) {
          return _empty(context, inset, compact);
        }
        if (lyrics.synced) {
          return _SyncedLyrics(
            lyrics: lyrics,
            session: widget.session,
            player: widget.player,
            size: widget.size,
            inset: inset,
          );
        }
        return SingleChildScrollView(
          controller: _plainScroll ??= ScrollController(
            initialScrollOffset: widget.session.scrollOffset,
            keepScrollOffset: false,
          ),
          primary: false,
          padding: EdgeInsets.all(inset),
          child: Text(
            lyrics.lines.map((line) => line.text).join('\n'),
            style: bodyText.copyWith(color: palette.muted, height: 1.6),
          ),
        );
      },
    );
  }

  Widget _empty(BuildContext context, double inset, bool compact) =>
      LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          primary: false,
          padding: EdgeInsets.all(inset),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight - inset * 2,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!compact) ...[
                  Icon(Icons.lyrics_outlined, color: context.palette.muted),
                  const SizedBox(height: AppSpacing.s),
                ],
                const Text(
                  'Lyrics not found',
                  textAlign: TextAlign.center,
                  style: titleText,
                ),
                if (!compact) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Add a .lrc or .txt file for this track.',
                    textAlign: TextAlign.center,
                    style: context.metaText,
                  ),
                ],
                const SizedBox(height: AppSpacing.s),
                OutlinedButton(
                  key: const ValueKey('lyrics-add'),
                  onPressed: _busy ? null : _add,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s,
                      vertical: AppSpacing.xs,
                    ),
                    visualDensity: VisualDensity.standard,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      if (_busy)
                        const _LyricsProgress()
                      else
                        const Icon(Icons.upload_file_rounded, size: 16),
                      const Text('Add lyrics', textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _LyricsProgress extends StatelessWidget {
  const _LyricsProgress();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 16,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}

class _SyncedLyrics extends StatefulWidget {
  const _SyncedLyrics({
    required this.lyrics,
    required this.session,
    required this.player,
    required this.size,
    required this.inset,
  });

  final Lyrics lyrics;
  final TrackLyricsState session;
  final PlayerController player;
  final double size;
  final double inset;

  @override
  State<_SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends State<_SyncedLyrics> {
  static const _lineStyle = TextStyle(
    fontSize: 18,
    height: 1.35,
    fontWeight: FontWeight.w600,
  );
  static const _inactiveScale = 12 / 18;

  late final _scroll = ScrollController(
    initialScrollOffset: widget.session.scrollOffset,
    keepScrollOffset: false,
  );
  final _lineKeys = <int, GlobalKey>{};
  final _lineListKey = GlobalKey();
  int _active = -1;
  bool get _followActive => widget.session.followActive;
  bool _positioning = false;
  bool _tickersEnabled = true;
  int _scrollRequest = 0;

  @override
  void initState() {
    super.initState();
    widget.player.positionChanges.addListener(_onPosition);
    _active = widget.lyrics.activeIndex(widget.player.position);
    _positioning = _followActive && _active >= 0;
    _scheduleScroll();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickersEnabled = TickerMode.valuesOf(context).enabled;
    if (_tickersEnabled == tickersEnabled) return;
    _tickersEnabled = tickersEnabled;
    // Finish following offstage even when the visibility wrapper mutes tickers.
    if (!tickersEnabled) _scheduleScroll();
  }

  @override
  void didUpdateWidget(_SyncedLyrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.positionChanges.removeListener(_onPosition);
      widget.player.positionChanges.addListener(_onPosition);
    }
    if (oldWidget.lyrics != widget.lyrics ||
        oldWidget.player != widget.player) {
      widget.session.followActive = true;
      _active = widget.lyrics.activeIndex(widget.player.position);
      _scheduleScroll();
    }
  }

  @override
  void dispose() {
    widget.player.positionChanges.removeListener(_onPosition);
    _scroll.dispose();
    super.dispose();
  }

  void _onPosition() {
    final next = widget.lyrics.activeIndex(widget.player.position);
    if (next == _active) return;
    setState(() => _active = next);
    _scheduleScroll();
  }

  void _resumeFollow() {
    setState(() {
      widget.session.followActive = true;
      _active = widget.lyrics.activeIndex(widget.player.position);
    });
    _scheduleScroll();
  }

  void _scheduleScroll() {
    final request = ++_scrollRequest;
    final index = _active;
    if (!_followActive) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _scrollToActive(index, request);
      if (mounted && request == _scrollRequest && _positioning) {
        setState(() => _positioning = false);
      }
    });
  }

  Future<void> _scrollToActive(int index, int request) async {
    if (!mounted || request != _scrollRequest || !_scroll.hasClients) return;
    if (index < 0) {
      _scroll.jumpTo(0);
      return;
    }

    final lineKey = _lineKeys.putIfAbsent(index, GlobalKey.new);
    final binding = WidgetsBinding.instance;
    var lower = 0.0;
    double? upper;
    for (var attempt = 0; attempt < 24; attempt++) {
      if (!mounted ||
          request != _scrollRequest ||
          !_followActive ||
          !_scroll.hasClients) {
        return;
      }

      final position = _scroll.position;
      final target = lineKey.currentContext?.findRenderObject();
      if (target != null && target.attached) {
        await position.ensureVisible(
          target,
          alignment: .5,
          duration:
              _positioning ||
                  !_tickersEnabled ||
                  MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
        return;
      }

      final list =
          _lineListKey.currentContext?.findRenderObject() as RenderSliverList?;
      final first = list?.firstChild;
      final last = list?.lastChild;
      final max = position.maxScrollExtent;
      if (list == null || first == null || last == null || max <= 0) return;

      // The estimated extent can change as wrapped rows are laid out. Only
      // narrow the search using offsets where the laid-out rows passed the target.
      final pixels = position.pixels.clamp(0.0, max);
      if (index < list.indexOf(first)) {
        upper = pixels;
      } else if (index > list.indexOf(last)) {
        lower = pixels;
      }

      final high = math.min(upper ?? max, max);
      final low = math.min(lower, high);
      final proportional = index / (widget.lyrics.lines.length - 1) * max;
      final offset = attempt == 0 && proportional > low && proportional < high
          ? proportional
          : low + (high - low) / 2;
      if (offset == pixels) return;

      position.jumpTo(offset);
      binding.ensureVisualUpdate();
      await binding.endOfFrame;
    }
  }

  double _estimatedRowHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(_lineStyle.fontSize!) *
          _lineStyle.height! +
      AppSpacing.s * 2;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final transition =
        !_tickersEnabled || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final verticalInset = math.max(
      widget.inset,
      (widget.size - _estimatedRowHeight(context)) / 2,
    );
    final content = Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            // Programmatic scrolling emits neither a drag start nor a non-idle user direction.
            final userScroll =
                (notification is ScrollStartNotification &&
                    notification.dragDetails != null) ||
                (notification is UserScrollNotification &&
                    notification.direction != ScrollDirection.idle);
            if (notification.depth == 0 && userScroll && _followActive) {
              _scrollRequest++;
              setState(() => widget.session.followActive = false);
            }
            return false;
          },
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  widget.inset,
                  verticalInset,
                  widget.inset,
                  verticalInset,
                ),
                sliver: SliverList.builder(
                  key: _lineListKey,
                  itemCount: widget.lyrics.lines.length,
                  itemBuilder: (context, index) {
                    final line = widget.lyrics.lines[index];
                    final active = index == _active;
                    final distance = (index - math.max(0, _active)).abs();
                    final emphasis = active
                        ? 1.0
                        : switch (distance) {
                            <= 1 => .64,
                            2 => .55,
                            _ => .46,
                          };
                    return Semantics(
                      key: _lineKeys.putIfAbsent(index, GlobalKey.new),
                      selected: active,
                      child: InkWell(
                        key: ValueKey('lyrics-line-$index'),
                        onTap: widget.player.canSeek
                            ? () => unawaited(widget.player.seek(line.time))
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.s,
                          ),
                          // Keep wrapping and row height stable as the emphasis changes.
                          child: AnimatedScale(
                            scale: active ? 1 : _inactiveScale,
                            duration: transition,
                            curve: Curves.easeOut,
                            child: AnimatedDefaultTextStyle(
                              duration: transition,
                              curve: Curves.easeOut,
                              style: _lineStyle.copyWith(
                                color: Color.lerp(
                                  palette.raised,
                                  palette.text,
                                  emphasis,
                                ),
                              ),
                              child: Text(
                                line.text,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        if (!_followActive)
          PositionedDirectional(
            end: widget.size < 160 ? 6 : AppSpacing.s,
            bottom: widget.size < 160 ? 6 : AppSpacing.s,
            child: IconButton(
              key: const ValueKey('lyrics-sync-active'),
              tooltip: 'Jump to current lyric',
              onPressed: _resumeFollow,
              icon: const Icon(Icons.sync_rounded, size: 18),
              style: IconButton.styleFrom(
                fixedSize: Size.square(widget.size < 160 ? 36 : controlHeight),
                minimumSize: Size.zero,
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: AppRadius.shape,
                backgroundColor: palette.raisedAlt,
                foregroundColor: palette.text,
                side: BorderSide(color: palette.line),
              ).copyWith(overlayColor: palette.inkOverlay),
            ),
          ),
      ],
    );
    return Visibility(
      visible: !_positioning,
      maintainState: true,
      child: content,
    );
  }
}
