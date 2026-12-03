import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class AppBottomNav extends StatefulWidget {
  const AppBottomNav({super.key, required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  State<AppBottomNav> createState() => _AppBottomNavState();
}

class _AppBottomNavState extends State<AppBottomNav> {
  static const _destinations = [
    (Icons.audiotrack_rounded, 'Tracks'),
    (Icons.library_music_outlined, 'Library'),
    (Icons.queue_music_rounded, 'Playlists'),
    (Icons.file_upload_outlined, 'Import'),
    (Icons.settings_outlined, 'Settings'),
  ];

  static const _transitionCurve = Curves.easeInOut;

  int? _hovered;
  int? _focused;

  void _setHovered(int i, bool value) {
    if (value && _hovered != i) {
      setState(() => _hovered = i);
    } else if (!value && _hovered == i) {
      setState(() => _hovered = null);
    }
  }

  void _setFocused(int i, bool value) {
    if (value && _focused != i) {
      setState(() => _focused = i);
    } else if (!value && _focused == i) {
      setState(() => _focused = null);
    }
  }

  Color _tint(AppPalette palette, int i) {
    if (i == widget.index) return palette.selection;
    if (i == _focused) return palette.focus;
    if (i == _hovered) return palette.playing;
    // Same RGB as the tint, alpha only, so the fade never passes through
    // translucent black (which reads as a blink in dark mode).
    return palette.selection.withValues(alpha: 0);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return Material(
      color: palette.surface,
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: Row(
              children: [
                for (var i = 0; i < _destinations.length; i++)
                  Expanded(child: _destination(i, palette, duration)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _destination(int i, AppPalette palette, Duration duration) {
    final selected = i == widget.index;
    final (icon, label) = _destinations[i];
    final iconColor = selected ? palette.primary : palette.muted;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: Semantics(
        label: label,
        selected: selected,
        button: true,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: InkWell(
            borderRadius: AppRadius.standard,
            // One tint layer: the container below owns hover, focus, active.
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            splashFactory: NoSplash.splashFactory,
            onHover: (value) => _setHovered(i, value),
            onFocusChange: (value) => _setFocused(i, value),
            onTap: () => widget.onSelect(i),
            child: AnimatedContainer(
              key: ValueKey('nav-indicator-$i'),
              duration: duration,
              curve: _transitionCurve,
              height: 48,
              decoration: BoxDecoration(
                color: _tint(palette, i),
                borderRadius: AppRadius.standard,
              ),
              child: Center(
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(begin: iconColor, end: iconColor),
                  duration: duration,
                  curve: _transitionCurve,
                  builder: (context, color, _) =>
                      Icon(icon, size: 22, color: color),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
