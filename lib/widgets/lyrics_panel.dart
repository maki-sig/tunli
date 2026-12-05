import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderSliverList, ScrollDirection;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/lyrics.dart';
import '../core/lyrics_picker.dart';
import '../core/theme.dart';
import '../data/lrclib_client.dart';
import '../models/track.dart';
import '../playback/player_controller.dart';
import '../state/library_controller.dart';
import '../state/player_lyrics_session.dart';
import 'lyrics_form_dialog.dart';
import 'lyrics_search_dialog.dart';
import 'lyrics_timing_dialog.dart';
import 'popup_action_label.dart';

class LyricsPanel extends StatefulWidget {
  const LyricsPanel({
    super.key,
    required this.track,
    required this.player,
    required this.library,
    required this.session,
    required this.size,
    this.lrclibClient,
  });

  final Track track;
  final LrclibClient? lrclibClient;
  final PlayerController player;
  final LibraryController library;
  final TrackLyricsState session;
  final double size;

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

enum _LyricsAction {
  automatic,
  details,
  chooseVersion,
  edit,
  adjustTiming,
  remove,
  importFile,
}

class _LyricsPanelState extends State<LyricsPanel> {
  late final Future<Lyrics?> _lyrics = widget.session.load(_load);
  ScrollController? _plainScroll;
  LrclibClient? _ownedClient;
  _LyricsAction? _busy;
  Lyrics? _timingPreview;

  LrclibClient get _client =>
      widget.lrclibClient ?? (_ownedClient ??= LrclibClient());

  @override
  void dispose() {
    _plainScroll?.dispose();
    _ownedClient?.close();
    super.dispose();
  }

  Future<Lyrics?> _load() async {
    if (widget.track.lyricsPath == null) return null;
    final source = await widget.library.lyricsText(widget.track.id);
    return source == null ? null : parseLyrics(source);
  }

  Future<LrclibLyrics> _searchAutomatically() async {
    final track = widget.track;
    final results = await _searchCurrentTrack();
    final result = bestLyricsMatch(
      results,
      trackName: track.title,
      artistName: track.artist,
    );
    if (result == null) throw const FormatException('No lyrics found online.');
    return result;
  }

  Future<LrclibLyrics?> _searchWithDetails() {
    final track = widget.track;
    final client = _client;
    return showDialog<LrclibLyrics>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => LyricsSearchDialog(
        client: client,
        trackName: track.title,
        artistName: track.artist,
      ),
    );
  }

  Future<List<LrclibLyrics>> _searchCurrentTrack() => _client.search(
    trackName: widget.track.title,
    artistName: widget.track.artist,
  );

  Future<LrclibLyrics?> _chooseVersion() async {
    final results = (await _searchCurrentTrack())
        .where((result) => result.usable)
        .toList();
    if (!mounted) return null;
    if (results.isEmpty) throw const FormatException('No lyrics found online.');
    return showDialog<LrclibLyrics>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => LyricsFormDialog(
        title: 'Choose a version',
        width: 560,
        scrollable: false,
        content: SizedBox(
          height: math.min(520, MediaQuery.sizeOf(context).height * .55),
          child: Column(
            children: [
              Expanded(
                child: ListView.builder(
                  primary: false,
                  itemCount: results.length,
                  itemBuilder: (_, index) => LyricsSearchResultTile(
                    index: index,
                    result: results[index],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.s),
              Text(
                'Lyrics results are provided by LRCLIB. Availability and accuracy may vary.',
                style: context.metaText,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<({Uint8List bytes, String extension})?> _editLyrics() async {
    final track = widget.track;
    final original = await widget.library.lyricsText(track.id);
    if (!mounted) return null;
    if (original == null) {
      throw const FormatException('The lyrics file could not be read.');
    }
    final form = GlobalKey<FormState>();
    var text = original;
    final edited = await showDialog<String>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => LyricsFormDialog(
        title: 'Edit lyrics',
        width: 720,
        content: Form(
          key: form,
          child: Semantics(
            label: 'Lyrics',
            child: TextFormField(
              key: const ValueKey('lyrics-editor-text'),
              initialValue: original,
              style: bodyText,
              minLines: 10,
              maxLines: 18,
              onChanged: (value) => text = value,
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'Enter some lyrics.' : null,
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, text.trim());
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (edited == null) return null;
    final extension = p.extension(track.lyricsPath ?? '').toLowerCase();
    return (
      bytes: Uint8List.fromList(utf8.encode(edited)),
      extension: extension == '.lrc' ? 'lrc' : 'txt',
    );
  }

  Future<({Uint8List bytes, String extension})?> _adjustTiming() async {
    final source = await widget.library.lyricsText(widget.track.id);
    if (!mounted) return null;
    if (source == null) {
      throw const FormatException('The lyrics file could not be read.');
    }
    final offset = await showDialog<int>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => LyricsTimingDialog(
        source: source,
        onPreview: (lyrics) {
          if (mounted) setState(() => _timingPreview = lyrics);
        },
      ),
    );
    if (offset == null) return null;
    return (
      bytes: Uint8List.fromList(utf8.encode(applyLrcOffset(source, offset))),
      extension: 'lrc',
    );
  }

  Future<void> _removeLyrics() async {
    final confirmed = await showDialog<bool>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => AlertDialog(
        title: const Text('Remove lyrics?'),
        content: const Text('Remove the lyrics file from this track?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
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
    if (!mounted || confirmed != true) return;
    await widget.library.removeLyrics(widget.track.id);
  }

  Future<void> _runAction(_LyricsAction action) async {
    if (_busy != null) return;
    setState(() => _busy = action);
    try {
      if (action == _LyricsAction.remove) {
        await _removeLyrics();
        return;
      }
      final file = switch (action) {
        _LyricsAction.automatic => lyricsPayload(await _searchAutomatically()),
        _LyricsAction.details || _LyricsAction.chooseVersion =>
          switch (await (action == _LyricsAction.details
              ? _searchWithDetails()
              : _chooseVersion())) {
            final result? => lyricsPayload(result),
            null => null,
          },
        _LyricsAction.edit => await _editLyrics(),
        _LyricsAction.adjustTiming => await _adjustTiming(),
        _LyricsAction.importFile => await pickLyrics(),
        _LyricsAction.remove => null,
      };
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
                : action == _LyricsAction.remove
                ? 'The lyrics file could not be removed.'
                : 'The lyrics file could not be added.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
          _timingPreview = null;
        });
      }
    }
  }

  Widget _action(
    _LyricsAction action,
    String key,
    IconData icon,
    String label,
  ) => OutlinedButton(
    key: ValueKey(key),
    onPressed: _busy == null ? () => _runAction(action) : null,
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
        if (_busy == action) const _LyricsProgress() else Icon(icon, size: 16),
        Text(label, textAlign: TextAlign.center),
      ],
    ),
  );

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
        return Stack(
          fit: StackFit.expand,
          children: [
            if (lyrics.synced)
              _SyncedLyrics(
                lyrics: _timingPreview ?? lyrics,
                session: widget.session,
                player: widget.player,
                size: widget.size,
                inset: inset,
              )
            else
              SingleChildScrollView(
                controller: _plainScroll ??= ScrollController(
                  initialScrollOffset: widget.session.scrollOffset,
                  keepScrollOffset: false,
                ),
                primary: false,
                padding: EdgeInsets.fromLTRB(
                  inset,
                  inset + (compact ? 36 : 44),
                  inset,
                  inset,
                ),
                child: Text(
                  lyrics.lines.map((line) => line.text).join('\n'),
                  style: bodyText.copyWith(color: palette.muted, height: 1.6),
                ),
              ),
            PositionedDirectional(
              top: compact ? 6 : AppSpacing.s,
              end: compact ? 6 : AppSpacing.s,
              child: _menu(context, compact ? 36 : 44, synced: lyrics.synced),
            ),
          ],
        );
      },
    );
  }

  Widget _menu(BuildContext context, double size, {required bool synced}) =>
      PopupMenuButton<_LyricsAction>(
        key: const ValueKey('lyrics-menu'),
        tooltip: 'Lyrics options',
        enabled: _busy == null,
        padding: EdgeInsets.zero,
        style: context.palette.searchActionStyle.copyWith(
          fixedSize: WidgetStatePropertyAll(Size.square(size)),
          minimumSize: const WidgetStatePropertyAll(Size.zero),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: _busy == null
            ? const Icon(Icons.more_horiz_rounded, size: 18)
            : const _LyricsProgress(),
        popUpAnimationStyle: modalAnimation(context),
        onSelected: _runAction,
        itemBuilder: (_) => [
          for (final (action, key, icon, label) in [
            (
              _LyricsAction.edit,
              'lyrics-menu-edit',
              Icons.edit_note_rounded,
              'Edit lyrics',
            ),
            if (synced)
              (
                _LyricsAction.adjustTiming,
                'lyrics-menu-adjust-timing',
                Icons.schedule_rounded,
                'Adjust timing',
              ),
            (
              _LyricsAction.automatic,
              'lyrics-menu-search-again',
              Icons.travel_explore_rounded,
              'Search again',
            ),
            (
              _LyricsAction.details,
              'lyrics-menu-search-details',
              Icons.manage_search_rounded,
              'Search with different details',
            ),
            (
              _LyricsAction.chooseVersion,
              'lyrics-menu-choose-version',
              Icons.list_alt_rounded,
              'Choose a version',
            ),
            (
              _LyricsAction.remove,
              'lyrics-menu-remove',
              Icons.delete_outline_rounded,
              'Remove lyrics',
            ),
          ])
            PopupMenuItem(
              value: action,
              key: ValueKey(key),
              child: PopupActionLabel(icon: icon, label: label),
            ),
        ],
      );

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
                const SizedBox(height: AppSpacing.l),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 184),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpacing.s,
                      children: [
                        _action(
                          _LyricsAction.automatic,
                          'lyrics-search-online',
                          Icons.search_rounded,
                          'Search online',
                        ),
                        _action(
                          _LyricsAction.importFile,
                          'lyrics-import',
                          Icons.upload_file_rounded,
                          'Import .lrc or .txt file',
                        ),
                      ],
                    ),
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
