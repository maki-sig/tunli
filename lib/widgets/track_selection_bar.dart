import 'package:material_ui/material_ui.dart';

import '../core/formatters.dart';
import '../core/theme.dart';

class TrackSelectionBar extends StatelessWidget {
  const TrackSelectionBar({
    super.key,
    required this.barKey,
    required this.count,
    required this.busy,
    required this.actions,
  });
  final Key barKey;
  final int count;
  final bool busy;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.bottomCenter,
        child: child,
      ),
      child: count == 0 && !busy
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.m,
                AppSpacing.xs,
                AppSpacing.m,
                AppSpacing.s,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Material(
                    key: barKey,
                    color: palette.raised,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadius.standard,
                      side: BorderSide(color: palette.lineStrong),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (busy) const LinearProgressIndicator(),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 58),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.m,
                              vertical: AppSpacing.xs,
                            ),
                            child: Center(
                              child: OverflowBar(
                                alignment: MainAxisAlignment.spaceBetween,
                                overflowAlignment: OverflowBarAlignment.end,
                                spacing: AppSpacing.s,
                                overflowSpacing: AppSpacing.xs,
                                children: [
                                  Text(
                                    busy ? 'Removing…' : '$count selected',
                                    style: context.metaText.copyWith(
                                      fontFeatures: tabularFigures,
                                    ),
                                  ),
                                  Wrap(
                                    spacing: AppSpacing.s,
                                    runSpacing: AppSpacing.xs,
                                    children: actions,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
