import 'package:material_ui/material_ui.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../playback/player_controller.dart';
import 'player_timeline.dart';

Future<void> openAbLoopSheet(BuildContext context, PlayerController player) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      sheetAnimationStyle: modalAnimation(context),
      builder: (_) => _AbLoopSheet(player: player),
    );

class _AbLoopSheet extends StatefulWidget {
  const _AbLoopSheet({required this.player});

  final PlayerController player;

  @override
  State<_AbLoopSheet> createState() => _AbLoopSheetState();
}

class _AbLoopSheetState extends State<_AbLoopSheet> {
  String? _error;
  bool _seeking = false;

  Future<void> _seek(Duration position) async {
    if (_seeking) return;
    setState(() {
      _seeking = true;
      _error = null;
    });
    try {
      await widget.player.seek(position);
    } finally {
      if (mounted) setState(() => _seeking = false);
    }
  }

  String _point(Duration? point) {
    if (point == null) return '--:--';
    final time = clockTime(point);
    final tenths = (point.inMilliseconds % 1000) ~/ 100;
    return tenths == 0 ? time : '$time.$tenths';
  }

  void _setA() {
    final applied = widget.player.setLoopA();
    setState(
      () => _error = applied
          ? null
          : 'Set A at least 0.5 seconds before the end.',
    );
  }

  void _setB() {
    final applied = widget.player.setLoopB();
    setState(
      () => _error = applied ? null : 'Set B at least 0.5 seconds after A.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.l,
          AppSpacing.s,
          AppSpacing.l,
          AppSpacing.l,
        ),
        child: ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final (start, end) = player.abLoop;
            final pointStyle = context.metaText.copyWith(
              fontFeatures: tabularFigures,
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: const Text('A-B loop', style: dialogTitle),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close A-B loop',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ],
                ),
                Wrap(
                  spacing: AppSpacing.l,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('A: ${_point(start)}', style: pointStyle),
                    Text('B: ${_point(end)}', style: pointStyle),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        player.isAbLoopActive ? 'Loop on' : 'Loop off',
                        style: context.metaText.copyWith(
                          color: player.isAbLoopActive
                              ? context.palette.primary
                              : context.palette.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error case final error?) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: context.metaText.copyWith(
                        color: context.palette.error,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.xs),
                PlayerTimeline(
                  key: ValueKey(player.current?.id),
                  player: player,
                  seekBarKey: const ValueKey('ab-loop-progress'),
                  keyboardStep: PlayerController.minimumLoopGap,
                  enabled: !_seeking,
                  onSeek: _seek,
                ),
                const SizedBox(height: AppSpacing.s),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: player.canSeek && !_seeking ? _setA : null,
                        child: const Text('Set A'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.s),
                    Expanded(
                      child: OutlinedButton(
                        onPressed:
                            player.canSeek && !_seeking && player.hasLoopA
                            ? _setB
                            : null,
                        child: const Text('Set B'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Clear loop',
                      style: context.palette.searchActionStyle,
                      icon: const Icon(Icons.restart_alt_rounded, size: 21),
                      onPressed: player.hasLoopA
                          ? () {
                              player.clearAbLoop();
                              setState(() => _error = null);
                            }
                          : null,
                    ),
                    const SizedBox(width: AppSpacing.s),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
