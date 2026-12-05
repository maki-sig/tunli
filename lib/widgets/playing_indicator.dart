import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class PlayingIndicator extends StatelessWidget {
  const PlayingIndicator({
    super.key,
    required this.current,
    required this.playing,
  });

  final bool current, playing;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 24,
    child: current
        ? Semantics(
            label: playing ? 'Playing' : 'Paused',
            child: Icon(
              playing ? Icons.graphic_eq_rounded : Icons.pause_rounded,
              size: playing ? 16 : 15,
              color: playing ? context.palette.text : context.palette.muted,
            ),
          )
        : null,
  );
}
