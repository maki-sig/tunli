import 'package:material_ui/material_ui.dart';

class LyricsFormDialog extends StatelessWidget {
  const LyricsFormDialog({
    super.key,
    required this.title,
    required this.width,
    required this.content,
    this.actions,
    this.scrollable = true,
  });

  final String title;
  final double width;
  final Widget content;
  final List<Widget>? actions;
  final bool scrollable;

  @override
  Widget build(BuildContext context) => AlertDialog(
    titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
    contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
    actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
    title: Row(
      children: [
        Expanded(child: Text(title)),
        IconButton(
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close, size: 20),
        ),
      ],
    ),
    scrollable: scrollable,
    content: SizedBox(width: width, child: content),
    actions: actions,
  );
}
