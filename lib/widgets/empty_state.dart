import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actions = const [],
  });

  final IconData icon;
  final String title, message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        vertical: AppSpacing.xxl,
        horizontal: AppSpacing.edge,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadius.standard,
              border: Border.all(color: AppColors.line),
            ),
            child: SizedBox.square(
              dimension: 56,
              child: Icon(icon, size: 25, color: AppColors.muted),
            ),
          ),
          const SizedBox(height: AppSpacing.l),
          Text(title, style: titleText, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.xs),
          Text(message, style: metaText, textAlign: TextAlign.center),
          if (actions.isNotEmpty) const SizedBox(height: AppSpacing.l),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.s,
            children: actions,
          ),
        ],
      ),
    ),
  );
}
