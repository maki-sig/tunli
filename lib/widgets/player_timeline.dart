import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../playback/player_controller.dart';
import 'seek_bar.dart';

class PlayerTimeline extends StatefulWidget {
  const PlayerTimeline({
    super.key,
    required this.player,
    required this.seekBarKey,
    this.timeGap = 0,
    this.keyboardStep = const Duration(seconds: 10),
    this.enabled = true,
    this.onSeek,
  });

  final PlayerController player;
  final Key seekBarKey;
  final double timeGap;
  final Duration keyboardStep;
  final bool enabled;
  final Future<void> Function(Duration)? onSeek;

  @override
  State<PlayerTimeline> createState() => _PlayerTimelineState();
}

class _PlayerTimelineState extends State<PlayerTimeline> {
  double? _preview;

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return ListenableBuilder(
      listenable: Listenable.merge([player, player.positionChanges]),
      builder: (context, _) {
        final duration = player.duration;
        final canSeek = widget.enabled && player.canSeek;
        final (start, end) = player.abLoop;
        final total = duration.inMicroseconds;
        final range = total > 0 && start != null && end != null
            ? (
                start: start.inMicroseconds / total,
                end: end.inMicroseconds / total,
              )
            : null;
        final rangeDescription = range == null
            ? null
            : 'A-B loop from ${clockTime(start!)} to ${clockTime(end!)}';
        Duration positionAt(double fraction) =>
            Duration(microseconds: (total * fraction).round());
        final preview = canSeek ? _preview : null;
        final position = preview == null
            ? player.position
            : positionAt(preview);
        final style = context.metaText.copyWith(fontFeatures: tabularFigures);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SeekBar(
              key: widget.seekBarKey,
              progress: player.progress,
              hitHeight: 32,
              trackHeight: 4,
              color: context.palette.primary,
              trackColor: context.palette.progressTrack,
              loopRange: range,
              loopDescription: rangeDescription,
              keyboardStep: canSeek
                  ? widget.keyboardStep.inMicroseconds / total
                  : .05,
              onSeekStart: (value) => setState(() => _preview = value),
              onSeekUpdate: (value) => setState(() => _preview = value),
              onSeekCancel: () => setState(() => _preview = null),
              onSeekEnd: canSeek
                  ? (value) {
                      setState(() => _preview = null);
                      unawaited(
                        (widget.onSeek ?? player.seek)(positionAt(value)),
                      );
                    }
                  : null,
            ),
            SizedBox(height: widget.timeGap),
            LayoutBuilder(
              builder: (context, constraints) => FittedBox(
                fit: BoxFit.scaleDown,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: constraints.maxWidth),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(clockTime(position), style: style),
                      const SizedBox(width: AppSpacing.xs),
                      Text(clockTime(duration), style: style),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
