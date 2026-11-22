import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.label, {super.key, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.only(
          left: AppSpacing.edge,
          right: AppSpacing.m,
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(label.toUpperCase(), style: sectionText),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
      if (trailing == null) const SizedBox(height: AppSpacing.s),
      const Divider(),
    ],
  );
}
