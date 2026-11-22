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
                      selected: i == index,
                      button: true,
                      child: InkWell(
                        borderRadius: AppRadius.standard,
                        overlayColor: inkOverlay,
                        onTap: () => onSelect(i),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 44,
                                height: 26,
                                decoration: BoxDecoration(
                                  borderRadius: AppRadius.standard,
                                  color: i == index
                                      ? AppColors.raisedAlt
                                      : Colors.transparent,
                                ),
                                child: Icon(
                                  _destinations[i].$1,
                                  size: 20,
                                  color: i == index
                                      ? Colors.white
                                      : AppColors.muted,
                                ),
                              ),
                              const SizedBox(height: 2),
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
