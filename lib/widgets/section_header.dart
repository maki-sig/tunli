import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.label, {super.key, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      left: AppSpacing.edge,
      right: AppSpacing.edge,
      bottom: AppSpacing.xs,
    ),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(label.toUpperCase(), style: context.sectionText),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}
