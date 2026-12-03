import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../core/lyrics.dart';
import '../core/lyrics_picker.dart';
import '../core/theme.dart';
import '../models/track.dart';
import '../playback/player_controller.dart';
import '../state/library_controller.dart';

class LyricsPanel extends StatefulWidget {
  const LyricsPanel({
    super.key,
    required this.track,
    required this.player,
    required this.library,
    required this.size,
  });

  final Track track;
  final PlayerController player;
  final LibraryController library;
  final double size;

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel> {
  late Future<Lyrics?> _lyrics;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _lyrics = _load();
  }

  @override
  void didUpdateWidget(LyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.lyricsPath != widget.track.lyricsPath ||
        oldWidget.track.id != widget.track.id ||
        oldWidget.library != widget.library) {
      _lyrics = _load();
    }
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
        child: _content(context, inset, compact),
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
            player: widget.player,
            size: widget.size,
            inset: inset,
          );
        }
        return SingleChildScrollView(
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
    required this.player,
    required this.size,
    required this.inset,
  });

  final Lyrics lyrics;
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

  final _scroll = ScrollController();
  int _active = -1;
  bool _followActive = true;
  int _scrollRequest = 0;

  @override
  void initState() {
    super.initState();
    widget.player.positionChanges.addListener(_onPosition);
    _active = widget.lyrics.activeIndex(widget.player.position);
    _scheduleScroll();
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
      _followActive = true;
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
      _followActive = true;
      _active = widget.lyrics.activeIndex(widget.player.position);
    });
    _scheduleScroll(includeStart: true);
  }

  void _scheduleScroll({bool includeStart = false}) {
    final request = ++_scrollRequest;
    final index = _active;
    if (!_followActive || (index < 0 && !includeStart)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != _scrollRequest || !_scroll.hasClients) return;
      unawaited(_centerLine(index, request));
    });
  }

  Future<void> _centerLine(int index, int request) async {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    const curve = Curves.easeOut;
    final position = _scroll.position;
    final target = index < 0 ? null : widget.lyrics.lines[index];
    final render = target == null
        ? null
        : GlobalObjectKey(target).currentContext?.findRenderObject();
    if (render != null && render.attached) {
      await position.ensureVisible(
        render,
        alignment: .5,
        duration: duration,
        curve: curve,
      );
      return;
    }

    final rowHeight = _estimatedRowHeight(context);
    final offset = (math.max(index, 0) * rowHeight).clamp(
      0.0,
      position.maxScrollExtent,
    );
    if (duration == Duration.zero) {
      position.jumpTo(offset);
    } else {
      await position.animateTo(offset, duration: duration, curve: curve);
    }
    if (!mounted ||
        request != _scrollRequest ||
        !_scroll.hasClients ||
        target == null) {
      return;
    }
    final built = GlobalObjectKey(target).currentContext?.findRenderObject();
    if (built != null && built.attached) {
      await _scroll.position.ensureVisible(
        built,
        alignment: .5,
        duration: duration,
        curve: curve,
      );
    }
  }

  double _estimatedRowHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(_lineStyle.fontSize!) *
          _lineStyle.height! +
      AppSpacing.s * 2;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final transition = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final verticalInset = math.max(
      widget.inset,
      (widget.size - _estimatedRowHeight(context)) / 2,
    );
    return Stack(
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
              setState(() => _followActive = false);
            }
            return false;
          },
          child: ListView.builder(
            controller: _scroll,
            padding: EdgeInsets.fromLTRB(
              widget.inset,
              verticalInset,
              widget.inset,
              verticalInset,
            ),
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
                key: GlobalObjectKey(line),
                selected: active,
                child: InkWell(
                  key: ValueKey('lyrics-line-$index'),
                  onTap: widget.player.canSeek
                      ? () => unawaited(widget.player.seek(line.time))
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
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
                        child: Text(line.text, textAlign: TextAlign.center),
                      ),
                    ),
                  ),
                ),
              );
            },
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
  }
}
