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

  void _closeSearch() {
    _focus.unfocus();
    if (widget.controller.text.isEmpty) return;
    widget.controller.clear();
    widget.onChanged('');
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    canRequestFocus: false,
    includeSemantics: false,
    child: ListenableBuilder(
      listenable: _focus,
      builder: (context, _) => Semantics(
        label: widget.label,
        child: TextField(
          controller: widget.controller,
          onChanged: widget.onChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            constraints: const BoxConstraints.tightFor(height: controlHeight),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.m,
            ),
            prefixIconConstraints: const BoxConstraints.tightFor(
              width: controlHeight,
              height: controlHeight,
            ),
            suffixIconConstraints: const BoxConstraints.tightFor(
              width: controlHeight,
              height: controlHeight,
            ),
            prefixIcon: const Icon(Icons.search, size: 18),
            suffixIcon: _focus.hasFocus
                ? IconButton(
                    tooltip: 'Close search',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: _closeSearch,
                  )
                : null,
          ),
        ),
      ),
    ),
  );
}
