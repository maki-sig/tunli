import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class PopupActionLabel extends StatelessWidget {
  const PopupActionLabel({
    super.key,
    required this.icon,
    required this.label,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 18, color: iconColor),
      const SizedBox(width: AppSpacing.s),
      Expanded(child: Text(label)),
    ],
  );
}
