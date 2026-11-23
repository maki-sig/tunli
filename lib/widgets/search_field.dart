import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class SearchField extends StatefulWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.label,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final ValueChanged<String> onChanged;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => TextField(
      focusNode: _focus,
      controller: widget.controller,
      onChanged: widget.onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        constraints: const BoxConstraints.tightFor(height: controlHeight),
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
        prefixIconConstraints: const BoxConstraints.tightFor(
          width: controlHeight,
          height: controlHeight,
        ),
        suffixIconConstraints: const BoxConstraints.tightFor(
          width: controlHeight,
          height: controlHeight,
        ),
        hintText: widget.label,
        prefixIcon: const Icon(Icons.search, size: 18),
        suffixIcon: widget.controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close, size: 17),
                onPressed: () {
                  widget.controller.clear();
                  widget.onChanged('');
                  _focus.requestFocus();
                },
              ),
      ),
    ),
  );
}
