import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../playback/player_controller.dart';

String formatPlaybackSpeed(double speed) {
  final value = speed.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '${value}x';
}

Future<void> openPlaybackSpeedSheet(
  BuildContext context,
  PlayerController player,
) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  sheetAnimationStyle: modalAnimation(context),
  builder: (_) => _PlaybackSpeedSheet(player: player),
);

class _PlaybackSpeedSheet extends StatefulWidget {
  const _PlaybackSpeedSheet({required this.player});

  final PlayerController player;

  @override
  State<_PlaybackSpeedSheet> createState() => _PlaybackSpeedSheetState();
}

class _PlaybackSpeedSheetState extends State<_PlaybackSpeedSheet> {
  static const _presets = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  double? _draft;
  bool _applying = false;
  bool _failed = false;

  Future<void> _select(double speed) async {
    if (_applying) return;
    setState(() {
      _draft = speed;
      _applying = true;
      _failed = false;
    });
    final player = widget.player;
    final applied = player.speed == speed || await player.setSpeed(speed);
    if (!mounted) return;
    setState(() {
      _draft = null;
      _applying = false;
      _failed = !applied;
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.l,
        AppSpacing.s,
        AppSpacing.l,
        AppSpacing.l,
      ),
      child: ListenableBuilder(
        listenable: widget.player,
        builder: (context, _) {
          final current = (_draft ?? widget.player.speed).clamp(
            _presets.first,
            _presets.last,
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
                      child: const Text('Playback speed', style: dialogTitle),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close playback speed',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              Text(
                formatPlaybackSpeed(current),
                textAlign: TextAlign.center,
                style: dialogTitle,
              ),
              SizedBox(
                height: controlHeight,
                child: Slider(
                  value: current,
                  min: _presets.first,
                  max: _presets.last,
                  divisions: _presets.length - 1,
                  label: 'Playback speed',
                  showValueIndicator: ShowValueIndicator.never,
                  semanticFormatterCallback: formatPlaybackSpeed,
                  onChanged: _applying
                      ? null
                      : (speed) => setState(() => _draft = speed),
                  onChangeEnd: _select,
                ),
              ),
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final speed in [0.5, 1.0, 1.5, 2.0])
                        Text(
                          formatPlaybackSpeed(speed),
                          style: context.metaText,
                        ),
                    ],
                  ),
                ),
              ),
              if (_failed) ...[
                const SizedBox(height: AppSpacing.xs),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'Playback speed could not be changed.',
                    style: context.metaText.copyWith(
                      color: context.palette.error,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );
}
