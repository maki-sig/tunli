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
  bool _applying = false;
  bool _failed = false;

  Future<void> _select(double? speed) async {
    if (speed == null || _applying) return;
    setState(() {
      _applying = true;
      _failed = false;
    });
    final applied = await widget.player.setSpeed(speed);
    if (!mounted) return;
    if (applied && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    } else {
      setState(() {
        _applying = false;
        _failed = !applied;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.edge,
        AppSpacing.s,
        AppSpacing.edge,
        AppSpacing.l,
      ),
      child: ListenableBuilder(
        listenable: widget.player,
        builder: (context, _) {
          final current = widget.player.speed;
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
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (!_presets.contains(current))
                Text(
                  'Current speed ${formatPlaybackSpeed(current)}',
                  style: context.metaText,
                ),
              RadioGroup<double>(
                groupValue: current,
                onChanged: _select,
                child: Column(
                  children: [
                    for (final speed in _presets)
                      RadioListTile<double>(
                        value: speed,
                        enabled: !_applying,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          speed == 1
                              ? '1x (Normal)'
                              : formatPlaybackSpeed(speed),
                          style: bodyText,
                        ),
                      ),
                  ],
                ),
              ),
              if (_failed)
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
          );
        },
      ),
    ),
  );
}
