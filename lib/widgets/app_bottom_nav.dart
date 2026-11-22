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
  ];

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: Row(
                children: [
                  for (var i = 0; i < _destinations.length; i++)
                    Expanded(
                      child: Semantics(
                        selected: i == index,
                        button: true,
                        child: InkWell(
                          onTap: () => onSelect(i),
                          child: SizedBox(
                            height: 63,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (i == index)
                                  const Align(
                                    alignment: Alignment.topCenter,
                                    child: SizedBox(
                                      height: 2,
                                      width: 36,
                                      child: ColoredBox(color: Colors.white),
                                    ),
                                  ),
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      _destinations[i].$1,
                                      size: 22,
                                      color: i == index
                                          ? Colors.white
                                          : AppColors.muted,
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      _destinations[i].$2,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: metaText.copyWith(
                                        color: i == index
                                            ? Colors.white
                                            : AppColors.muted,
                                        fontWeight: i == index
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
