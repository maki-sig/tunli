import 'dart:async';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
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

class _MiniPlayerCard extends StatefulWidget {
  const _MiniPlayerCard({required this.player, required this.track});

  final PlayerController player;
  final Track track;

  @override
  State<_MiniPlayerCard> createState() => _MiniPlayerCardState();
}

class _MiniPlayerCardState extends State<_MiniPlayerCard>
    with SingleTickerProviderStateMixin {
  static const _maxOffset = 56.0;
  static const _swipeDistance = 40.0;
  static const _swipeVelocity = 300.0;

  late final _slide = AnimationController.unbounded(vsync: this);
  Offset? _dragStart;

  void _startDrag(DragStartDetails details) {
    _slide.stop();
    _dragStart = details.globalPosition;
  }

  void _updateDrag(DragUpdateDetails details) {
    final start = _dragStart;
    if (start == null) return;

    final movement = details.globalPosition - start;
    if (movement.dx.abs() <= movement.dy.abs()) {
      _slide.value = 0;
      return;
    }
    final current = _slide.value;
    final resistance = 1 - (current.abs() / _maxOffset).clamp(0.0, 0.85);
    _slide.value = (current + details.delta.dx * resistance).clamp(
      -_maxOffset,
      _maxOffset,
    );
  }

  void _endDrag(DragEndDetails details) {
    final start = _dragStart;
    if (start != null) {
      final movement = details.globalPosition - start;
      if (movement.dx.abs() > movement.dy.abs()) {
        final velocity = details.primaryVelocity ?? 0;
        final direction = movement.dx.abs() >= _swipeDistance
            ? movement.dx
            : (velocity.abs() >= _swipeVelocity ? velocity : 0.0);
        if (direction < 0) unawaited(widget.player.next());
        if (direction > 0) unawaited(widget.player.previous());
      }
    }
    _resetDrag();
  }

  void _resetDrag() {
    _dragStart = null;
    if (_slide.value == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _slide.value = 0;
    } else if (!_slide.isAnimating) {
      _slide.animateTo(
        0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return SafeArea(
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
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Mini player',
            customSemanticsActions: {
              const CustomSemanticsAction(label: 'Next track'): player.next,
              const CustomSemanticsAction(label: 'Previous track'):
                  player.previous,
            },
            child: Listener(
              // The drag recognizer can report an end for an accepted drag that was canceled.
              onPointerCancel: (_) => _resetDrag(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragStart: _startDrag,
                onHorizontalDragUpdate: _updateDrag,
                onHorizontalDragEnd: _endDrag,
                onHorizontalDragCancel: _resetDrag,
                child: Material(
                  key: const ValueKey('mini-player'),
                  color: context.palette.raised,
                  shape: RoundedRectangleBorder(
                    borderRadius: AppRadius.standard,
                    side: BorderSide(color: context.palette.lineStrong),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: AnimatedBuilder(
                    animation: _slide,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(_slide.value, 0),
                      child: child,
                    ),
                    child: _controls(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _controls(BuildContext context) {
    final player = widget.player;
    final track = widget.track;
    return SizedBox(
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
                          child: CircularProgressIndicator(strokeWidth: 2),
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
    );
  }
}
