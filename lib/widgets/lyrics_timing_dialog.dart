import 'package:material_ui/material_ui.dart';

import '../core/lyrics.dart';
import '../core/theme.dart';

class LyricsTimingDialog extends StatefulWidget {
  const LyricsTimingDialog({
    super.key,
    required this.source,
    required this.onPreview,
  });

  final String source;
  final ValueChanged<Lyrics> onPreview;

  @override
  State<LyricsTimingDialog> createState() => _LyricsTimingDialogState();
}

class _LyricsTimingDialogState extends State<LyricsTimingDialog> {
  late int _offset = readLrcOffset(widget.source);

  void _setOffset(int offset) {
    if (offset == _offset) return;
    setState(() {
      _offset = offset;
    });
    widget.onPreview(parseLyrics(applyLrcOffset(widget.source, offset)));
  }

  @override
  Widget build(BuildContext context) {
    final shift = (_offset / 1000).toStringAsFixed(_offset % 100 == 0 ? 1 : 3);
    final sign = _offset > 0 ? '+' : '';
    final stepStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      iconSize: 18,
    );
    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                _offset == 0
                    ? 'Adjust timing'
                    : 'Adjust timing: $sign$shift'
                          's',
              ),
            ),
          ),
          IconButton(
            tooltip: 'Close timing adjustment',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close, size: 20),
          ),
        ],
      ),
      scrollable: true,
      content: SizedBox(
        width: 340,
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _setOffset(_offset - 500),
                style: stepStyle,
                icon: const Icon(Icons.remove_rounded),
                label: const Text('Later'),
              ),
            ),
            const SizedBox(width: AppSpacing.s),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _setOffset(_offset + 500),
                style: stepStyle,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Earlier'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        IconButton(
          tooltip: 'Reset to default',
          style: context.palette.searchActionStyle,
          onPressed: () => _setOffset(0),
          icon: const Icon(Icons.restart_alt_rounded, size: 21),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _offset),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
