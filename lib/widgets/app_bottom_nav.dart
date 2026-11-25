import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class AppBottomNav extends StatelessWidget {
  const AppBottomNav({super.key, required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  static const _destinations = [
    (Icons.audiotrack_rounded, 'Tracks'),
    (Icons.library_music_outlined, 'Library'),
    (Icons.file_upload_outlined, 'Import'),
    (Icons.settings_outlined, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) => Material(
    color: context.palette.surface,
    child: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Row(
            children: [
              for (var i = 0; i < _destinations.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    child: Semantics(
                      label: _destinations[i].$2,
                      selected: i == index,
                      button: true,
                      child: Tooltip(
                        message: _destinations[i].$2,
                        excludeFromSemantics: true,
                        child: InkWell(
                          borderRadius: AppRadius.standard,
                          overlayColor: context.palette.inkOverlay,
                          onTap: () => onSelect(i),
                          child: SizedBox(
                            height: 48,
                            child: Center(
                              child: AnimatedContainer(
                                key: ValueKey('nav-indicator-$i'),
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 140),
                                curve: Curves.easeOut,
                                width: 48,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: i == index
                                      ? context.palette.selection
                                      : Colors.transparent,
                                  borderRadius: AppRadius.standard,
                                ),
                                child: Icon(
                                  _destinations[i].$1,
                                  size: 22,
                                  color: i == index
                                      ? context.palette.primary
                                      : context.palette.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
